import Foundation

/// Text layout of the diagnostics report; kept free of AppKit so the format is testable on its own.
enum DiagnosticsFormat {
    struct Section: Equatable {
        let title: String
        let lines: [String]
    }

    static func render(_ sections: [Section]) -> String {
        sections.map { section in
            let body = section.lines.isEmpty ? ["(none)"] : section.lines
            return (["== \(section.title) =="] + body).joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }

    static func describe(_ rect: CGRect?) -> String {
        guard let rect else { return "unknown" }
        return "\(number(rect.minX)),\(number(rect.minY)) \(number(rect.width))x\(number(rect.height))"
    }

    /// `key = value` for the settings that are plain values, sorted by key.
    /// Lists, dictionaries and encoded blobs (filters, colors, layouts) are
    /// reported by size only, and long strings are cut.
    static func settingsLines(from domain: [String: Any], maxValueLength: Int = 80) -> [String] {
        domain.keys.sorted().map { key in
            let value = domain[key]!
            switch value {
            case let number as NSNumber:
                // Booleans arrive as NSNumber; the encoding is what tells them from 0 and 1.
                if String(cString: number.objCType) == "c" {
                    return "\(key) = \(number.boolValue)"
                }
                return "\(key) = \(number)"
            case let string as String:
                let shown = string.count > maxValueLength ? String(string.prefix(maxValueLength)) + "…" : string
                return "\(key) = \(shown)"
            case let array as [Any]:
                return "\(key) = <\(array.count) items>"
            case let dictionary as [String: Any]:
                return "\(key) = <\(dictionary.count) entries>"
            case let data as Data:
                return "\(key) = <\(data.count) bytes>"
            default:
                return "\(key) = <\(type(of: value))>"
            }
        }
    }

    private static func number(_ value: CGFloat) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", Double(value))
    }
}
