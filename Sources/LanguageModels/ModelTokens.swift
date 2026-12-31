/// About how many tokens a text is to a current Claude model: a guess from its length, the same for
/// both ways of signing in (Claude Code's has nothing that counts), so the numbers for the parts of
/// a request add up. Say "about" wherever it is shown.
public enum ModelTokens {
    /// Three bytes to a token: English prose runs a little over that, code and Markdown about that,
    /// and a script whose characters are three bytes each near a token a character. Not measured
    /// against the service.
    public static func estimate(_ text: String) -> Int { (text.utf8.count + 2) / 3 }
}
