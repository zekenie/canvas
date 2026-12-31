import Foundation

/// The values in a page's front matter that pulls write words into, quoted where YAML needs it. Where they are is told by the page, whose
/// markers have nothing YAML reads in them, never by the words written, which may have anything. Everything else stays as it was.
///
/// What a pull's lines are found by (`PulledBack`) is the page with the words as they are (`plain`); what's written is that with the values
/// quoted (`quoted`).
struct FrontValues {
    private enum Style { case plain, double, single }

    /// One value: a field's, a list's item's or a map's.
    private struct Value {
        /// Its field's name, and which of that field's values it is: what the same value of another reading of the page is told by.
        let key: String
        /// What it says, its quotes among it, UTF-16.
        var range: Range<Int>
        let isInList: Bool
    }

    /// How each value of the page that has a pull is written, by its key.
    private let styles: [String: Style]

    /// The page with the words as they are, its markers still in it.
    private let base: String

    init(of page: String) {
        let markers = PullMarker.all(in: page)
        // Read without the lines pulls have to themselves, which are no fields of its own wherever they stand.
        let typed = NSMutableString(string: page)
        for line in markers.reversed().compactMap(\.line) { typed.deleteCharacters(in: NSRange(line)) }
        guard !markers.isEmpty, let matter = FrontMatter(typed as String), matter.problem == nil else {
            (styles, base) = ([:], page)
            return
        }
        let source = page as NSString
        let pulled = Self.values(in: page).filter { value in markers.contains { value.range.overlaps($0.range) } }
        styles = Dictionary(pulled.map { ($0.key, Self.style(of: source.substring(with: NSRange($0.range)))) }) { first, _ in first }
        base = Self.plain(page, styles)
    }

    /// A text of the page, its values with pulls as they read, the quotes the page has kept: what's typed in a quoted one loses its escapes,
    /// and one quoted only as it was written loses its quotes.
    func plain(_ text: String) -> String { Self.plain(text, styles) }

    private static func plain(_ text: String, _ styles: [String: Style]) -> String {
        replacing(in: text, values(in: text), styles) { said, style, _ in
            let found = Self.style(of: said)
            guard found != .plain, let read = Self.read(said, as: found) else { return nil }
            return style == .plain ? read : Self.wrapped(read, in: style)
        }
    }

    /// What's written of the page: `text` is it, as `plain` has it, with each pull's words at `spans`, one for each marker, in order.
    func quoted(_ text: String, spans: [PulledSpan]) -> String {
        let markers = PullMarker.all(in: base)
        guard !styles.isEmpty, spans.count == markers.count else { return text }
        let ending = SourceLines.end(of: text).utf16.count, source = text as NSString
        // Where a place of the page is in what was written.
        func written(_ offset: Int) -> Int {
            zip(markers, spans).reduce(offset) { at, pull in
                let (marker, span) = pull, taken = marker.line ?? marker.range
                // A place inside what was taken, the line of a pull that was left out, is where that was.
                if taken.lowerBound < offset, offset < taken.upperBound { return at - (offset - taken.lowerBound) }
                guard taken.upperBound <= offset else { return at }
                let ended = marker.line != nil && !span.range.isEmpty && taken.upperBound > marker.range.upperBound ? ending : 0
                return at + span.range.count + ended - taken.count
            }
        }
        let moved = Self.values(in: base, asPlain: styles).filter { styles[$0.key] != nil }.map { value in
            var value = value
            let start = written(value.range.lowerBound)
            value.range = start..<min(source.length, max(start, written(value.range.upperBound)))
            return value
        }
        return Self.replacing(in: text, moved, styles, Self.encoded)
    }

    /// A page read back from what's plain, with its values quoted again where they need it.
    func quoted(_ page: String) -> String { Self.replacing(in: page, Self.values(in: page, asPlain: styles), styles, Self.encoded) }

    private static func replacing(in text: String, _ found: [Value], _ styles: [String: Style], _ new: (String, Style, Bool) -> String?) -> String {
        guard !styles.isEmpty else { return text }
        let result = NSMutableString(string: text)
        for value in found.reversed() {
            guard let style = styles[value.key], let words = new(result.substring(with: NSRange(value.range)), style, value.isInList) else { continue }
            result.replaceCharacters(in: NSRange(value.range), with: words)
        }
        return result as String
    }

    // MARK: Writing one

