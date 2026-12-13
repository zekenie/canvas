import Foundation

// How the name of a value or a row reads in a sentence: one of a row's (`entry` of `entries`), whose it is (`orders’`), and a yes or no as
// what some of a row's are and others aren't (`unpaid orders’ total`, `orders’ total that aren’t late`).

enum NameWords {
    /// `orders’`, `staff’s`.
    static func possessive(_ word: String) -> String { word + (word.hasSuffix("s") ? "’" : "’s") }

    // MARK: One of several

    /// One of what a row's name says several of: `order` of `orders`. A name that is no plural is itself.
    static func one(of label: String) -> String {
        let last = label.split(separator: " ").last.map(String.init) ?? label, one = one(ofWord: last)
        return label.dropLast(last.count) + one
    }

    private static let irregular = [
        "people": "person", "children": "child", "men": "man", "women": "woman", "shelves": "shelf", "halves": "half", "leaves": "leaf", "knives": "knife",
        "movies": "movie", "cookies": "cookie", "calories": "calorie", "caches": "cache", "heroes": "hero", "echoes": "echo", "potatoes": "potato", "tomatoes": "tomato",
        "lenses": "lens", "canvases": "canvas", "aliases": "alias", "atlases": "atlas", "gases": "gas", "buses": "bus", "bonuses": "bonus", "statuses": "status", "viruses": "virus",
        "campuses": "campus",
    ]
    private static let same: Set<String> = ["news", "series", "species", "canvas", "atlas", "alias", "gas", "lens", "means", "goods", "always"]

    private static func one(ofWord word: String) -> String {
        let plain = word.lowercased()
        if let one = irregular[plain] { return word.first?.isUppercase == true ? one.prefix(1).uppercased() + one.dropFirst() : one }
        guard plain.hasSuffix("s"), plain.count > 2, !same.contains(plain), !["ss", "us", "is"].contains(where: plain.hasSuffix) else { return word }
        // `ties` and `pies` are of a `tie` and a `pie`.
        if plain.hasSuffix("ies"), plain.count > 4 { return word.dropLast(3) + "y" }
        if ["sses", "xes", "zzes", "ches", "shes"].contains(where: plain.hasSuffix) { return String(word.dropLast(2)) }
        return String(word.dropLast())
    }

    // MARK: A yes or no

    /// What `un` goes before and still says the opposite.
    private static let undone: Set<String> = [
        "paid", "read", "seen", "sold", "known", "shipped", "opened", "verified", "approved", "assigned", "resolved", "finished", "published", "confirmed", "checked", "answered", "used",
        "signed", "reviewed", "tested", "planned", "scheduled", "billed", "packed", "named", "claimed", "settled", "available", "fulfilled",
    ]

    /// A yes or no called so, as a sentence about one shape or some says it.
    struct Flag {
        /// `is paid`, `has stock`, and the opposite.
        let `is`: String
        let isnt: String
        /// What follows `when`: `paid`, `it has stock`.
        let when: String
        /// `are paid`, `have stock`, and the opposite.
        let are: String
        let arent: String
        /// What stands before the name of those that are, for one word: `paid orders`; nil for what doesn't (`in stock`).
        let before: String?
        /// What stands before the name of those that aren't, where there is such a word: `unpaid orders`.
        let beforeNot: String?
        /// The opposite, as the name of a value says it: `unpaid`, `not late`.
        let opposite: String

        init(_ label: String) {
            let words = label.split(separator: " ").map(String.init), first = words.first?.lowercased()
            if words.count > 1, first == "has" || first == "have" {
                let what = words.dropFirst().joined(separator: " ")
                (`is`, isnt, when) = ("has \(what)", "doesn’t have \(what)", "it has \(what)")
                (are, arent, before, beforeNot, opposite) = ("have \(what)", "don’t have \(what)", nil, nil, "no \(what)")
                return
            }
            let what = words.count > 1 && first == "is" ? words.dropFirst().joined(separator: " ") : label, isOne = !what.contains(" ")
            (`is`, isnt, when) = ("is \(what)", "isn’t \(what)", what)
            (are, arent) = ("are \(what)", "aren’t \(what)")
            before = isOne ? what : nil
            beforeNot = isOne && undone.contains(what.lowercased()) ? "un" + what : nil
            opposite = beforeNot ?? "not \(what)"
        }
    }
}
