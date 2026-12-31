import Foundation

/// The JSON export. Human-readable, versioned, and checked in full before it replaces anything.
public struct Backup: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    static let maximumBytes = 50_000_000

    public var version = Backup.currentVersion
    public var exportedAt: Date
    public var settings: Preferences
    public var routines: [Routine]
    public var tasks: [RoutineTask]
    public var records: [TaskRecord]

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public init(exportedAt: Date, settings: Preferences, routines: [Routine], tasks: [RoutineTask], records: [TaskRecord]) {
        self.exportedAt = exportedAt
        self.settings = settings
        self.routines = routines
        self.tasks = tasks
        self.records = records
    }

    public init(data: Data) throws {
        guard data.count <= Self.maximumBytes else { throw StoreError("That file is too large to be a DAILY backup.") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do { self = try decoder.decode(Backup.self, from: data) } catch {
            throw StoreError("That file is not a readable DAILY backup.")
        }
        try validate()
    }

    func validate() throws {
        guard version <= Self.currentVersion else {
            throw StoreError("This backup was made by a newer version of DAILY.")
        }
        let routineIDs = Set(routines.map(\.id))
        guard routineIDs.count == routines.count, Set(tasks.map(\.id)).count == tasks.count else {
            throw StoreError("This backup contains duplicate entries.")
        }
        guard tasks.allSatisfy({ routineIDs.contains($0.routineID) }) else {
            throw StoreError("This backup contains tasks without a routine.")
        }
        let clock = 0..<1440
        let palette = settings.customPalette
        let colors = [palette.background, palette.surface, palette.text, palette.secondary,
                      palette.accent, palette.divider, palette.completed] + tasks.compactMap(\.accent)
        guard tasks.allSatisfy({ $0.minute.map(clock.contains) ?? true && (0...1440).contains($0.duration ?? 0)
                  && (0...1440).contains($0.reminder ?? 0) }),
              clock.contains(settings.resetMinute), (1...100).contains(settings.streakGoal),
              colors.allSatisfy({ Palette.rgb($0) != nil }) else {
            throw StoreError("This backup contains values outside the allowed range.")
        }
    }
}
