import Foundation

/// Resolves localized strings from Veil's .lproj bundles, automatically following macOS system language.
func L(_ key: String) -> String {
    return NSLocalizedString(key, tableName: "Localizable", bundle: .main, value: key, comment: "")
}

func L(_ key: String, _ args: CVarArg...) -> String {
    let format = L(key)
    return String(format: format, locale: Locale.current, arguments: args)
}
