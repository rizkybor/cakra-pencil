import Foundation

/// Release notes read from CHANGELOG.md (bundled with the app) for the About screen.
/// Only the version sections ("## 1.1.0 — …") are read; the introduction and how-to sections are skipped.
public struct ReleaseNotes: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        /// "New", "Improved", "Fixed" (empty when the line has no label).
        public var kind: String
        /// Entry text, inline Markdown kept (bold, code).
        public var text: String
    }

    public struct Group: Equatable, Sendable {
        public var title: String
        public var entries: [Entry]
    }

    public struct Version: Equatable, Sendable {
        /// "1.1.0".
        public var number: String
        /// Text after the dash in the heading ("Unreleased", a date).
        public var status: String
        /// Paragraph under the heading.
        public var summary: String
        public var groups: [Group]

        public var entryCount: Int { groups.reduce(0) { $0 + $1.entries.count } }
        /// Number of entries per kind, in the order New, Improved, Fixed.
        public var counts: [(kind: String, count: Int)] {
            ["New", "Improved", "Fixed"].compactMap { k in
                let n = groups.reduce(0) { $0 + $1.entries.filter { $0.kind == k }.count }
                return n > 0 ? (k, n) : nil
            }
        }
    }

    public var versions: [Version]

    /// The version with this number, e.g. the running app's CFBundleShortVersionString.
    public func version(_ number: String) -> Version? { versions.first { $0.number == number } }

    public init(versions: [Version]) { self.versions = versions }

    /// Parses the CHANGELOG Markdown.
    public init(markdown: String) {
        var versions: [Version] = []
        var current: Version?
        var group: Group?
        var summary: [String] = []

        func closeGroup() {
            if let g = group, !g.entries.isEmpty { current?.groups.append(g) }
            group = nil
        }
        func closeVersion() {
            closeGroup()
            if var v = current {
                v.summary = summary.joined(separator: " ")
                versions.append(v)
            }
            current = nil
            summary = []
        }

        for raw in markdown.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                closeVersion()
                let head = String(line.dropFirst(3))
                let parts = head.components(separatedBy: " — ")
                let number = parts[0].trimmingCharacters(in: .whitespaces)
                // Version sections only ("1.1.0"); "Versioning" and "How to add a version" are not release notes.
                guard number.first?.isNumber == true else { continue }
                current = Version(number: number, status: parts.dropFirst().joined(separator: " — "), summary: "", groups: [])
            } else if current == nil {
                continue
            } else if line.hasPrefix("### ") {
                closeGroup()
                group = Group(title: String(line.dropFirst(4)), entries: [])
            } else if line.hasPrefix("- ") {
                if group == nil { group = Group(title: "", entries: []) }
                group?.entries.append(Self.entry(String(line.dropFirst(2))))
            } else if !line.isEmpty {
                if raw.hasPrefix("  "), var g = group, var last = g.entries.popLast() {
                    // Continuation of a wrapped list item.
                    last.text += " " + line
                    g.entries.append(last)
                    group = g
                } else if group == nil {
                    summary.append(line)
                }
            }
        }
        closeVersion()
        self.versions = versions
    }

    /// "**New:** text" → ("New", "text").
    private static func entry(_ s: String) -> Entry {
        for kind in ["New", "Improved", "Fixed"] {
            let label = "**\(kind):**"
            if s.hasPrefix(label) { return Entry(kind: kind, text: capitalized(s.dropFirst(label.count).trimmingCharacters(in: .whitespaces))) }
        }
        return Entry(kind: "", text: capitalized(s))
    }

    /// First letter in upper case ("a control used…" → "A control used…"); text starting with a quote or code stays.
    private static func capitalized(_ s: String) -> String {
        guard let f = s.first, f.isLowercase else { return s }
        return f.uppercased() + s.dropFirst()
    }
}
