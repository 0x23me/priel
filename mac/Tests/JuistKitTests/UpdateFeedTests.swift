import Foundation
import Testing
@testable import JuistKit

private let key = Data(repeating: 7, count: 32).base64EncodedString()

@Test func aReleaseHasAFeedAndADevelopmentBuildHasNone() {
    #expect(UpdateFeed(info: ["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": key])?.url == "https://example.com/appcast.xml")
    #expect(UpdateFeed(info: [:]) == nil)
}

@Test func aFeedNeedsHTTPSAndAKey() {
    #expect(UpdateFeed(info: ["SUFeedURL": "http://example.com/appcast.xml", "SUPublicEDKey": key]) == nil)
    #expect(UpdateFeed(info: ["SUFeedURL": "http://127.0.0.1:8000/appcast.xml", "SUPublicEDKey": key]) != nil)
    #expect(UpdateFeed(info: ["SUFeedURL": "https://example.com/appcast.xml"]) == nil)
    #expect(UpdateFeed(info: ["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "bm8="]) == nil)
}
