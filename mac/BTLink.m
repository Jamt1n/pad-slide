#import "BTLink.h"
#import <IOBluetooth/IOBluetooth.h>
#import <sys/socket.h>
#import <poll.h>
#import <dlfcn.h>

static const uint16_t kControl = 0x11, kInterrupt = 0x13;
static const NSTimeInterval kPhoneFirst = 1.5, kStale = 10;

// Private CoreBluetooth interfaces (checked present on macOS 26.6.2).
@interface NSObject (ClassicPeer)
- (id)classicPeer;
- (void)openL2CAPChannel:(uint16_t)psm;
- (void)closeL2CAPChannel:(uint16_t)psm;
- (id)channelWithPSM:(uint16_t)psm;
- (void)setConnectL2CAPCallback:(id)block;
- (void)setDisconnectL2CAPCallback:(id)block;
@end

static const uint8_t kReportMap[] = {
  // Report 1: keyboard (modifiers, reserved, 6 keys) + LED output
  0x05,0x01, 0x09,0x06, 0xA1,0x01, 0x85,0x01, 0x05,0x07, 0x19,0xE0, 0x29,0xE7, 0x15,0x00, 0x25,0x01,
  0x75,0x01, 0x95,0x08, 0x81,0x02, 0x95,0x01, 0x75,0x08, 0x81,0x01, 0x05,0x08, 0x19,0x01, 0x29,0x05,
  0x95,0x05, 0x75,0x01, 0x91,0x02, 0x95,0x01, 0x75,0x03, 0x91,0x01, 0x05,0x07, 0x19,0x00, 0x29,0xE7,
  0x15,0x00, 0x26,0xE7,0x00, 0x95,0x06, 0x75,0x08, 0x81,0x00, 0xC0,
  // Report 2: relative mouse (5 buttons, X/Y int16, wheel, horizontal pan)
  0x05,0x01, 0x09,0x02, 0xA1,0x01, 0x85,0x02, 0x09,0x01, 0xA1,0x00, 0x05,0x09, 0x19,0x01, 0x29,0x05,
  0x15,0x00, 0x25,0x01, 0x95,0x05, 0x75,0x01, 0x81,0x02, 0x95,0x01, 0x75,0x03, 0x81,0x01, 0x05,0x01,
  0x09,0x30, 0x09,0x31, 0x16,0x01,0x80, 0x26,0xFF,0x7F, 0x75,0x10, 0x95,0x02, 0x81,0x06, 0x09,0x38,
  0x15,0x81, 0x25,0x7F, 0x75,0x08, 0x95,0x01, 0x81,0x06, 0x05,0x0C, 0x0A,0x38,0x02, 0x15,0x81,
  0x25,0x7F, 0x75,0x08, 0x95,0x01, 0x81,0x06, 0xC0, 0xC0,
  // Report 3: media / system keys (one 16-bit usage)
  0x05,0x0C, 0x09,0x01, 0xA1,0x01, 0x85,0x03, 0x15,0x00, 0x26,0xFF,0x03, 0x19,0x00, 0x2A,0xFF,0x03,
  0x75,0x10, 0x95,0x01, 0x81,0x00, 0xC0,
};

static NSData *uuid16(uint16_t v) { uint8_t b[2] = { v >> 8, v & 0xFF }; return [NSData dataWithBytes:b length:2]; }
static NSDictionary *element(int type, int size, id value) {
  return size ? @{ @"DataElementType": @(type), @"DataElementSize": @(size), @"DataElementValue": value }
              : @{ @"DataElementType": @(type), @"DataElementValue": value };
}
static NSDictionary *num(int v, int size) { return element(1, size, @(v)); }
static NSDictionary *flag(BOOL b) { return element(5, 1, @(b ? 1 : 0)); }

