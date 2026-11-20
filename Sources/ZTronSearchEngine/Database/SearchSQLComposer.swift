import Foundation

/// Where each value of a composed SELECT sits in a row.
struct SearchRowLayout: Sendable, Hashable {
    var id = 0
    var rowID: Int?
    /// Per declared field: the column of its value and, for `.perRow`, of its key flag.
    var fields: [(value: Int, isKey: Int?)] = []
    var filters: [Int] = []
    var updatedAt: Int?
    var columnCount = 0

    static func == (lhs: SearchRowLayout, rhs: SearchRowLayout) -> Bool {
        lhs.id == rhs.id && lhs.rowID == rhs.rowID && lhs.filters == rhs.filters && lhs.updatedAt == rhs.updatedAt
            && lhs.columnCount == rhs.columnCount && lhs.fields.map(\.value) == rhs.fields.map(\.value)
            && lhs.fields.map(\.isKey) == rhs.fields.map(\.isKey)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(rowID)
        hasher.combine(fields.map(\.value))
        hasher.combine(filters)
        hasher.combine(updatedAt)
        hasher.combine(columnCount)
    }
}

/// Composes the one shape of SQL core ever runs against host tables (specification section 9.2,
/// rule 1):
///
///     SELECT <id>, <fields> FROM <table> WHERE <predicate> LIMIT 500 OFFSET n
///
/// Every fragment is one the host rendered; core only concatenates them, in statement order, and
/// passes their bindings through untouched. `LIMIT` and `OFFSET` are integer literals, so the
/// bindings of a statement are exactly the host's. Core never writes DDL or DML against host
/// tables.
enum SearchSQLComposer {
    static func select<Schema: SearchSchema>(
        from source: SearchTableSource<Schema>,
        limit: Int,
        offset: Int,
        rowIDs: [Int64]? = nil
    ) -> (statement: SearchSQL, layout: SearchRowLayout) {
        var layout = SearchRowLayout()
        var columns: [SearchSQL] = [source.id]
        layout.id = 0
        if let rowID = source.rowID {
            layout.rowID = columns.count
            columns.append(rowID)
        }
        for field in source.fields {
            let value = columns.count
            columns.append(field.expression)
            var isKey: Int?
            if case .perRow(let flag, _, _) = field.encoding {
                isKey = columns.count
                columns.append(flag)
            }
            layout.fields.append((value, isKey))
        }
        for filter in source.filters {
            layout.filters.append(columns.count)
            columns.append(filter.expression)
        }
        if let updatedAt = source.updatedAt {
            layout.updatedAt = columns.count
            columns.append(updatedAt)
        }
        layout.columnCount = columns.count

        // Every host fragment ends its line, so a fragment that ends in a `--` comment cannot
        // swallow what core appends after it.
        var template = "SELECT " + columns.map(\.template).joined(separator: ",\n") + "\nFROM " + source.table.template + "\n"
        var bindings = columns.flatMap(\.bindings) + source.table.bindings

        var conditions: [SearchSQL] = []
        if let predicate = source.predicate { conditions.append(predicate) }
        if let rowIDs, let rowID = source.rowID {
            let placeholders = [String](repeating: "?", count: rowIDs.count).joined(separator: ", ")
            conditions.append(SearchSQL(
                template: rowID.template + " IN (" + placeholders + ")",
                bindings: rowID.bindings + rowIDs.map(SearchBindingValue.int)
            ))
        }
        if conditions.count == 1 {
            template += "WHERE " + conditions[0].template + "\n"
        } else if conditions.count > 1 {
            template += "WHERE " + conditions.map { "(" + $0.template + "\n)" }.joined(separator: " AND ") + "\n"
        }
        bindings += conditions.flatMap(\.bindings)
        template += "LIMIT \(max(0, limit)) OFFSET \(max(0, offset))"
        return (SearchSQL(template: template, bindings: bindings), layout)
    }

    /// Core concatenates the host's fragments and their bindings in statement order, which only
    /// holds for anonymous `?` placeholders: a numbered (`?NNN`) or named (`:name`, `@name`,
    /// `$name`) placeholder would bind another fragment's value. Such a fragment is refused with a
    /// clear error; a NUL in a template is refused too.
    static func validateFragments<Schema: SearchSchema>(of source: SearchTableSource<Schema>) throws {
        var fragments: [SearchSQL] = [source.table, source.id]
        fragments += source.fields.map(\.expression)
        for field in source.fields {
            if case .perRow(let flag, _, _) = field.encoding { fragments.append(flag) }
        }
        fragments += source.filters.map(\.expression)
        if let predicate = source.predicate { fragments.append(predicate) }
        if let updatedAt = source.updatedAt { fragments.append(updatedAt) }
        if let rowID = source.rowID { fragments.append(rowID) }
        for fragment in fragments {
            if fragment.template.contains("\0") {
                throw SearchError.database("the fragment '\(fragment.template)' of table '\(source.name)' contains a NUL character")
            }
            if let placeholder = firstNonAnonymousPlaceholder(in: fragment.template) {
                throw SearchError.database("the fragment '\(fragment.template)' of table '\(source.name)' uses the placeholder '\(placeholder)'; fragments must use anonymous ? placeholders only, since core binds them in statement order")
            }
        }
    }

