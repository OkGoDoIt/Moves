import Foundation

/// Every word the year in review shows, read from JSON so the wording can be edited in
/// one place without touching a view.
///
/// The text lives in `YearReviewCopy.json` (story frames), `YearReviewFlowCopy.json`
/// (questions and the screens around them), and `FlightFilmCopy.json` (the flight video):
/// a flat object of key → English text, with `{name}` placeholders. Views ask by key:
///
///     YearReviewCopy.text("countries.title")
///     YearReviewCopy.text("cover.callout", ["countries": "7", "cities": "12"])
///
/// A key that is missing shows as the key itself, so a typo is visible on screen and in
/// `YearReviewCopyTests`. This is deliberately not `String(localized:)`: the catalog is
/// re-extracted by Xcode on every build and cannot be edited as a list.
enum YearReviewCopy {
    static let files = ["YearReviewCopy", "YearReviewFlowCopy", "FlightFilmCopy"]

    private static let table: [String: String] = load(from: .main)

    static func load(from bundle: Bundle) -> [String: String] {
        var merged: [String: String] = [:]
        for name in files {
            guard let url = bundle.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let entries = try? JSONDecoder().decode([String: String].self, from: data) else { continue }
            merged.merge(entries) { _, new in new }
        }
        return merged
    }

    static func has(_ key: String) -> Bool { table[key] != nil }

    static func text(_ key: String, _ values: [String: String] = [:]) -> String {
        fill(table[key] ?? key, values)
    }

    /// Replaces `{name}` with its value; an unknown placeholder is left as written. A value
    /// that is empty (the unit, when the story shows both units in each number) closes up
    /// the space it leaves.
    static func fill(_ template: String, _ values: [String: String]) -> String {
        guard !values.isEmpty, template.contains("{") else { return template }
        var result = template
        var emptied = false
        for (name, value) in values {
            let placeholder = "{\(name)}"
            if value.isEmpty, result.contains(placeholder) { emptied = true }
            result = result.replacingOccurrences(of: placeholder, with: value)
        }
        guard emptied else { return result }
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
