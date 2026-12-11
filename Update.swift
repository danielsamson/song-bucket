import CryptoKit
import Foundation

/// Updates come from GitHub releases and are installed only if signed with the project's key.
enum Update {
    static let repo = "danielsamson/song-bucket"
    static let publicKey = "BRMvOYRJ4Fo9L6skZ7z1lhHOd+QD8V4SPjYQyEdPGgI="
    static let archive = "SongBucket-update.zip"
    static let releasesPage = URL(string: "https://github.com/\(repo)/releases/latest")!

    struct Release: Equatable {
        let version: String
        let zip: URL
        let signature: URL
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The database only says "something newer exists"; the update itself still comes from GitHub and is signature-checked.
    /// A version from the database is ignored unless it looks like one.
    static func isNudge(_ dbVersion: String?, current: String = currentVersion) -> Bool {
        guard let v = dbVersion, v.range(of: #"^[0-9]{1,3}(\.[0-9]{1,3}){1,3}$"#, options: .regularExpression) != nil else { return false }
        return isNewer(v, than: current)
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedDescending
    }

    static func parse(_ data: Data) -> Release? {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Latest: Decodable { let tag_name: String; let assets: [Asset] }
        guard let latest = try? JSONDecoder().decode(Latest.self, from: data) else { return nil }
        func asset(_ name: String) -> URL? {
            latest.assets.first { $0.name == name }?.browser_download_url
        }
        let version = latest.tag_name.hasPrefix("v") ? String(latest.tag_name.dropFirst()) : latest.tag_name
        guard let zip = asset(archive), let signature = asset(archive + ".sig") else { return nil }
        return Release(version: version, zip: zip, signature: signature)
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Failure(errorDescription: "Couldn't reach GitHub.")
        }
        return data
    }

    /// The latest release, if it is newer than this copy.
    static func available(over current: String = currentVersion) async throws -> Release? {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        guard let release = parse(try await fetch(url)), isNewer(release.version, than: current) else { return nil }
        return release
    }

    /// Checks the signature, unpacks and inspects the new app. Nothing installed is touched.
    static func stage(zip: Data, signature: Data, publicKey: String = publicKey,
                      newerThan current: String, bundleID: String) throws -> URL {
        let text = String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let keyData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let sig = Data(base64Encoded: text), key.isValidSignature(sig, for: zip) else {
            throw Failure(errorDescription: "That update isn't signed correctly, so it wasn't installed.")
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("songbucket-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let file = work.appendingPathComponent(archive)
        try zip.write(to: file)
        try run("/usr/bin/ditto", ["-x", "-k", file.path, work.path])
        let app = work.appendingPathComponent("Song Bucket.app")
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        // The version inside must really be newer, so an old signed release can't be replayed.
        guard info?["CFBundleIdentifier"] as? String == bundleID,
              let version = info?["CFBundleShortVersionString"] as? String, isNewer(version, than: current) else {
            throw Failure(errorDescription: "That update doesn't look right, so it wasn't installed.")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        return app
    }

    static func swap(_ installed: URL, with staged: URL) throws {
        _ = try FileManager.default.replaceItemAt(installed, withItemAt: staged)
    }

    /// macOS runs a freshly downloaded app from a read-only copy, which can't update itself.
    static func canReplace(_ app: URL) -> Bool {
        app.pathExtension == "app" && !app.path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    static func install(_ release: Release, over app: URL, bundleID: String) async throws {
        let staged = try stage(zip: try await fetch(release.zip), signature: try await fetch(release.signature),
                               newerThan: currentVersion, bundleID: bundleID)
        try swap(app, with: staged)
    }

    /// Opens the new copy once this one has quit.
    static func relaunch(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"",
                             "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try process.run()
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure(errorDescription: "Couldn't unpack the update.")
        }
    }
}