    /// `?NNN`, `:name`, `@name` or `$name` outside string literals and quoted identifiers.
    static func firstNonAnonymousPlaceholder(in template: String) -> String? {
        var quote: Character?
        var index = template.startIndex
        while index < template.endIndex {
            let character = template[index]
            let next = template.index(after: index)
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "'" || character == "\"" || character == "`" {
                quote = character
            } else if character == "[" {
                quote = "]"
            } else if character == "?", next < template.endIndex, template[next].isNumber {
                return String(template[index...].prefix { $0 == "?" || $0.isNumber })
            } else if character == ":" || character == "@" || character == "$", next < template.endIndex, template[next].isLetter || template[next] == "_" {
                return String(template[index...].prefix { $0 == character || $0.isLetter || $0.isNumber || $0 == "_" })
            }
            index = next
        }
        return nil
    }
}

/// Reads a table source page by page (section 9.2, rule 2).
///
/// Each page is read inside one deferred read transaction, so a page is a consistent snapshot.
/// Cancellation is checked between pages.
enum SearchRowReader {
    /// Changed rowids are re-read at most this many per statement, well inside SQLite's limit
    /// on bound parameters.
    static let rowIDChunk = 400

    static func forEachPage<Schema: SearchSchema>(
        of source: SearchTableSource<Schema>,
        on connection: any SearchDatabaseConnection,
        pageSize: Int,
        rowIDs: [Int64]? = nil,
        _ body: ([SearchRow], SearchRowLayout) async throws -> Void
    ) async throws {
        try SearchSQLComposer.validateFragments(of: source)
        if let rowIDs {
            guard source.rowID != nil else { return }
            var start = 0
            while start < rowIDs.count {
                let chunk = Array(rowIDs[start..<min(rowIDs.count, start + rowIDChunk)])
                try await pages(of: source, on: connection, pageSize: pageSize, rowIDs: chunk, body)
                start += rowIDChunk
            }
        } else {
            try await pages(of: source, on: connection, pageSize: pageSize, rowIDs: nil, body)
        }
    }

    private static func pages<Schema: SearchSchema>(
        of source: SearchTableSource<Schema>,
        on connection: any SearchDatabaseConnection,
        pageSize: Int,
        rowIDs: [Int64]?,
        _ body: ([SearchRow], SearchRowLayout) async throws -> Void
    ) async throws {
        var offset = 0
        while true {
            try Task.checkCancellation()
            let (statement, layout) = SearchSQLComposer.select(from: source, limit: pageSize, offset: offset, rowIDs: rowIDs)
            let rows: [SearchRow] = try await connection.read { reader in
                Array(try reader.rows(statement))
            }
            guard rows.count <= pageSize else {
                // The LIMIT did not hold (a fragment hid it, a boundary ignored it): reading on
                // would never end.
                throw SearchError.database("a page of \(statement.template.split(separator: "\n").last ?? "") returned \(rows.count) rows, more rows than its LIMIT \(pageSize)")
            }
            if !rows.isEmpty {
                try await body(rows, layout)
            }
            if rows.count < pageSize { return }
            offset += pageSize
        }
    }
}

extension SearchBindingValue {
    /// The value as text: what an id, a string field or a filter value is read as.
    var stringValue: String? {
        switch self {
        case .null: return nil
        case .int(let value): return String(value)
        case .real(let value): return value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
        case .text(let value): return value
        case .blob(let data): return String(data: data, encoding: .utf8)
        }
    }

    var integerValue: Int64? {
        switch self {
        case .int(let value): return value
        case .real(let value): return Int64(exactly: value.rounded())
        case .text(let value): return Int64(value)
        case .null, .blob: return nil
        }
    }

    /// A boolean the SQLite way: non-zero numbers, and the usual spellings of true.
    var isTruthy: Bool {
        switch self {
        case .int(let value): return value != 0
        case .real(let value): return value != 0
        case .text(let value): return ["1", "true", "yes", "y", "t"].contains(value.lowercased())
        case .null, .blob: return false
        }
    }

    /// A date: seconds since 1970 for numbers; ISO 8601, with or without fractional seconds or a
    /// zone, for text.
    var dateValue: Date? {
        var parser = SearchDateParser()
        return dateValue(using: &parser)
    }

    /// The same, with the formatters of `parser`, so a projection pass builds them once.
    func dateValue(using parser: inout SearchDateParser) -> Date? {
        switch self {
        case .int(let value): return Date(timeIntervalSince1970: TimeInterval(value))
        case .real(let value): return Date(timeIntervalSince1970: value)
        case .text(let value): return parser.date(from: value)
        case .null, .blob: return nil
        }
    }
}

