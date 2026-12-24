import Foundation
import Testing

@testable import JuistKit

@Test func theLeaveOutListTakesBothKindsAndSkipsTheRest() {
    let list = LeaveOut.list("# always|inside PREFIX\ninside 10.23.0.0/16\n\nalways fd12::/32 extra\nsometimes 10.0.0.0/8\nbroken\n")
    #expect(list == [LeaveOut(prefix: "10.23.0.0/16", kind: .inside), LeaveOut(prefix: "fd12::/32", kind: .always)])
}

@Test func aPrefixIsCIDRAndMasked() {
    #expect(LeaveOut(prefix: "10.23.0.0/16", kind: .inside).normalized == LeaveOut(prefix: "10.23.0.0/16", kind: .inside))
    #expect(LeaveOut(prefix: "10.23.1.7/16", kind: .always).normalized?.prefix == "10.23.0.0/16")
    #expect(LeaveOut(prefix: "192.168.23.0/24", kind: .always).normalized?.prefix == "192.168.23.0/24")
    #expect(LeaveOut(prefix: "fd12:3456:789a::1/32", kind: .inside).normalized?.prefix == "fd12:3456::/32")
    #expect(LeaveOut(prefix: "0.0.0.0/0", kind: .always).valid)
    for bad in ["10.23.0.0", "10.23.0.0/33", "10.23.0.0/-1", "10.23.0.0/+8", "10.23/16", "fd12::/129", "10.23.0.0/16/1",
                "host/24", "", "/16", "10.23.0.0/16;rm", "10.23.0.0/١٦"] {
        #expect(!LeaveOut(prefix: bad, kind: .always).valid, "\(bad)")
    }
}

/// Updating from a Priel before the list keeps what its juistd did where it does anything: a
/// subnet it leaves out because the Mac is on a network inside it, once, and none it routes.
@Test func theFormerBehaviourIsOnlyWhatItLeavesOutNow() {
    var s = Status()
    let inside = "this device is on a network inside it"
    for (prefix, router, inUse, why) in [("10.23.0.0/19", "os-b", false, inside), ("10.23.32.0/19", "os-r", true, ""),
                                         ("192.168.23.0/24", "os-r", true, ""), ("10.23.0.0/19", "os-b2", false, inside),
                                         ("10.23.64.0/19", "os-x", false, "no router is reachable")] {
        s.subnets.append(route(prefix, router, inUse: inUse, why: why))
    }
    #expect(LeaveOut.former(s) == [LeaveOut(prefix: "10.23.0.0/19", kind: .inside)])
    #expect(LeaveOut.former(nil).isEmpty)
    #expect(LeaveOut.former(Status()).isEmpty)
}

private func route(_ prefix: String, _ router: String, inUse: Bool, why: String = "") -> SubnetRoute {
    var r = SubnetRoute()
    r.prefix = prefix
    r.routerName = router
    r.inUse = inUse
    r.why = why
    return r
}

/// At home on 10.23.1.0/24 with the seeded list: juistd leaves out os-b's /19 alone, and the
/// entries for os-r's subnets, while inside, leave nothing out, as the subnet rows say "in use".
@Test func anEntrySaysWhatJuistdLeavesOutByItNow() {
    var s = Status()
    s.subnets = [
        route("10.23.0.0/19", "os-b", inUse: false, why: "left out by 10.23.0.0/19, on 10.23.1.0/24"),
        route("10.23.32.0/19", "os-r", inUse: true),
        route("192.168.23.0/24", "os-r", inUse: true),
    ]
    let seeded = ["10.23.0.0/19", "10.23.32.0/19", "192.168.23.0/24"].map { LeaveOut(prefix: $0, kind: .inside) }
    #expect(seeded.map { $0.effect(in: s) } == ["now leaves out 10.23.0.0/19", "leaves nothing out now", "leaves nothing out now"])

    // With 10.23.0.0/16 while inside, both /19s, and 10.23.0.0/1 is no 10.23.0.0/16.
    let site = "left out by 10.23.0.0/16, on 10.23.1.0/24"
    s.subnets[0].why = site
    s.subnets[1] = route("10.23.32.0/19", "os-r", inUse: false, why: site)
    #expect(LeaveOut(prefix: "10.23.0.0/16", kind: .inside).effect(in: s) == "now leaves out 10.23.0.0/19, 10.23.32.0/19")
    #expect(LeaveOut(prefix: "10.23.0.0/1", kind: .inside).leaving(in: s).isEmpty)
    #expect(LeaveOut(prefix: "10.23.7.0/16", kind: .inside).leaving(in: s).count == 2)

    // Part of a wider subnet, always; and an entry no subnet reaches.
    s.subnets = [route("10.0.0.0/8", "os-b", inUse: true, why: "but for 10.23.0.0/16, left out by 10.23.0.0/16")]
    #expect(LeaveOut(prefix: "10.23.0.0/16", kind: .always).effect(in: s) == "now leaves out part of 10.0.0.0/8")
    #expect(LeaveOut(prefix: "172.16.0.0/12", kind: .always).effect(in: s) == "leaves out none of the network's subnets")
}
