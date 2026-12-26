import XCTest

/// Reads the source files, so a new text without a translation fails here.
final class LocalizationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Barkeeper")

    private func strings() throws -> [String: String] {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/pt-BR.lproj/Localizable.strings"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    func testEveryTextHasATranslation() throws {
        let translated = try strings()
        let patterns = [
            #"\bL\((?:[^"()]*\? )?"((?:[^"\\]|\\.)+)""#, #"\b(?:Text|Button|Label|TextField|Toggle|help)\("((?:[^"\\]|\\.)+)""#,
            #"\b(?:title|label|detail|subtitle|footnote|placeholder|prompt): "((?:[^"\\]|\\.)+)""#,
            #"\b(?:point|title)\((?:"[^"]*", )?"((?:[^"\\]|\\.)+)""#,
            #"^\s*case \.\w+(?:\([^)]*\))?: "([A-Z][^"\\]*)""#, // titles of enum cases
        ].map { try! NSRegularExpression(pattern: $0, options: .anchorsMatchLines) }
        let ignored: Set<String> = ["DEBUG", "INFO", "NOTICE", "ERROR", "FAULT", "Barkeeper", "magnifyingglass",
                                    "Privacy_Accessibility", "Privacy_ScreenCapture"]
        var missing: Set<String> = []
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !$0.lastPathComponent.hasPrefix("Debug") }
        XCTAssertGreaterThan(files.count, 30)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for pattern in patterns {
                for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    let key = String(text[Range(match.range(at: 1), in: text)!]).replacingOccurrences(of: "\\n", with: "\n")
                    if key.contains("\\") || key.hasPrefix("©") || ignored.contains(key) || translated[key] != nil { continue }
                    missing.insert("\(file.lastPathComponent): \(key)")
                }
            }
        }
        XCTAssertEqual(missing.sorted(), [])
    }

    func testTranslationsKeepTheirPlaceholders() throws {
        for (key, value) in try strings() {
            func placeholders(_ s: String) -> [String] {
                s.matches(of: /%(?:@|lld|\d*\.?\d*f)/).map { String($0.output) }
            }
            XCTAssertEqual(placeholders(key), placeholders(value), key)
        }
    }
}
