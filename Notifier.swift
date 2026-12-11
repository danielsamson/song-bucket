import Foundation
import UserNotifications

/// Tells you when a friend adds songs. Only works from the built app, never in tests.
enum Notifier {
    /// Set by the app: opens the panel on this bucket when a notification is clicked.
    nonisolated(unsafe) static var onOpen: ((String) -> Void)?

    static var available: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// The words of a notification for these new songs.
    static func summary(of songs: [Song], in bucket: String) -> (title: String, body: String) {
        guard let first = songs.first else { return (bucket, "") }
        let people = Set(songs.map(\.addedBy))
        if songs.count == 1 {
            var body = "\(first.addedBy) added \(first.title) · \(first.artist)"
            if let note = first.note { body += "\n“\(note)”" }
            return (bucket, body)
        }
        let who = people.count == 1 ? first.addedBy : "\(people.count) friends"
        return (bucket, "\(who) added \(songs.count) songs")
    }

    /// Lets tests see what would be announced.
    nonisolated(unsafe) static var observe: (([Song], String) -> Void)?

    /// "Ana ❤️ Fasso", or a short tally when there are several.
    static func reactionSummary(_ items: [(Song, Reaction)], in bucket: String) -> (title: String, body: String) {
        guard let (song, r) = items.first else { return (bucket, "") }
        if items.count == 1 { return (bucket, "\(r.name) \(r.emoji) \(song.title)") }
        return (bucket, "\(items.count) new reactions to your songs")
    }

    @MainActor static func reactions(_ items: [(Song, Reaction)], in bucket: String, code: String) {
        observeReactions?(items, bucket)
        guard available else { return }
        deliver(reactionSummary(items, in: bucket), code)
    }

    nonisolated(unsafe) static var observeReactions: (([(Song, Reaction)], String) -> Void)?

    @MainActor static func songsAdded(_ songs: [Song], in bucket: String, code: String) {
        observe?(songs, bucket)
        guard available else { return }
        deliver(summary(of: songs, in: bucket), code)
    }

    private static func deliver(_ words: (title: String, body: String), _ code: String) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .denied: return
            case .notDetermined:
                // macOS asks the first time one is needed.
                center.requestAuthorization(options: [.alert]) { granted, _ in if granted { post(words, code) } }
            default: post(words, code)
            }
        }
    }

    private static func post(_ words: (title: String, body: String), _ code: String) {
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.body = words.body
        content.userInfo = ["code": code]
        // One per bucket: a newer one replaces the older.
        let request = UNNotificationRequest(identifier: "bucket-\(code)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Hears notification clicks.
    final class Listener: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                    withCompletionHandler done: @escaping () -> Void) {
            if let code = response.notification.request.content.userInfo["code"] as? String {
                DispatchQueue.main.async { Notifier.onOpen?(code) }
            }
            done()
        }
    }

    nonisolated(unsafe) static let listener = Listener()

    static func listen() {
        guard available else { return }
        UNUserNotificationCenter.current().delegate = listener
    }
}
