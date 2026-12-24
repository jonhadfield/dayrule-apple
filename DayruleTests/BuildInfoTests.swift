import Foundation
import Testing
@testable import Dayrule

struct BuildInfoTests {
    @Test("host Info.plist stamps the short git commit")
    func gitCommitIsStamped() {
        let commit = BuildInfo.gitCommit
        #expect(commit != "unknown")
        #expect(commit.range(of: "^[0-9a-f]{12}$", options: .regularExpression) != nil)
    }
}
