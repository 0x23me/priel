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

/// Updating from a Priel before the list keeps what its juistd did: each routed subnet left out
/// while the Mac is on a network inside it, and nothing wider.
@Test func theFormerBehaviourIsOneEntryPerSubnet() {
    var s = Status()
    for (prefix, router) in [("10.23.0.0/19", "os-b"), ("10.23.32.0/19", "os-r"), ("10.23.0.0/19", "os-b2")] {
        var r = SubnetRoute()
        r.prefix = prefix
        r.routerName = router
        s.subnets.append(r)
    }
    #expect(LeaveOut.former(s) == [LeaveOut(prefix: "10.23.0.0/19", kind: .inside), LeaveOut(prefix: "10.23.32.0/19", kind: .inside)])
    #expect(LeaveOut.former(nil).isEmpty)
    #expect(LeaveOut.former(Status()).isEmpty)
}