static NSDictionary *serviceRecord(void) {
  NSArray *(^l2cap)(int) = ^(int psm) { return @[ @[ uuid16(0x0100), num(psm, 2) ], @[ uuid16(0x0011) ] ]; };
  NSData *map = [NSData dataWithBytes:kReportMap length:sizeof kReportMap];
  return @{
    @"0001": @[ uuid16(0x1124) ],
    @"0004": l2cap(kControl),
    @"0005": @[ uuid16(0x1002) ],
    @"0006": @[ num(0x656E, 2), num(0x006A, 2), num(0x0100, 2) ],
    @"0009": @[ @[ uuid16(0x1124), num(0x0101, 2) ] ],
    @"000D": @[ l2cap(kInterrupt) ],
    @"0100": @"Mac Keyboard & Mouse", @"0101": @"Keyboard and mouse", @"0102": @"PadSlide",
    @"0200": num(0x0100, 2), @"0201": num(0x0111, 2), @"0202": num(0xC0, 1), @"0203": num(0, 1),
    @"0204": flag(YES), @"0205": flag(YES),
    @"0206": @[ @[ num(0x22, 1), element(4, 0, map) ] ],
    @"0207": @[ @[ num(0x0409, 2), num(0x0100, 2) ] ],
    @"0208": flag(NO), @"0209": flag(YES), @"020A": flag(YES),
    @"020B": num(0x0101, 2), @"020C": num(0x0C80, 2), @"020D": flag(YES), @"020E": flag(YES),
  };
}

/// Answer to a request on the control channel; nil = no answer expected.
static NSData *controlReply(uint8_t first) {
  uint8_t ok[] = { 0x00 }, proto[] = { 0xA0, 0x01 }, idle[] = { 0xA0, 0x00 }, bad[] = { 0x03 };
  switch (first >> 4) {
    case 0x1: return nil;
    case 0x5: case 0x7: case 0x9: return [NSData dataWithBytes:ok length:1];
    case 0x6: return [NSData dataWithBytes:proto length:2];
    case 0x8: return [NSData dataWithBytes:idle length:2];
    default: return [NSData dataWithBytes:bad length:1];
  }
}

/// One open channel: CoreBluetooth (streams) or IOBluetooth.
@interface Channel : NSObject
@property (nonatomic) id raw;
@property (nonatomic) NSInputStream *input;
@property (nonatomic) NSOutputStream *output;
@property (nonatomic) int fd;
@end
@implementation Channel
- (instancetype)init { if ((self = [super init])) _fd = -1; return self; }
@end

@interface BTLink () <NSStreamDelegate, IOBluetoothL2CAPChannelDelegate>
@end

@implementation BTLink {
  NSString *_name;
  IOBluetoothSDPServiceRecord *_record;
  NSMutableArray<IOBluetoothUserNotification *> *_notes;
  NSTimer *_timer;
  IOBluetoothDevice *_dev;
  id _peer;
  Channel *_control, *_interrupt;
  BOOL _opening, _paging, _wasConnected;
  NSDate *_openedAt, *_linkedAt, *_retryAt;
  int _failures;
  NSString *_lastState;
}

- (instancetype)initWithDeviceName:(NSString *)name { if ((self = [super init])) { _name = [name copy]; _notes = [NSMutableArray new]; } return self; }
- (void)say:(NSString *)f, ... { va_list a; va_start(a, f); NSString *s = [[NSString alloc] initWithFormat:f arguments:a]; va_end(a); if (_log) _log(s); }

+ (NSString *)macName { return [IOBluetoothHostController defaultController].nameAsString ?: NSHost.currentHost.localizedName ?: @"Mac"; }
+ (void)setFindable:(BOOL)on {
  void (*set)(int) = dlsym(RTLD_DEFAULT, "IOBluetoothPreferenceSetDiscoverableState");   // private; without it the user opens Bluetooth settings
  if (set) set(on);
}

- (void)start {
  _record = [IOBluetoothSDPServiceRecord publishedServiceRecordWithDictionary:serviceRecord()];
  [self say:@"service record: %@", _record ? @"published" : @"REFUSED by macOS"];
  void (^keep)(id) = ^(id n) { if (n) [self->_notes addObject:n]; else [self say:@"a Bluetooth notification could not be registered"]; };
  keep([IOBluetoothDevice registerForConnectNotifications:self selector:@selector(linked:device:)]);
  for (NSNumber *psm in @[ @(kControl), @(kInterrupt) ])
    keep([IOBluetoothL2CAPChannel registerForChannelOpenNotifications:self selector:@selector(incoming:channel:) withPSM:psm.unsignedShortValue direction:kIOBluetoothUserNotificationChannelDirectionIncoming]);
  _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}