    private static func style(of said: String) -> Style { said.first == "\"" ? .double : said.first == "'" ? .single : .plain }

    private static func wrapped(_ words: String, in style: Style) -> String {
        switch style {
        case .plain: words
        case .double: "\"" + words + "\""
        case .single: "'" + words + "'"
        }
    }

    /// A value as it's to be written, from how it reads with the page's quotes: nil to leave it.
    private static func encoded(_ said: String, _ style: Style, _ isInList: Bool) -> String? {
        switch style {
        case .plain:
            let words = said.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
            // Between brackets nothing is no item, and after a dash a tab is no blank.
            let isSafe = !said.hasPrefix("\t") && (words.isEmpty && !isInList
                || FrontMatter.isPlain(words) && !(isInList && words.contains { ",[]{}".contains($0) }))
            return isSafe ? nil : wrapped(eachLine(said, escaped), in: .double)
        case .double, .single:
            guard said.count > 1, said.first == said.last else { return nil }
            let words = String(said.dropFirst().dropLast())
            return wrapped(style == .double ? eachLine(words, escaped) : words.replacingOccurrences(of: "'", with: "''"), in: style)
        }
    }

    /// Each line by itself, its end kept: a quoted value over several lines reads as its lines a space apart, as a plain one does.
    private static func eachLine(_ words: String, _ change: (String) -> String) -> String {
        words.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { change(String($0)) }.joined(separator: SourceLines.end(of: words))
    }

    private static func escaped(_ line: String) -> String { FrontMatter.escaped(line) ?? line }

    /// What a quoted value says, its lines kept; nil for one that isn't closed or can't be read.
    private static func read(_ said: String, as style: Style) -> String? {
        guard said.count > 1, said.first == said.last else { return nil }
        let words = String(said.dropFirst().dropLast())
        guard style == .double else { return words.replacingOccurrences(of: "''", with: "'") }
        var isRead = true
        let read = eachLine(words) { line in
            // A tab typed as it is stays one.
            let quoted = "\"" + line.replacingOccurrences(of: "\t", with: "\\t") + "\""
            guard let read = try? JSONDecoder().decode(String.self, from: Data(quoted.utf8)), !read.contains(where: \.isNewline) else {
                isRead = false
                return line
            }
            return read
        }
        return isRead ? read : nil
    }

    // MARK: Finding them

    private static let line = try! NSRegularExpression(pattern: "^([ \\t]*(?:-(?:[ \\t]+|$))*)(?:([A-Za-z0-9_.-]+):(?:[ \\t]+|$))?")

    /// Every value of a text's front matter, in order. `asPlain` says how a key's is written, for a text whose quoted values have their
    /// words unescaped, which only the last quote of a line closes.
    private static func values(in text: String, asPlain: [String: Style]? = nil) -> [Value] {
        guard let matter = FrontMatter(text) else { return [] }
        let source = text as NSString
        let lines = SourceLines.ranges(in: source).filter { $0.upperBound <= matter.range.upperBound }.dropFirst().dropLast()
        var values: [Value] = [], field = "", count = 0
        /// The indent of the line a block of lines is under, of the one a value goes on from, and of a key with nothing after it.
        var block: Int?, open: Int?, waiting: Int?
        // A pull that has a line to itself is no part of a value: its line is stepped over, as though it weren't there.
        let pulledLines = Set(PullMarker.all(in: text).compactMap { $0.line?.lowerBound })
        func add(_ range: Range<Int>, isInList: Bool = false) {
            values.append(Value(key: "\(field) \(count)", range: range, isInList: isInList))
            count += 1
        }
        /// The last value goes on to this line.
        func goOn(_ range: Range<Int>, _ line: String, from start: Int) {
            guard var last = values.popLast() else { return }
            let style = style(of: source.substring(with: NSRange(last.range)))
            last.range = last.range.lowerBound..<range.lowerBound + content(of: line, from: start, style: style, opens: false, asPlain: asPlain != nil).upperBound
            values.append(last)
        }
        func isUnclosed(_ said: String) -> Bool { style(of: said) != .plain && (said.count < 2 || said.first != said.last) }
        for range in lines where !pulledLines.contains(range.lowerBound) {
            let said = source.substring(with: NSRange(range)) as NSString
            let whole = said as String
            // A quoted value goes on till its quote, whatever its lines look like.
            if open != nil, let last = values.last, isUnclosed(source.substring(with: NSRange(last.range))) {
                goOn(range, whole, from: 0)
                continue
            }
            let indent = whole.prefix { $0 == " " || $0 == "\t" }.count, trimmed = whole.trimmingCharacters(in: .whitespaces)
            if let under = block {
                if trimmed.isEmpty || indent > under { continue }
                block = nil
            }
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let head = line.firstMatch(in: whole, range: NSRange(location: 0, length: said.length)) else { continue }
            let key = head.range(at: 2), hasHead = key.location != NSNotFound || trimmed == "-" || trimmed.hasPrefix("- ")
            if !hasHead, let open, indent > open {
                goOn(range, whole, from: indent)
                continue
            }
            if indent == 0, key.location != NSNotFound { (field, count) = (said.substring(with: key), 0) }
            var start = hasHead ? head.range.upperBound : indent
            if !hasHead, waiting.map({ indent > $0 }) != true { continue }
            (open, waiting) = (nil, nil)
            guard start < said.length else {
                waiting = indent
                continue
            }
            let rest = said.substring(from: start)
            if rest.hasPrefix("|") || rest.hasPrefix(">") {
                block = indent
            } else if rest.hasPrefix("[") {
                for item in items(of: rest) { add(range.lowerBound + start + item.lowerBound..<range.lowerBound + start + item.upperBound, isInList: true) }
            } else if !rest.hasPrefix("{") {
                let found = content(of: whole, from: start, style: asPlain?["\(field) \(count)"] ?? style(of: rest), opens: true, asPlain: asPlain != nil)
                start = found.lowerBound
                add(range.lowerBound + start..<range.lowerBound + found.upperBound)
                open = hasHead ? indent : indent - 1
            }
        }
        return values
    }

