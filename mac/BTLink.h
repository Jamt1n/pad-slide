// Makes this Mac act as a Bluetooth keyboard + mouse for ONE named device.
// The classic-Bluetooth connection sequence follows oneCursor (MIT, github.com/mahendra-shah/oneCursor).
#import <Foundation/Foundation.h>
#import <notify.h>
NS_ASSUME_NONNULL_BEGIN
@interface BTLink : NSObject
@property (nonatomic, readonly) BOOL ready;
@property (nonatomic, copy, nullable) void (^log)(NSString *line);
@property (nonatomic, copy, nullable) void (^onReadyChange)(BOOL ready);
/// Only a paired device with exactly this name is ever contacted.
- (instancetype)initWithDeviceName:(NSString *)name;
/// Switch to another paired device.
- (void)useDevice:(NSString *)name;
/// Paired phones, tablets and computers.
- (NSArray<NSString *> *)pairedNames;
- (void)start;
/// The name the tablet shows for this Mac.
+ (NSString *)macName;
/// Let other devices find this Mac while the user pairs. macOS otherwise only does that while its Bluetooth settings are in front.
+ (void)setFindable:(BOOL)on;
- (void)stop;
/// Payload without the report ID. NO = not connected or the radio queue is full (nothing was sent).
- (BOOL)sendReport:(uint8_t)reportID bytes:(const uint8_t *)bytes length:(NSUInteger)length;
@end
NS_ASSUME_NONNULL_END
