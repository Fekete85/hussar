import XCTest

extension XCUIElement {
    /// The visible text of a static text: macOS reports it as the value or the label.
    var text: String {
        if let v = value as? String, !v.isEmpty { return v }
        return label
    }
}

/// Matches an element whose text (label or value) matches a regular expression.
func textMatches(_ regex: String) -> NSPredicate {
    NSPredicate(format: "label MATCHES %@ OR value MATCHES %@", regex, regex)
}
