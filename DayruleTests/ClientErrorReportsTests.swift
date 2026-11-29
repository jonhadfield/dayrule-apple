import Foundation
import Testing
@testable import Dayrule

struct ClientErrorReportsTests {
    @Test("payload posts message, stack and release")
    func postsFields() {
        let body = ClientErrorReports.payload(
            message: "boom",
            stack: "Error: boom\n    at main",
            release: "ios/0.1.5 (38)"
        )
        #expect(body == [
            "message": "boom",
            "stack": "Error: boom\n    at main",
            "release": "ios/0.1.5 (38)",
        ])
    }

    @Test("skips empty messages")
    func skipsEmpty() {
        #expect(ClientErrorReports.payload(message: "   ", stack: nil, release: "r") == nil)
    }

    @Test("clips oversized payloads")
    func clips() {
        let body = ClientErrorReports.payload(
            message: String(repeating: "z", count: 3000),
            stack: String(repeating: "s", count: 20_000),
            release: String(repeating: "r", count: 200)
        )
        #expect(body?["release"]?.count == ClientErrorReports.maxRelease)
        #expect(body?["message"]?.count == ClientErrorReports.maxMessage)
        #expect(body?["stack"]?.count == ClientErrorReports.maxStack)
    }
}