- (void)stop {
  [_timer invalidate]; _timer = nil;
  [self drop:@"stopping"];
  for (IOBluetoothUserNotification *n in _notes) [n unregister];
  [_notes removeAllObjects];
  if (_record) { [_record removeServiceRecord]; _record = nil; [self say:@"service record: withdrawn"]; }
}

- (void)useDevice:(NSString *)name {
  [self drop:@"switching device"];
  _name = [name copy]; _peer = nil; _dev = nil; _linkedAt = nil; _retryAt = nil; _failures = 0; _paging = _wasConnected = NO;
}

- (NSArray<NSString *> *)pairedNames {
  NSMutableOrderedSet *names = [NSMutableOrderedSet new];
  for (IOBluetoothDevice *d in [IOBluetoothDevice pairedDevices])
    if (d.name && (d.deviceClassMajor == kBluetoothDeviceClassMajorPhone || d.deviceClassMajor == kBluetoothDeviceClassMajorComputer)) [names addObject:d.name];
  return names.array;
}

- (BOOL)isTarget:(IOBluetoothDevice *)d { return [d.name isEqualToString:_name]; }

- (IOBluetoothDevice *)findTarget {
  for (IOBluetoothDevice *d in [IOBluetoothDevice pairedDevices]) if ([self isTarget:d] && [d isPaired]) return d;
  return nil;
}

#pragma mark - Link lifecycle

- (void)linked:(IOBluetoothUserNotification *)note device:(IOBluetoothDevice *)d {
  if (![self isTarget:d]) return;
  [self say:@"tablet linked (paired %d)", [d isPaired]];
  _linkedAt = [NSDate date]; _retryAt = nil; _failures = 0; _paging = NO;
  [self wire:d];
}

- (void)tick {
  IOBluetoothDevice *d = [self findTarget];
  NSString *state = !d ? @"not paired" : [d isConnected] ? (_ready ? @"ready" : @"linked, channels closed") : @"paired, not linked";
  if (![state isEqualToString:_lastState]) { [self say:@"state: %@", state]; _lastState = state; }
  if (!d) { if (_control || _interrupt || _opening) [self drop:@"no longer paired"]; return; }
  _dev = d;
  BOOL connected = [d isConnected];
  if (_wasConnected && !connected) { [self drop:@"tablet link lost"]; _linkedAt = nil; }
  if (connected && !_linkedAt) _linkedAt = [NSDate date];
  _wasConnected = connected;
  NSDate *now = [NSDate date];
  if (_ready) {
    if (_interrupt.output && _interrupt.output.streamStatus >= NSStreamStatusAtEnd) [self drop:@"channel closed"];
    return;
  }
  if (_opening) {
    if ([now timeIntervalSinceDate:_openedAt] > kStale) { [self drop:@"no answer within 10 s"]; [self backOff]; }
    return;
  }
  if (_retryAt && [now compare:_retryAt] == NSOrderedAscending) return;
  if (connected) {
    [self wire:d];
    if ([self adopt]) return;                                       // the tablet opened them itself
    if ([now timeIntervalSinceDate:_linkedAt] < kPhoneFirst) return; // let the tablet go first
    [self openChannels];
  } else if (!_paging) {
    _paging = YES;
    IOReturn r = [d openConnection:self];
    [self say:@"calling the tablet (%#x)", r];
    if (r != kIOReturnSuccess) { _paging = NO; [self backOff]; }
  }
}

- (void)connectionComplete:(IOBluetoothDevice *)d status:(IOReturn)status {
  _paging = NO;
  [self say:@"call finished: %#x", status];
  if (status != kIOReturnSuccess) [self backOff];
}

- (void)backOff {
  static const double waits[] = { 3, 8, 20, 60 };
  double w = waits[MIN(_failures, 3)]; _failures++;
  _retryAt = [NSDate dateWithTimeIntervalSinceNow:w];
  [self say:@"next try in %.0f s", w];
}

- (void)wire:(IOBluetoothDevice *)d {
  id peer = [d respondsToSelector:@selector(classicPeer)] ? [d classicPeer] : nil;
  if (!peer) { if (!_peer) [self say:@"no classicPeer; using IOBluetooth channels"]; return; }
  _peer = peer;   // set again every time: the callbacks do not survive a reconnect, and a channel nobody takes closes at once
  __weak BTLink *weak = self;
  // The second argument's type is undocumented: take it raw and only use it as an object when it looks like one.
  [peer setConnectL2CAPCallback:^(id ch, void *err) {
    NSString *why = err ? ((uintptr_t)err > 0x10000 ? [(__bridge id)err description] : [NSString stringWithFormat:@"%#lx", (long)err]) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{ [weak opened:ch error:why]; });
  }];
  [peer setDisconnectL2CAPCallback:^(id ch, uintptr_t reason) {
    dispatch_async(dispatch_get_main_queue(), ^{ [weak closed:ch reason:(int)reason]; });
  }];
}

