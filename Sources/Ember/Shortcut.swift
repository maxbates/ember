import Carbon.HIToolbox

/// System-wide shortcuts. All use Control-Option-Command.
enum Shortcut: CaseIterable {
    case power, shift, day, yellow, red, less, more, flip

    var key: String {
        switch self {
        case .power: "E"
        case .shift: "B"
        case .day: "D"
        case .yellow: "Y"
        case .red: "R"
        case .less: "["
        case .more: "]"
        case .flip: "I"
        }
    }

    var keyCode: Int {
        switch self {
        case .power: kVK_ANSI_E
        case .shift: kVK_ANSI_B
        case .day: kVK_ANSI_D
        case .yellow: kVK_ANSI_Y
        case .red: kVK_ANSI_R
        case .less: kVK_ANSI_LeftBracket
        case .more: kVK_ANSI_RightBracket
        case .flip: kVK_ANSI_I
        }
    }
}
