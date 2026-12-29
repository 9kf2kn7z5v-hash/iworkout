import Foundation

/// Muscles et séries saisis ou corrigés sur l'iPhone. La séance reçue de la montre n'est jamais réécrite :
/// la correction la remplace à l'affichage et s'annule.
public actor StrengthStore {
    public static let shared = StrengthStore()
    private let file: URL

    public init(directory: URL? = nil) {
        file = (directory ?? StorageLocation.support).appendingPathComponent("Strength-v1.plist")
    }

    public func load() throws -> [UUID: StrengthLog] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try PropertyListDecoder().decode([UUID: StrengthLog].self, from: Data(contentsOf: file))
    }

    /// `nil` retire la correction.
    @discardableResult
    public func set(_ log: StrengthLog?, for key: UUID) throws -> [UUID: StrengthLog] {
        var logs = try load()
        guard logs[key] != log else { return logs }
        logs[key] = log
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var options: Data.WritingOptions = .atomic
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try encoder.encode(logs).write(to: file, options: options)
        return logs
    }
}
