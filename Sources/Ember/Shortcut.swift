import Carbon.HIToolbox
import EmberCore

/// System-wide shortcuts. All use Control-Option-Command.
enum Shortcut: CaseIterable {
    case ember, red, block, yellow, redder, cooler, flip

    init(_ point: Point) {
        self = switch point {
        case .ember: .ember
        case .red: .red
        case .yellow: .yellow
        }
    }

    var key: String {
        switch self {
        case .ember: "E"
        case .red: "R"
        case .block: "T"
        case .yellow: "Y"
        case .redder: "["
        case .cooler: "]"
        case .flip: "I"
        }
    }

    var keyCode: Int {
        switch self {
        case .ember: kVK_ANSI_E
        case .red: kVK_ANSI_R
        case .block: kVK_ANSI_T
        case .yellow: kVK_ANSI_Y
        case .redder: kVK_ANSI_LeftBracket
        case .cooler: kVK_ANSI_RightBracket
        case .flip: kVK_ANSI_I
        }
    }
}
