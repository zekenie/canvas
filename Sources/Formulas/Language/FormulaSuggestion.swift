// The name a mistyped one was probably meant as. One slip in a short word, and one more for every three letters: `due` is not `me`.

enum FormulaSuggestion {
    /// What a mistyped name was probably meant as, written as it would stand at `place`: the nearest of what the shapes answer to
    /// (`labels`) and of the words every shape does. Nil where none is near enough, and where the nearest can't be said there.
    static func meant(by word: String, among labels: [String], at place: FormulaNameUse.Place) -> String? {
        // The day and the shape itself are the language's before any value is called so, and no words of it after a dot.
        let isOwn = { (word: String) in word == FormulaWord.today.rawValue || word == FormulaWord.me.rawValue }
        let own = place == .step ? [] : FormulaWord.offered.filter(isOwn), names = own + labels + FormulaWord.offered.filter { !isOwn($0) }
        guard let at = index(ofNearest: word, among: names) else { return nil }
        return (own.count..<own.count + labels.count).contains(at) ? place.writing(names[at])?.text : names[at]
    }

    /// The nearest of `names` to `word`, compared by their letters and digits; nil where none is near enough.
    static func nearest(to word: String, among names: [String]) -> String? { index(ofNearest: word, among: names).map { names[$0] } }

    /// Where the nearest is: the first of those as near as each other.
    private static func index(ofNearest word: String, among names: [String]) -> Int? {
        let wanted = Array(FormulaWords.plain(word))
        let most = max(1, wanted.count / 3)
        var best: Int?, score = most + 1
        for (at, name) in names.enumerated() {
            let distance = Self.distance(wanted, Array(FormulaWords.plain(name)))
            if distance < score {
                score = distance
                best = at
            }
        }
        return best
    }

    /// Letters put in, left out, changed, or two of them swapped.
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var beforeLast = [Int](), last = Array(0...b.count)
        for i in stride(from: 1, through: a.count, by: 1) {
            var row = [i]
            for j in stride(from: 1, through: b.count, by: 1) {
                var best = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { best = min(best, beforeLast[j - 2] + 1) }
                row.append(best)
            }
            beforeLast = last
            last = row
        }
        return last[b.count]
    }
}
