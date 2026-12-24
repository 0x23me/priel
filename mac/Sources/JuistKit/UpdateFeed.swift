import Foundation

/// Where this build gets updates from, as bundle.sh wrote it into Info.plist. Only a release has
/// it; without it the app starts no updater and contacts nobody.
public struct UpdateFeed: Equatable, Sendable {
    public let url: String

    /// Nil for a build without a feed, and for one Sparkle should not be started with: a feed that
    /// is not HTTPS, or no key to check updates with.
    public init?(info: [String: Any]) {
        // Plain HTTP only from this Mac itself, for trying an update between two builds.
        guard let text = info["SUFeedURL"] as? String, let url = URL(string: text), let host = url.host, !host.isEmpty,
              url.scheme == "https" || url.scheme == "http" && ["127.0.0.1", "localhost"].contains(host),
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32
        else { return nil }
        self.url = text
    }
}