/// Parses the text dates of rows. `ISO8601DateFormatter` costs hundreds of microseconds to
/// build and is not `Sendable`, so a parser keeps the formatters it has needed and lives inside
/// one projection pass (a `SearchRowProjector.Session`), never shared between tasks.
struct SearchDateParser {
    private var formatters: [ISO8601DateFormatter.Options.RawValue: ISO8601DateFormatter] = [:]

    init() {}

    mutating func date(from text: String) -> Date? {
        let attempts: [ISO8601DateFormatter.Options] = [
            [.withInternetDateTime, .withFractionalSeconds],
            [.withInternetDateTime],
            [.withFullDate],
        ]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let seconds = Double(trimmed) { return Date(timeIntervalSince1970: seconds) }
        if let date = Self.canonicalDate(trimmed) { return date }
        let hasZone = trimmed.hasSuffix("Z") || trimmed.dropFirst(10).contains(where: { $0 == "+" || $0 == "-" })
        let candidate = (hasZone ? trimmed : trimmed + "Z").replacingOccurrences(of: " ", with: "T")
        for options in attempts {
            let formatter = self.formatter(options)
            if let date = formatter.date(from: options == [.withFullDate] ? String(trimmed.prefix(10)) : candidate) {
                return date
            }
        }
        return nil
    }

    private mutating func formatter(_ options: ISO8601DateFormatter.Options) -> ISO8601DateFormatter {
        if let existing = formatters[options.rawValue] { return existing }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        formatters[options.rawValue] = formatter
        return formatter
    }

    /// The shapes SQLite and SQLite.swift write, parsed with integer arithmetic and no formatter:
    /// `YYYY-MM-DD`, optionally followed by `T` or a space and `HH:MM:SS`, fractional seconds and
    /// a zone (`Z`, `+HH:MM`, `+HHMM`, `+HH`); no zone means UTC, as `CURRENT_TIMESTAMP` is. Any
    /// other shape returns `nil` and goes to the formatter. A formatter parse costs tens of
    /// microseconds per value, more than a row's whole budget (section 15.9).
    static func canonicalDate(_ text: String) -> Date? {
        var text = text
        return text.withUTF8 { bytes -> Date? in
            func digit(_ index: Int) -> Int? {
                guard index < bytes.count else { return nil }
                let byte = bytes[index]
                return byte >= 48 && byte <= 57 ? Int(byte) - 48 : nil
            }
            func number(_ start: Int, _ count: Int) -> Int? {
                var value = 0
                for index in start..<(start + count) {
                    guard let digit = digit(index) else { return nil }
                    value = value * 10 + digit
                }
                return value
            }
            func byte(_ index: Int, is expected: UInt8) -> Bool { index < bytes.count && bytes[index] == expected }

            guard bytes.count >= 10, let year = number(0, 4), byte(4, is: 45), let month = number(5, 2), byte(7, is: 45),
                  let day = number(8, 2), (1...12).contains(month), day >= 1, day <= daysInMonth(month, of: year) else { return nil }
            var index = 10
            var hour = 0, minute = 0, second = 0
            var fraction = 0.0
            if byte(index, is: 84) || byte(index, is: 32) {   // T or space
                guard let h = number(index + 1, 2), byte(index + 3, is: 58), let m = number(index + 4, 2), byte(index + 6, is: 58),
                      let s = number(index + 7, 2), h < 24, m < 60, s <= 60 else { return nil }
                (hour, minute, second) = (h, m, s)
                index += 9
                if byte(index, is: 46) {   // .
                    index += 1
                    var value = 0
                    var scale = 1.0
                    var digits = 0
                    while let digit = digit(index), digits < 9 {
                        value = value * 10 + digit
                        scale *= 10
                        digits += 1
                        index += 1
                    }
                    guard digits > 0, digit(index) == nil else { return nil }
                    fraction = Double(value) / scale
                }
            }
            var offset = 0
            if index < bytes.count {
                switch bytes[index] {
                case 90:   // Z
                    index += 1
                case 43, 45:   // + -
                    let sign = bytes[index] == 45 ? -1 : 1
                    guard let hours = number(index + 1, 2), hours < 24 else { return nil }
                    index += 3
                    var minutes = 0
                    if byte(index, is: 58) { index += 1 }
                    if index < bytes.count {
                        guard let value = number(index, 2), value < 60 else { return nil }
                        minutes = value
                        index += 2
                    }
                    offset = sign * (hours * 3600 + minutes * 60)
                default:
                    return nil
                }
            }
            guard index == bytes.count else { return nil }
            let seconds = daysSince1970(year: year, month: month, day: day) * 86_400 + hour * 3_600 + minute * 60 + second - offset
            return Date(timeIntervalSince1970: TimeInterval(seconds) + fraction)
        }
    }

    /// Days from 1970-01-01 to a proleptic Gregorian date (days-from-civil, Howard Hinnant).
    static func daysSince1970(year: Int, month: Int, day: Int) -> Int {
        let shifted = month <= 2 ? year - 1 : year
        let era = (shifted >= 0 ? shifted : shifted - 399) / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    static func daysInMonth(_ month: Int, of year: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
}
