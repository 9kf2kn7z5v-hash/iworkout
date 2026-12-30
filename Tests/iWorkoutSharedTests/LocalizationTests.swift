import XCTest
@testable import iWorkoutShared

/// Les textes sont lus dans une langue donnée, sans changer celle de l'app : les autres tests restent en français.
final class LocalizationTests: XCTestCase {
    func testDeviceLanguageIsUsedWhenKnownAndEnglishOtherwise() {
        XCTAssertEqual(AppLanguage.preferred(among: ["es-MX", "fr-FR"]), .spanish)
        XCTAssertEqual(AppLanguage.preferred(among: ["fr-CA"]), .french)
        XCTAssertEqual(AppLanguage.preferred(among: ["de-DE", "es-ES", "en-GB"]), .spanish)
        XCTAssertEqual(AppLanguage.preferred(among: ["ja-JP"]), .english)
        XCTAssertEqual(AppLanguage.preferred(among: []), .english)
    }

    func testSettingDefaultsToSystemAndSurvivesOlderFiles() throws {
        XCTAssertNil(AppSettings().language)
        var settings = AppSettings()
        settings.language = AppLanguage.spanish.rawValue
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data).language, "es")

        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields["language"] = nil
        XCTAssertNil(try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: fields)).language)
        fields["language"] = 3
        XCTAssertNil(try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: fields)).language)
    }

    func testValuesAndPluralsFollowTheLanguage() {
        XCTAssertEqual(Translations.text("Semaine \(3)", grouped: false, in: .french), "Semaine 3")
        XCTAssertEqual(Translations.plural(1, "séance", in: .english), "1 workout")
        XCTAssertEqual(Translations.plural(3, "séance", in: .english), "3 workouts")
        XCTAssertEqual(Translations.plural(3, "séance", in: .spanish), "3 entrenos")
        XCTAssertNil(Translations.plural(3, "séance", in: .french))
        XCTAssertEqual(Translations.fill("{2} de {1:a/b}", ["1", "x"]), "x de a")
        XCTAssertEqual(Translations.fill("{2} de {1:a/b}", ["4", "x"]), "x de b")
    }

    func testStoredFrenchValuesAreTranslated() {
        XCTAssertEqual(Translations.stored("Course à pied", in: .spanish), "Carrera")
        XCTAssertEqual(Translations.stored("Importée depuis Garmin", in: .english), "Imported from Garmin")
        XCTAssertEqual(Translations.stored("Importée depuis Santé", in: .english), "Imported from Health")
        XCTAssertEqual(Translations.stored("Moyenne estimée par durée active à partir des résumés · FC, puissance", in: .english),
                       "Average estimated by active time from the summaries · HR, power")
        // Un titre choisi par l'utilisateur n'est jamais modifié.
        XCTAssertEqual(Translations.stored("Mon grand tour", in: .english), "Mon grand tour")
    }

    func testEveryComposedPhraseIsKnown() {
        for language in [AppLanguage.english, .spanish] {
            XCTAssertEqual(Translations.entries(language).patterns.count, Translations.composed.count)
        }
    }

    func testBothLanguagesHaveTheSameTextsAndNoUnknownValue() {
        let english = Translations.entries(.english).texts, spanish = Translations.entries(.spanish).texts
        XCTAssertGreaterThan(english.count, 3_000)
        XCTAssertEqual(Set(english.keys), Set(spanish.keys))
        for (key, text) in Array(english) + Array(spanish) {
            XCTAssertTrue(Self.ranks(text).isSubset(of: Self.ranks(key)), "\(key) → \(text)")
        }
    }

    /// Tout texte du code passé à `tr` doit avoir ses traductions.
    func testEveryTextOfTheAppIsTranslated() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let known = Translations.entries(.english).texts
        var found = 0
        for folder in ["Shared", "iOS", "Watch", "Widgets"] {
            guard let files = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" && !file.path.contains("/Localization/") {
                guard let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
                for key in Self.keys(in: source) {
                    found += 1
                    XCTAssertNotNil(known[key], "\(file.lastPathComponent) : « \(key) » n’est pas traduit")
                }
            }
        }
        // Sur un appareil, les sources ne sont pas là.
        if found == 0 { throw XCTSkip("Sources introuvables") }
        XCTAssertGreaterThan(found, 2_500)
    }

    private static func ranks(_ text: String) -> Set<String> {
        Set(text.components(separatedBy: "{").dropFirst().map { String($0.prefix { $0.isNumber }) })
    }

    /// Clés des appels `tr("…")` et `tr(grouped: "…")`, chaque valeur remplacée par {1}, {2}…
    private static func keys(in source: String) -> [String] {
        let text = Array(source.utf8), quote = UInt8(ascii: "\""), slash = UInt8(ascii: "\\"), open = UInt8(ascii: "(")
        var result: [String] = []
        for call in ["tr(\"", "tr(grouped: \""] {
            let call = Array(call.utf8)
            var start = 0
            while start + call.count < text.count {
                guard text[start] == call[0], text[start..<start + call.count].elementsEqual(call),
                      start == 0 || !isWord(text[start - 1]) else { start += 1; continue }
                var i = start + call.count, bytes: [UInt8] = [], rank = 0
                start = i
                // Les textes sur plusieurs lignes ont leur propre indentation : ils sont vérifiés à la main.
                if i + 1 < text.count, text[i] == quote, text[i + 1] == quote { continue }
                while i < text.count, text[i] != quote {
                    guard text[i] == slash else { bytes.append(text[i]); i += 1; continue }
                    i += 1
                    if text[i] == open {
                        i = end(ofValue: i, text)
                        rank += 1
                        bytes += Array("{\(rank)}".utf8)
                    } else if text[i] == UInt8(ascii: "u") {
                        let end = text[i...].firstIndex(of: UInt8(ascii: "}")) ?? i
                        let code = String(decoding: text[(i + 2)..<end], as: UTF8.self)
                        if let scalar = UInt32(code, radix: 16).flatMap(Unicode.Scalar.init) { bytes += Array(String(Character(scalar)).utf8) }
                        i = end + 1
                    } else {
                        bytes.append(text[i] == UInt8(ascii: "n") ? 10 : text[i])
                        i += 1
                    }
                }
                result.append(String(decoding: bytes, as: UTF8.self))
            }
        }
        return result
    }

    /// Position qui suit la parenthèse fermant la valeur ouverte en `start`, textes imbriqués compris.
    private static func end(ofValue start: Int, _ text: [UInt8]) -> Int {
        var i = start, depth = 0
        while i < text.count {
            switch text[i] {
            case UInt8(ascii: "("): depth += 1
            case UInt8(ascii: ")"):
                depth -= 1
                if depth == 0 { return i + 1 }
            case UInt8(ascii: "\""):
                i += 1
                while i < text.count, text[i] != UInt8(ascii: "\"") {
                    guard text[i] == UInt8(ascii: "\\") else { i += 1; continue }
                    i = text[i + 1] == UInt8(ascii: "(") ? end(ofValue: i + 1, text) : i + 2
                }
            default: break
            }
            i += 1
        }
        return i
    }

    private static func isWord(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: "_") || byte == UInt8(ascii: ".") || (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }
}