    /// Where a line's value is in it, from `start` to its closing quote, or short of a comment and the blanks at its end.
    private static func content(of line: String, from start: Int, style: Style, opens: Bool, asPlain: Bool) -> Range<Int> {
        let said = line as NSString
        // Past the quote that opens it, on the line that has it.
        let inside = opens ? start + 1 : start
        var end = said.length
        if style != .plain {
            let quote = style == .double ? "\"" : "'"
            var found = said.range(of: quote, options: asPlain ? .backwards : [], range: NSRange(location: inside, length: max(0, end - inside)))
            while !asPlain, found.location != NSNotFound, style == .double, escapes(said, before: found.location) % 2 == 1 {
                found = said.range(of: quote, range: NSRange(location: NSMaxRange(found), length: end - NSMaxRange(found)))
            }
            // `''` is one quote of a single-quoted value.
            while !asPlain, style == .single, found.location != NSNotFound, NSMaxRange(found) < end, said.substring(with: NSRange(location: NSMaxRange(found), length: 1)) == quote {
                found = said.range(of: quote, range: NSRange(location: found.location + 2, length: end - found.location - 2))
            }
            if found.location != NSNotFound { return start..<NSMaxRange(found) }
        } else {
            for comment in [" #", "\t#"] {
                let found = said.range(of: comment, range: NSRange(location: start, length: end - start))
                if found.location != NSNotFound { end = found.location }
            }
        }
        while end > start, [0x20, 0x09].contains(said.character(at: end - 1)) { end -= 1 }
        return start..<end
    }

    private static func escapes(_ line: NSString, before offset: Int) -> Int {
        var count = 0
        while offset - count > 0, line.character(at: offset - count - 1) == 0x5C { count += 1 }
        return count
    }

    /// Where the items of a list in brackets on one line are in it.
    private static func items(of list: String) -> [Range<Int>] {
        let said = list as NSString
        var items: [Range<Int>] = [], start = 1, at = 1, quote: unichar?
        func end(_ offset: Int) {
            var from = start, to = offset
            while from < to, said.character(at: from) == 0x20 { from += 1 }
            while to > from, said.character(at: to - 1) == 0x20 { to -= 1 }
            if to > from { items.append(from..<to) }
        }
        while at < said.length {
            let character = said.character(at: at)
            if let open = quote {
                if character == 0x5C, open == 0x22 { at += 1 } else if character == open { quote = nil }
            } else if character == 0x22 || character == 0x27, said.substring(with: NSRange(location: start, length: at - start)).allSatisfy(\.isWhitespace) {
                quote = character
            } else if character == 0x2C || character == 0x5D {
                end(at)
                if character == 0x5D { break }
                start = at + 1
            }
            at += 1
        }
        return items
    }
}