- (void)openChannels {
  _opening = YES; _openedAt = [NSDate date];
  [self wire:_dev];
  if (_peer) { [self say:@"opening control channel (CoreBluetooth)"]; [_peer openL2CAPChannel:kControl]; return; }
  IOBluetoothL2CAPChannel *ch = nil;
  IOReturn r = [_dev openL2CAPChannelAsync:&ch withPSM:kControl delegate:self];
  [self say:@"opening control channel (IOBluetooth): %#x", r];
  if (r != kIOReturnSuccess) { [self drop:@"control channel refused"]; [self backOff]; } else if (ch) { _control = [Channel new]; _control.raw = ch; }
}

- (BOOL)adopt {
  if (!_peer) return NO;
  id c = [_peer channelWithPSM:kControl], i = [_peer channelWithPSM:kInterrupt];
  if (!c || !i) return NO;
  [self say:@"the tablet opened both channels itself"];
  [self opened:c error:nil]; [self opened:i error:nil];
  return YES;
}

- (void)opened:(id)raw error:(NSString *)why {
  if (!raw || why) { [self say:@"channel failed to open: %@", why ?: @"no channel"]; [self drop:@"refused"]; [self backOff]; return; }
  uint16_t psm = [(IOBluetoothL2CAPChannel *)raw PSM];
  if (psm != kControl && psm != kInterrupt) return;
  if ((psm == kControl ? _control : _interrupt).raw == raw) return;
  Channel *c = [Channel new]; c.raw = raw;
  c.input = [raw valueForKey:@"inputStream"]; c.output = [raw valueForKey:@"outputStream"];
  for (NSStream *s in [NSArray arrayWithObjects:c.output, c.input, nil]) {
    s.delegate = self; [s scheduleInRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; [s open];
  }
  // The channel is a byte stream: two reports waiting in it leave as one packet, and the tablet reads only the first.
  // With this mark the socket counts as writable only while it is empty, so there is never more than one.
  NSData *handle = [c.output propertyForKey:(__bridge id)kCFStreamPropertySocketNativeHandle];
  int fd = -1, size = 0; socklen_t n = sizeof size;
  if (handle.length == sizeof fd) [handle getBytes:&fd length:sizeof fd];
  BOOL marked = !getsockopt(fd, SOL_SOCKET, SO_SNDBUF, &size, &n) && !setsockopt(fd, SOL_SOCKET, SO_SNDLOWAT, &size, sizeof size);
  c.fd = fd;
  [self say:@"channel %#x open%@", psm, marked ? @"" : @", but reports may run together"];
  if (psm == kControl) {
    _control = c;
    if (_opening && !_interrupt) [_peer openL2CAPChannel:kInterrupt];
  } else _interrupt = c;
  [self checkReady];
}

- (void)checkReady {
  if (_ready || !_control || !_interrupt) return;
  _ready = YES; _opening = NO; _failures = 0; _retryAt = nil;
  [self say:@"READY: keyboard and mouse channels are open"];
  if (_onReadyChange) _onReadyChange(YES);
}

- (void)closed:(id)raw reason:(int)reason {
  if (raw && raw != _control.raw && raw != _interrupt.raw) return;
  if (!_control && !_interrupt && !_opening) return;
  [self say:@"channel closed by the other side (reason %d)", reason];
  [self drop:@"closed"]; [self backOff];
}

- (void)drop:(NSString *)why {
  BOOL was = _ready, had = _control || _interrupt || _opening;
  for (Channel *c in [NSArray arrayWithObjects:_interrupt ?: (id)NSNull.null, _control ?: (id)NSNull.null, nil]) {
    if ((id)c == NSNull.null) continue;
    for (NSStream *s in [NSArray arrayWithObjects:c.output ?: (id)NSNull.null, c.input ?: (id)NSNull.null, nil]) {
      if ((id)s == NSNull.null) continue;
      s.delegate = nil; [s removeFromRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; [s close];
    }
    if ([c.raw isKindOfClass:IOBluetoothL2CAPChannel.class]) [c.raw closeChannel];
    else if (_peer) [_peer closeL2CAPChannel:c == _control ? kControl : kInterrupt];
  }
  _control = _interrupt = nil; _ready = _opening = NO;
  if (had) [self say:@"link dropped: %@", why];
  if (was && _onReadyChange) _onReadyChange(NO);
}

#pragma mark - Data

- (BOOL)write:(NSData *)frame to:(Channel *)c {
  struct pollfd p = { c.fd, POLLOUT, 0 };
  if (c.fd >= 0 && poll(&p, 1, 0) != 1) return NO;                 // the last one is still waiting
  if (c.output) return c.output.hasSpaceAvailable && [c.output write:frame.bytes maxLength:frame.length] == (NSInteger)frame.length;
  return [c.raw isKindOfClass:IOBluetoothL2CAPChannel.class] && [c.raw writeAsync:(void *)frame.bytes length:(UInt16)frame.length refcon:NULL] == kIOReturnSuccess;
}

- (BOOL)sendReport:(uint8_t)reportID bytes:(const uint8_t *)bytes length:(NSUInteger)length {
  if (!_ready) return NO;
  uint8_t head[2] = { 0xA1, reportID };
  NSMutableData *f = [NSMutableData dataWithBytes:head length:2]; [f appendBytes:bytes length:length];
  return [self write:f to:_interrupt];
}

- (void)received:(const uint8_t *)b length:(NSUInteger)n on:(Channel *)c {
  [self say:@"received on %@: %@", c == _control ? @"control" : @"interrupt", [NSData dataWithBytes:b length:MIN(n, 16)]];
  if (c != _control || !n) return;
  NSData *reply = controlReply(b[0]);
  if (reply) [self write:reply to:c];
}

- (void)stream:(NSStream *)s handleEvent:(NSStreamEvent)e {
  Channel *c = (s == _control.input || s == _control.output) ? _control : (s == _interrupt.input || s == _interrupt.output) ? _interrupt : nil;
  if (!c) return;
  if (e & (NSStreamEventErrorOccurred | NSStreamEventEndEncountered)) { [self say:@"stream ended (%@)", s.streamError]; [self drop:@"stream ended"]; [self backOff]; return; }
  if ((e & NSStreamEventHasBytesAvailable) && s == c.input) {
    uint8_t buf[256]; NSInteger n = [c.input read:buf maxLength:sizeof buf];
    if (n > 0) [self received:buf length:(NSUInteger)n on:c];
  }
}

#pragma mark - IOBluetooth channels

- (void)incoming:(IOBluetoothUserNotification *)note channel:(IOBluetoothL2CAPChannel *)ch {
  if (![self isTarget:ch.device]) return;
  [self say:@"the tablet opened channel %#x", ch.PSM];
  [ch setDelegate:self];
  Channel *c = [Channel new]; c.raw = ch;
  if (ch.PSM == kControl) _control = c; else _interrupt = c;
  [self checkReady];
}
- (void)l2capChannelOpenComplete:(IOBluetoothL2CAPChannel *)ch status:(IOReturn)status {
  [self say:@"IOBluetooth channel %#x: %#x", ch.PSM, status];
  if (status != kIOReturnSuccess) { [self drop:@"refused"]; [self backOff]; return; }
  if (ch.PSM == kControl) {
    IOBluetoothL2CAPChannel *i = nil;
    if ([_dev openL2CAPChannelAsync:&i withPSM:kInterrupt delegate:self] != kIOReturnSuccess) { [self drop:@"interrupt channel refused"]; [self backOff]; }
  } else { _interrupt = [Channel new]; _interrupt.raw = ch; [self checkReady]; }
}
- (void)l2capChannelData:(IOBluetoothL2CAPChannel *)ch data:(void *)data length:(size_t)n {
  Channel *c = ch == _control.raw ? _control : ch == _interrupt.raw ? _interrupt : nil;
  if (c) [self received:data length:n on:c];
}
- (void)l2capChannelClosed:(IOBluetoothL2CAPChannel *)ch { [self closed:ch reason:0]; }
@end
