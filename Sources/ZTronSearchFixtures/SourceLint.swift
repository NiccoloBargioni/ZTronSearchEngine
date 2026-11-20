import Foundation

/// Source-level checks the specification asks to run as tests (sections 2, 11, 13.1 and 16).
///
/// They read Swift source as text, with comments and string literals blanked out so that a rule
/// named in a doc comment is not mistaken for a violation of it.
public enum SourceLint {
    public struct Finding: Hashable, Sendable, CustomStringConvertible {
        public let file: String
        public let line: Int
        public let rule: String
        public let excerpt: String

        public var description: String { "\(file):\(line): \(rule): \(excerpt)" }
    }

    /// Every `.swift` file under a directory.
    public static func swiftFiles(in directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(url)
        }
        return files.sorted { $0.path < $1.path }
    }

    /// Source with comments and string literals replaced by spaces; line structure is kept.
    ///
    /// Every spelling of a literal is lexed: `"..."`, `"""..."""`, raw strings `#"..."#` with
    /// any number of pounds (where only `\#` escapes) and their multi-line form, and the code
    /// inside an interpolation `\( ... )`, which is code and is kept, with the literals nested
    /// in it blanked in turn (D220).
    public static func code(of source: String) -> String {
        var lexer = Lexer(Array(source))
        lexer.run()
        return lexer.output
    }

    private struct Lexer {
        private let characters: [Character]
        private var index = 0
        private(set) var output = ""

        init(_ characters: [Character]) {
            self.characters = characters
            output.reserveCapacity(characters.count)
        }

        private func peek(_ offset: Int = 0) -> Character? {
            index + offset < characters.count ? characters[index + offset] : nil
        }

        /// Replaces `count` characters with spaces, newlines kept.
        private mutating func blank(_ count: Int) {
            for _ in 0..<count where index < characters.count {
                output.append(characters[index] == "\n" ? "\n" : " ")
                index += 1
            }
        }

        private mutating func keep() {
            output.append(characters[index])
            index += 1
        }

        mutating func run() {
            while index < characters.count {
                if peek() == "/", peek(1) == "/" {
                    lineComment()
                } else if peek() == "/", peek(1) == "*" {
                    blockComment()
                } else if peek() == "#" || peek() == "\"" {
                    if !stringLiteral() { keep() }
                } else {
                    keep()
                }
            }
        }

        private mutating func lineComment() {
            while index < characters.count, characters[index] != "\n" { blank(1) }
        }

        private mutating func blockComment() {
            var depth = 0
            repeat {
                if peek() == "/", peek(1) == "*" {
                    depth += 1
                    blank(2)
                } else if peek() == "*", peek(1) == "/" {
                    depth -= 1
                    blank(2)
                } else {
                    blank(1)
                }
            } while index < characters.count && depth > 0
        }

        /// A string literal starting here, blanked up to and including its closing delimiter;
        /// `false` when what starts here is no literal (the `#` of a directive).
        private mutating func stringLiteral() -> Bool {
            var pounds = 0
            while peek(pounds) == "#" { pounds += 1 }
            guard peek(pounds) == "\"" else { return false }
            let multiline = peek(pounds + 1) == "\"" && peek(pounds + 2) == "\""
            blank(pounds + (multiline ? 3 : 1))
            while index < characters.count {
                if peek() == "\\" {
                    // In a raw string only a backslash followed by as many pounds escapes; any
                    // other backslash is a character of the string.
                    var escapes = true
                    for offset in 0..<pounds where peek(1 + offset) != "#" { escapes = false }
                    guard escapes else {
                        blank(1)
                        continue
                    }
                    if peek(1 + pounds) == "(" {
                        blank(2 + pounds)
                        interpolation()
                    } else {
                        blank(2 + pounds)
                    }
                    continue
                }
                if peek() == "\"" {
                    let quotes = multiline ? ((peek(1) == "\"" && peek(2) == "\"") ? 3 : 0) : 1
                    var closes = quotes > 0
                    for offset in 0..<pounds where peek(quotes + offset) != "#" { closes = false }
                    if closes {
                        blank(quotes + pounds)
                        return true
                    }
                }
                blank(1)
            }
            return true
        }

        /// The code of an interpolation, kept, up to its closing parenthesis; literals and
        /// comments inside it are lexed like any other.
        private mutating func interpolation() {
            var depth = 1
            while index < characters.count {
                if peek() == "/", peek(1) == "/" {
                    lineComment()
                } else if peek() == "/", peek(1) == "*" {
                    blockComment()
                } else if peek() == "#" || peek() == "\"" {
                    if !stringLiteral() { keep() }
                } else if peek() == "(" {
                    depth += 1
                    keep()
                } else if peek() == ")" {
                    depth -= 1
                    if depth == 0 {
                        blank(1)
                        return
                    }
                    keep()
                } else {
                    keep()
                }
            }
        }
    }

    private static func findings(in files: [URL], rule: String, where matches: (String) -> Bool) -> [Finding] {
        var findings: [Finding] = []
        for file in files {
            guard let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for (number, line) in code(of: source).split(separator: "\n", omittingEmptySubsequences: false).enumerated() where matches(String(line)) {
                findings.append(Finding(file: file.lastPathComponent, line: number + 1, rule: rule, excerpt: line.trimmingCharacters(in: .whitespaces)))
            }
        }
        return findings
    }

    /// Identifiers of a line of code: runs of letters, digits and underscores.
    private static func identifiers(in line: String) -> [Substring] {
        line.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_") })
    }

    // MARK: Rules

    /// The UI product never imports UIKit: no `import UIKit`, no `UIViewRepresentable`, no
    /// `UI`-prefixed type (section 2 and the lint test of section 16).
    public static func uiKitUsage(in files: [URL]) -> [Finding] {
        findings(in: files, rule: "UIKit in the UI product") { line in
            if line.contains("import UIKit") || line.contains("import AppKit") { return true }
            return identifiers(in: line).contains { identifier in
                guard identifier.hasPrefix("UI"), identifier.count > 2 else { return false }
                // `UI` followed by an uppercase letter is a UIKit-style type name: UIColor, UIViewRepresentable.
                return identifier.dropFirst(2).first?.isUppercase == true
            }
        }
    }

    /// `@unchecked Sendable` and `nonisolated(unsafe)` are allowed nowhere, except in files the
    /// caller names (the HNSW wrapper, the SQLite.swift adapter).
    public static func uncheckedConcurrency(in files: [URL], allowing allowed: Set<String> = []) -> [Finding] {
        findings(in: files.filter { !allowed.contains($0.lastPathComponent) }, rule: "unchecked concurrency") { line in
            line.contains("@unchecked") || line.contains("nonisolated(unsafe)")
        }
    }

    /// Nothing may block the cooperative thread pool (section 11, rule 7).
    public static func blockingCalls(in files: [URL]) -> [Finding] {
        findings(in: files, rule: "blocks the cooperative pool") { line in
            line.contains("Thread.sleep") || line.contains("DispatchSemaphore") || line.contains("DispatchGroup")
                || line.contains("usleep(") || line.contains(".sync {") || line.contains(".sync(")
        }
    }

    /// `Task.detached` only for index loading at `.utility` priority (section 11, rule 2).
    public static func detachedTasks(in files: [URL]) -> [Finding] {
        findings(in: files, rule: "Task.detached outside index loading") { line in
            line.contains("Task.detached") && !line.contains("priority: .utility")
        }
    }

    /// The modules a set of files imports, in every spelling of an import: with attributes
    /// (`@testable`, `@preconcurrency`, `@_exported`, `@_implementationOnly`, ...), with an
    /// access level (`internal import X`, `public import X`, `package import X`), and importing
    /// one declaration (`import struct X.Y`) (D26).
    public static func imports(in files: [URL]) -> Set<String> {
        var modules = Set<String>()
        for file in files {
            guard let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in code(of: source).split(separator: "\n") {
                if let module = importedModule(in: String(line)) { modules.insert(module) }
            }
        }
        return modules
    }

    /// The module a line imports, if it is an import.
    public static func importedModule(in line: String) -> String? {
        var words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)[...]
        // Attributes, with or without arguments, and access levels come first.
        while let first = words.first, first.hasPrefix("@") {
            words = words.dropFirst()
            // An attribute's arguments may be split over words: `@available(iOS 15, *)`.
            var open = first.filter { $0 == "(" }.count - first.filter { $0 == ")" }.count
            while open > 0, let next = words.first {
                open += next.filter { $0 == "(" }.count - next.filter { $0 == ")" }.count
                words = words.dropFirst()
            }
        }
        if let first = words.first, ["public", "package", "internal", "fileprivate", "private", "open"].contains(first) {
            words = words.dropFirst()
        }
        guard words.first == "import" else { return nil }
        words = words.dropFirst()
        if let first = words.first, ["typealias", "struct", "class", "enum", "protocol", "let", "var", "func", "actor", "macro"].contains(first) {
            words = words.dropFirst()
        }
        guard let path = words.first, let module = path.split(separator: ".").first, !module.isEmpty,
              module.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        return String(module)
    }

    /// The bodies of the attachment modifiers, by name, with their length in lines
    /// (section 13.1, rule 2: each stays under 30 lines).
    public static func modifierLengths(in file: URL, prefix: String = "zTron") -> [String: Int] {
        guard let source = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
        let lines = code(of: source).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var lengths: [String: Int] = [:]
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let name: String?
            if let range = line.range(of: "func \(prefix)") {
                name = String(line[range.lowerBound...].dropFirst(5).prefix { $0.isLetter || $0.isNumber })
            } else if line.contains("struct ZTron"), line.contains("ViewModifier") {
                name = line.split(separator: " ").first { $0.hasPrefix("ZTron") }.map { String($0.prefix { $0.isLetter || $0.isNumber }) }
            } else {
                name = nil
            }
            guard let name else {
                index += 1
                continue
            }
            // Count lines until the braces opened by the declaration balance out.
            var depth = 0
            var opened = false
            var length = 0
            var cursor = index
            while cursor < lines.count {
                length += 1
                for character in lines[cursor] {
                    if character == "{" { depth += 1; opened = true }
                    if character == "}" { depth -= 1 }
                }
                if opened && depth == 0 { break }
                cursor += 1
            }
            // Overloads share a name: the longest one is the one the rule is about (D221).
            lengths[name] = max(lengths[name] ?? 0, length)
            index = cursor + 1
        }
        return lengths
    }

    /// A screen that reads a package model through `@EnvironmentObject` without an attaching
    /// modifier above it would crash at run time (section 13.1, rule 3).
    ///
    /// The lint reads text, not view trees, so "above it" is judged per screen and per model:
    /// a reader is attached when a file that shows it (instantiates the reader's type) attaches
    /// the model the reader declares, with the model's modifier or with `.environmentObject(x)`
    /// where `x` is that model; or when a screen declared in such a file is itself attached that
    /// way, and so on up. An injection of some other object attaches nothing, an attachment in a
    /// screen that never shows the reader attaches nothing for it, and a reader nobody shows is
    /// reported (C1-s04-ui-06, C1-s06-quality-10, C2-m04-ui-06).
    public static func unattachedEnvironmentObjects(in files: [URL]) -> [Finding] {
        let attachments: [(model: String, modifiers: [String])] = [
            ("ZTronSearchResultsModel", [".zTronSearch(", ".zTronResults("]),
            ("ZTronSuggestionsModel", [".zTronSuggestions("]),
            ("ZTronChatModel", [".zTronChat("]),
        ]
        struct Source {
            var file: URL
            var code: String
            var lines: [String]
            /// The types the file declares.
            var declared: [String]
        }
        var sources: [Source] = []
        for file in files {
            guard let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let code = code(of: source)
            let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            sources.append(Source(file: file, code: code, lines: lines, declared: lines.compactMap(declaredType)))
        }

        func shows(_ source: Source, _ type: String) -> Bool {
            instantiates(source.code, type)
        }
        func attaches(_ source: Source, _ attachment: (model: String, modifiers: [String])) -> Bool {
            if attachment.modifiers.contains(where: { source.code.contains($0) }) { return true }
            return environmentObjectArguments(in: source.code).contains { argument in
                argument.contains(attachment.model) || declares(argument, as: attachment.model, in: source.lines)
            }
        }
        /// The reader type `type` is shown, directly or through other screens, under an
        /// attachment of the model.
        func isAttached(_ type: String, _ attachment: (model: String, modifiers: [String]), visited: inout Set<String>) -> Bool {
            guard visited.insert(type).inserted else { return false }
            for source in sources where shows(source, type) {
                if attaches(source, attachment) { return true }
                for parent in source.declared where parent != type {
                    if isAttached(parent, attachment, visited: &visited) { return true }
                }
            }
            return false
        }

        var findings: [Finding] = []
        for source in sources {
            for (number, line) in source.lines.enumerated() where line.contains("@EnvironmentObject") {
                for attachment in attachments where line.contains(attachment.model) {
                    let reader = enclosingType(of: number, in: source.lines)
                    var visited = Set<String>()
                    if let reader, isAttached(reader, attachment, visited: &visited) { continue }
                    findings.append(Finding(
                        file: source.file.lastPathComponent, line: number + 1,
                        rule: "reads \(attachment.model) without an attaching modifier",
                        excerpt: line.trimmingCharacters(in: .whitespaces)
                    ))
                }
            }
        }
        return findings
    }

    /// The name a line of code declares with `struct`, `class`, `enum` or `actor`, if any.
    private static func declaredType(_ line: String) -> String? {
        let words = identifiers(in: line)
        guard let keyword = words.firstIndex(where: { ["struct", "class", "enum", "actor"].contains($0) }),
              words.indices.contains(keyword + 1) else { return nil }
        return String(words[keyword + 1])
    }

    /// The type declared on the nearest line at or above `index`.
    private static func enclosingType(of index: Int, in lines: [String]) -> String? {
        var cursor = index
        while cursor >= 0 {
            if let type = declaredType(lines[cursor]) { return type }
            cursor -= 1
        }
        return nil
    }

    /// Whether the code instantiates `type`: the name, as a whole identifier, followed by an
    /// argument list, with or without generic arguments.
    private static func instantiates(_ code: String, _ type: String) -> Bool {
        var search = code.startIndex
        while let range = code.range(of: type, range: search..<code.endIndex) {
            search = range.upperBound
            if range.lowerBound > code.startIndex {
                let before = code[code.index(before: range.lowerBound)]
                if before.isLetter || before.isNumber || before == "_" || before == "." { continue }
            }
            var after = range.upperBound
            while after < code.endIndex, code[after] == " " { after = code.index(after: after) }
            if after < code.endIndex, code[after] == "<", let close = code[after...].firstIndex(of: ">") {
                after = code.index(after: close)
                while after < code.endIndex, code[after] == " " { after = code.index(after: after) }
            }
            if after < code.endIndex, code[after] == "(" { return true }
        }
        return false
    }

    /// The argument of every `.environmentObject(...)` call in the code.
    private static func environmentObjectArguments(in code: String) -> [String] {
        var arguments: [String] = []
        var search = code.startIndex
        let call = ".environmentObject("
        while let range = code.range(of: call, range: search..<code.endIndex) {
            var depth = 1
            var cursor = range.upperBound
            while cursor < code.endIndex, depth > 0 {
                if code[cursor] == "(" { depth += 1 }
                if code[cursor] == ")" { depth -= 1 }
                if depth > 0 { cursor = code.index(after: cursor) }
            }
            arguments.append(code[range.upperBound..<cursor].trimmingCharacters(in: .whitespacesAndNewlines))
            search = cursor
        }
        return arguments
    }

    /// Whether `argument` is an identifier the file declares with `var` or `let` as `model`.
    private static func declares(_ argument: String, as model: String, in lines: [String]) -> Bool {
        let name = argument.hasPrefix("self.") ? String(argument.dropFirst(5)) : argument
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return false }
        return lines.contains { line in
            guard line.contains(model) else { return false }
            let words = identifiers(in: line)
            guard let declaration = words.firstIndex(where: { $0 == "var" || $0 == "let" }), words.indices.contains(declaration + 1) else {
                return false
            }
            return words[declaration + 1] == name[...]
        }
    }
}
