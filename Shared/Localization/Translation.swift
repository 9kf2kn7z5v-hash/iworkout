import Foundation

/// Texte écrit en français dans le code, avec ses valeurs. Sa clé remplace chaque valeur par {1}, {2}…
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
    enum Piece: Sendable { case text(String), value(String, Int?) }
    let pieces: [Piece]

    public init(stringLiteral value: String) { pieces = [.text(value)] }
    public init(stringInterpolation: StringInterpolation) { pieces = stringInterpolation.pieces }

    public struct StringInterpolation: StringInterpolationProtocol {
        var pieces: [Piece] = []

        public init(literalCapacity: Int, interpolationCount: Int) { pieces.reserveCapacity(interpolationCount * 2 + 1) }
        public mutating func appendLiteral(_ literal: String) { if !literal.isEmpty { pieces.append(.text(literal)) } }
        public mutating func appendInterpolation(_ value: Int) { pieces.append(.value(String(value), value)) }
        public mutating func appendInterpolation<Value>(_ value: Value) { pieces.append(.value("\(value)", nil)) }
    }

    var key: String {
        var rank = 0
        return pieces.reduce(into: "") { key, piece in
            switch piece {
            case .text(let text): key += text
            case .value: rank += 1; key += "{\(rank)}"
            }
        }
    }

    /// Valeurs affichées. `grouped` sépare les milliers, comme `Text` le fait pour un entier.
    func values(grouped: Bool) -> [String] {
        pieces.compactMap { piece in
            guard case .value(let text, let number) = piece else { return nil }
            guard grouped, let number, abs(number) >= 1_000 else { return text }
            return number.formatted(.number.locale(.app))
        }
    }

    func french(grouped: Bool) -> String {
        var values = values(grouped: grouped)[...]
        return pieces.reduce(into: "") { result, piece in
            if case .text(let text) = piece { result += text } else { result += values.removeFirst() }
        }
    }
}

/// Texte dans la langue de l'app. Sans traduction, le français reste affiché.
public func tr(_ phrase: Phrase) -> String { Translations.text(phrase, grouped: false) }

/// Même chose, avec les milliers séparés dans les entiers.
public func tr(grouped phrase: Phrase) -> String { Translations.text(phrase, grouped: true) }

/// Traduit une valeur gardée en français : nom d'activité, choix enregistré, note d'une séance importée.
public func tr(stored value: String) -> String { Translations.stored(value) }

enum Translations {
    static func text(_ phrase: Phrase, grouped: Bool, in language: AppLanguage = .current) -> String {
        guard language != .french, let found = entries(language).texts[phrase.key] else { return phrase.french(grouped: grouped) }
        return fill(found, phrase.values(grouped: grouped))
    }

    static func stored(_ value: String, in language: AppLanguage = .current) -> String {
        guard language != .french, !value.isEmpty else { return value }
        let table = entries(language)
        if let found = table.texts[value] { return fill(found, []) }
        // « Importée depuis Santé » : la clé est « Importée depuis {1} ».
        for pattern in table.patterns {
            if let values = pattern.values(in: value) { return fill(pattern.result, values.map { value in
                    // Une valeur peut être une liste : « FC, puissance ».
                    value.components(separatedBy: ", ").map { table.texts[$0] ?? $0 }.joined(separator: ", ")
                }) }
        }
        return value
    }

    /// Mot compté : « 3 séances » cherche « séance », puis « #séance » pour son pluriel.
    static func plural(_ count: Int, _ word: String, in language: AppLanguage = .current) -> String? {
        guard language != .french, let one = entries(language).texts[word] else { return nil }
        return "\(count) " + (abs(count) == 1 ? one : entries(language).texts["#" + word] ?? one + "s")
    }

    /// Place les valeurs dans « {1} » et choisit la forme dans « {1:séance/séances} ».
    static func fill(_ template: String, _ values: [String]) -> String {
        guard template.contains("{") else { return template }
        var result = "", rest = template[...]
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            result += rest[..<open]
            let parts = rest[rest.index(after: open)..<close].split(separator: ":", maxSplits: 1)
            if let rank = parts.first.flatMap({ Int($0) }), values.indices.contains(rank - 1) {
                let value = values[rank - 1]
                if parts.count == 2 {
                    let forms = parts[1].split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
                    result += value == "1" || value == "-1" || value.isEmpty ? forms[0] : forms.last ?? forms[0]
                } else {
                    result += value
                }
            }
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    struct Table: Sendable {
        struct Pattern: Sendable {
            /// Textes fixes autour des valeurs : un de plus que de valeurs.
            let fixed: [String], result: String

            func values(in text: String) -> [String]? {
                guard let first = fixed.first, let last = fixed.last, text.count >= first.count + last.count,
                      text.hasPrefix(first), text.hasSuffix(last) else { return nil }
                var rest = text.dropFirst(first.count).dropLast(last.count), values: [String] = []
                for part in fixed.dropFirst().dropLast() {
                    guard let found = rest.range(of: part) else { return nil }
                    values.append(String(rest[..<found.lowerBound]))
                    rest = rest[found.upperBound...]
                }
                return values + [String(rest)]
            }
        }
        let texts: [String: String]
        /// Phrases retrouvées dans un texte déjà composé.
        let patterns: [Pattern]
    }

    static func entries(_ language: AppLanguage) -> Table {
        switch language {
        case .french: Table(texts: [:], patterns: [])
        case .english: english
        case .spanish: spanish
        }
    }

    private static let english = load(.english), spanish = load(.spanish)

    /// Seules ces phrases sont enregistrées ou gardées déjà composées, en français.
    static let composed = [
        "Importée depuis {1}", "Mesures {1}",
        "Chevauchement retiré de la séance la plus récente · {1}", "Moyenne estimée par durée active à partir des résumés · {1}",
        "Série de distance ajustée au total déclaré pour la portion {1}.", "{1} points GPS écartés. La distance enregistrée est conservée.",
        "Altitude corrigée de {1} m.",
        "Altitude GPS : estimation, deadband {1} m. Les tronçons sans altitude valide ou avec un trou GPS de plus de 60 s ne sont pas classés."
    ]

    private static func load(_ language: AppLanguage) -> Table {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: LanguageState.self)
        #endif
        guard let url = bundle.url(forResource: language.rawValue, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let texts = try? JSONDecoder().decode([String: String].self, from: data) else { return Table(texts: [:], patterns: []) }
        return Table(texts: texts, patterns: composed.compactMap { key in
            texts[key].map { Table.Pattern(fixed: key.replacingOccurrences(of: "\\{[0-9]+\\}", with: "\u{0}", options: .regularExpression).components(separatedBy: "\u{0}"), result: $0) }
        })
    }
}
