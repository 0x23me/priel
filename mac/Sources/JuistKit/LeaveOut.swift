import Foundation

/// A prefix whose subnets juistd keeps out of the tunnel, to the Mac's own routes: always, or
/// while the Mac is on a network inside the prefix, as at the site whose networks those are. A
/// line of Priel's list, and juistd's `--leave-out`.
public struct LeaveOut: Equatable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case always, inside

        public var label: String {
            switch self {
            case .always: "always"
            case .inside: "while inside"
            }
        }
    }

    public var prefix: String
    public var kind: Kind

    public init(prefix: String, kind: Kind) {
        self.prefix = prefix
        self.kind = kind
    }

    /// The list juistd-launch turns into juistd's --leave-out options.
    public static let listPath = "/etc/priel/subnets"

    /// Priel's list: "always PREFIX" and "inside PREFIX" lines, # for comments.
    public static func list(_ text: String) -> [LeaveOut] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.count >= 2, let kind = Kind(rawValue: String(words[0])) else { return nil }
            return LeaveOut(prefix: String(words[1]), kind: kind)
        }
    }

    /// What an update from a Priel before the list starts it with: the subnets that Priel's
    /// juistd leaves out at that moment, the Mac being on a network inside them. A subnet it
    /// routes is no entry, since one for a network the Mac is not on would leave nothing out.
    public static let formerWhy = "on a network inside it"

    public static func former(_ status: Status?) -> [LeaveOut] {
        var out: [LeaveOut] = []
        for r in status?.subnets ?? [] where !r.inUse && r.why.contains(formerWhy) {
            if let e = LeaveOut(prefix: r.prefix, kind: .inside).normalized, !out.contains(e) { out.append(e) }
        }
        return out
    }

    /// The entry with its prefix as juistd takes it, "10.23.1.0/16" as "10.23.0.0/16"; nil
    /// when the prefix is no IPv4 or IPv6 CIDR prefix.
    public var normalized: LeaveOut? {
        LeaveOut.canonical(prefix).map { LeaveOut(prefix: $0, kind: kind) }
    }

    public var valid: Bool { normalized != nil }

    /// What the entry leaves out, as the window says it.
    public var label: String { "\(prefix), \(kind.label)" }

    /// The routes juistd's status says this entry leaves out now, whole or in part: those whose
    /// why names it. juistd alone knows whether a "while inside" entry is in force, so the window
    /// takes it from there rather than working it out again.
    public func leaving(in status: Status) -> [SubnetRoute] {
        let p = normalized?.prefix ?? prefix
        // "left out by P", then ", on N" for a while-inside entry, or the end, or "; " and the next
        return status.subnets.filter { ($0.why + ";").contains("left out by \(p),") || ($0.why + ";").contains("left out by \(p);") }
    }

    /// What the entry does now, as the window says it under the entry.
    public func effect(in status: Status) -> String {
        let routes = leaving(in: status)
        if routes.isEmpty { return kind == .inside ? "leaves nothing out now" : "leaves out none of the network's subnets" }
        return "now leaves out " + routes.map { $0.inUse ? "part of \($0.prefix)" : $0.prefix }.joined(separator: ", ")
    }

    /// A prefix in CIDR form with the bits past its length cleared, nil for anything else.
    static func canonical(_ text: String) -> String? {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let ip = IPAddress(String(parts[0])), let bits = Int(parts[1]),
              parts[1].allSatisfy(\.isASCII), parts[1].allSatisfy(\.isNumber),
              bits >= 0, bits <= ip.bytes.count * 8
        else { return nil }
        var bytes = ip.bytes
        for i in bytes.indices {
            let take = min(max(bits - i * 8, 0), 8)
            bytes[i] &= UInt8(truncatingIfNeeded: 0xFF << (8 - take))
        }
        var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let family = bytes.count == 4 ? AF_INET : AF_INET6
        guard bytes.withUnsafeBytes({ inet_ntop(family, $0.baseAddress, &buf, socklen_t(buf.count)) }) != nil else { return nil }
        return String(cString: buf) + "/\(bits)"
    }
}
