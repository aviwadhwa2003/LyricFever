//
//  SandboxMigration.swift
//  Lyric Fever
//
//  Lyric Fever used to be sandboxed, which kept its preferences and saved lyrics inside
//  ~/Library/Containers/<bundle-id>. Without the sandbox, both are read from ~/Library, so
//  this copies them over once. The container is left untouched.
//

#if os(macOS)
import CoreData

enum SandboxMigration {
    private static let completedKey = "didMigrateOutOfSandbox"

    static func runIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: completedKey), let bundleID = Bundle.main.bundleIdentifier else {
            return
        }
        let fileManager = FileManager.default
        let containerLibrary = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(bundleID)/Data/Library")
        do {
            try migrateLyricsStore(from: containerLibrary)
            try migratePreferences(from: containerLibrary.appendingPathComponent("Preferences/\(bundleID).plist"))
            defaults.set(true, forKey: completedKey)
        } catch {
            // Leave the flag unset so the next launch tries again
            print("SandboxMigration: failed: \(error)")
        }
    }

    private static func migratePreferences(from url: URL) throws {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return
        }
        guard let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return
        }
        for (key, value) in values {
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    private static func migrateLyricsStore(from containerLibrary: URL) throws {
        let fileManager = FileManager.default
        let destination = NSPersistentContainer.defaultDirectoryURL()
        let source = containerLibrary
            .appendingPathComponent("Application Support")
            .appendingPathComponent(destination.lastPathComponent)
        let storeName = "Lyrics.sqlite"
        do {
            _ = try source.appendingPathComponent(storeName).checkResourceIsReachable()
        } catch CocoaError.fileReadNoSuchFile {
            return
        }
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        // The -wal and -shm files belong to the database and have to move with it
        for fileName in [storeName, storeName + "-wal", storeName + "-shm"] {
            let from = source.appendingPathComponent(fileName)
            let to = destination.appendingPathComponent(fileName)
            // An older, pre-sandbox store may already be here. Keep it as a backup.
            if fileManager.fileExists(atPath: to.path) {
                let backup = destination.appendingPathComponent(fileName + ".pre-migration")
                try? fileManager.removeItem(at: backup)
                try fileManager.moveItem(at: to, to: backup)
            }
            if fileManager.fileExists(atPath: from.path) {
                try fileManager.copyItem(at: from, to: to)
            }
        }
    }
}
#endif
