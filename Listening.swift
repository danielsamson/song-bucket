import Foundation

/// A friend who is sharing what they're listening to right now.
struct Listener: Codable, Equatable, Identifiable {
    var id: String { device }
    let device: String
    let name: String
    let service: Service
    let trackID: String?
    let title: String
    let artist: String
    let artwork: String?
    let updatedAt: Date

    /// Other people wrote this, so check its shape before showing or opening anything.
    var isSafe: Bool {
        (service == .spotify || service == .appleMusic)
            && (trackID.map { SongLink.isValid($0, for: service) } ?? true)
            && (1...60).contains(name.count) && (1...300).contains(title.count) && artist.count <= 300
            && device.range(of: "^[A-Za-z0-9-]{8,64}$", options: .regularExpression) != nil
            && (artwork.map(Song.isCoverURL) ?? true)
    }

    /// Stays on screen for a little over a missed heartbeat.
    func isLive(at now: Date = Date()) -> Bool { now.timeIntervalSince(updatedAt) < 200 }

    /// What the song is, as a link-less stand-in for playing it.
    var song: Song? {
        guard let trackID else { return nil }
        return Song(service: service, trackID: trackID, country: nil, title: title, artist: artist, seconds: nil,
                    artwork: artwork, addedBy: name, addedAt: updatedAt)
    }
}

extension JSONDecoder {
    func listeners(from data: Data) throws -> [Listener] {
        try decode([Lossy<Listener>].self, from: data).compactMap(\.value).filter(\.isSafe)
    }
}
