import Canvas
import Mentions
import TestKit

// Mention text added to (`ScopedMentionText.appending`), and the refusal of a default that is no text card.

@MainActor let textCardTests = Suite("Text cards", [
    test("text added to text goes on a line of its own, and either alone where the other says nothing") {
        let a = MentionText(plain: "a"), b = MentionText(plain: "b")
        expectEqual(a.appending(b), MentionText(plain: "a\nb"))
        expectEqual(MentionText(plain: "a\n").appending(b), MentionText(plain: "a\nb"))
        expectEqual(MentionText(plain: "  ").appending(b), b)
        expectEqual(a.appending(MentionText(plain: "")), a)
    },
])
