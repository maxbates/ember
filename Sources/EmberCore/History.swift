import Foundation

/// The last things that happened, for bug reports. It never grows past its limits: a slider drag is one
/// entry, repeats are counted, and a Mac that keeps waking up can't push out what the user did.
public struct History: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case user, system
        var limit: Int { self == .user ? 100 : 50 }
    }

    public struct Entry: Codable, Equatable, Sendable {
        public var time: Date
        public var kind: Kind
        /// What was changed. Quick changes to the same thing become one entry.
        public var subject: String
        public var text: String
        public var count = 1
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    public mutating func add(_ kind: Kind, _ subject: String, _ text: String, at time: Date = Date()) {
        if let last = entries.last, last.kind == kind, last.subject == subject {
            // Steps of a drag, where only the end matters. Two of them may well read the same.
            if kind == .user, last.count == 1, time.timeIntervalSince(last.time) < 2 {
                entries[entries.count - 1].text = text
                entries[entries.count - 1].time = time
                return
            }
            if last.text == text {
                entries[entries.count - 1].count += 1
                entries[entries.count - 1].time = time
                return
            }
        }
        entries.append(Entry(time: time, kind: kind, subject: subject, text: text))
        if entries.lazy.filter({ $0.kind == kind }).count > kind.limit {
            entries.remove(at: entries.firstIndex { $0.kind == kind }!)
        }
    }

    /// One line per entry, oldest first.
    public func lines(calendar: Calendar = .current) -> [String] {
        entries.map { e in
            let t = calendar.dateComponents([.month, .day, .hour, .minute, .second], from: e.time)
            return String(format: "%02d-%02d %02d:%02d:%02d  ", t.month!, t.day!, t.hour!, t.minute!, t.second!)
                + "\(e.subject): \(e.text)" + (e.count > 1 ? " (\(e.count) times)" : "")
        }
    }
}
