// What still has to be done before the pointer can cross, and what the set-up window says about it. No system calls.

struct Setup: Equatable {
    enum Bluetooth { case starting, ask, refused, missing, off, on }
    enum Tablet { case none, away, linked }       // none = the user has not chosen one
    enum Action { case askBluetooth, bluetoothPrivacy, bluetooth, accessibility }
    struct Step: Equatable { var title: Text, text: Text, done = false, action: Action? }

    var bluetooth = Bluetooth.starting, accessibility = false, tablet = Tablet.none
    var macName = ""

    /// The user has something to do. A chosen tablet that is merely away is not that.
    var needed: Bool { bluetooth != .on || !accessibility || tablet == .none }
    /// The tablet only lists this Mac while the Mac answers searches.
    var pairing: Bool { bluetooth == .on && tablet != .linked }

    var steps: [Step] {
        let radio: (Text, Action?) = switch bluetooth {
        case .starting: (Words.bluetoothStarting, nil)
        case .ask: (Words.bluetoothAsk, .askBluetooth)
        case .refused: (Words.bluetoothRefused, .bluetoothPrivacy)
        case .missing: (Words.bluetoothMissing, nil)
        case .off: (Words.bluetoothOff, .bluetooth)
        case .on: (Words.bluetoothOn, nil)
        }
        let pair: (Text, Action?) = switch (bluetooth, tablet) {
        case (.on, .none): (Words.pair(with: macName), .bluetooth)
        case (.on, .away): (Words.connecting(to: macName), .bluetooth)
        case (.on, .linked): (Words.connected, nil)
        default: (Words.pairLater, nil)
        }
        return [Step(title: Words.bluetoothTitle, text: radio.0, done: bluetooth == .on, action: radio.1),
                Step(title: Words.accessibilityTitle, text: accessibility ? Words.accessibilityOn : Words.accessibilityOff, done: accessibility, action: accessibility ? nil : .accessibility),
                Step(title: Words.pairTitle, text: pair.0, done: pairing == false && bluetooth == .on, action: pair.1)]
    }
}
