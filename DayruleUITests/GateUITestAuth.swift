import XCTest
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

/// Gate sign-in for UI tests. SecureField `typeText` drops characters, so
/// passwords (and emails) are pasted. See `SyncUITests.pasteSecure`.
enum GateUITestAuth {
    @MainActor
    static func signInIfNeeded(
        app: XCUIApplication,
        email: String,
        password: String,
        stayUnlocked: Bool = false
    ) {
        let emailField = app.descendants(matching: .any)["gate.email"]
        let passwordField = app.descendants(matching: .any)["gate.password"]
        let gateVisible = emailField.exists || passwordField.exists
        if isUnlocked(app) && !gateVisible { return }

        if emailField.waitForExistence(timeout: 25) {
            paste(email, into: emailField, in: app)
            XCTAssertEqual(
                emailField.value as? String,
                email,
                "Gate email did not match the credential file"
            )
            paste(password, into: passwordField, in: app)
            if stayUnlocked {
                enableStayUnlocked(app)
            }
            tapSignIn(app)
        } else if passwordField.waitForExistence(timeout: 8) {
            paste(password, into: passwordField, in: app)
            if app.buttons["gate.signIn"].exists {
                tapSignIn(app)
            } else if app.buttons["Unlock"].exists {
                app.buttons["Unlock"].tap()
            }
        } else {
            XCTFail("gate UI missing")
        }
    }

    @MainActor
    static func isUnlocked(_ app: XCUIApplication) -> Bool {
        app.buttons["sidebar.find"].exists
            || app.buttons["phone.tab.today"].exists
            || app.buttons["phone.tab.inbox"].exists
            || app.buttons["ToggleSidebar"].exists
            || app.buttons["list.addButton"].exists
            || app.cells["list.sidebar.inbox"].exists
            || app.otherElements["list.sidebar.inbox"].exists
            || app.buttons["list.sidebar.inbox"].exists
    }

    @MainActor
    static func paste(_ text: String, into field: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), "missing \(field.identifier)")
        setPasteboard(text)
        clear(field, in: app)
        for _ in 0..<3 {
            setPasteboard(text)
            field.tap()
            dismissStrongPasswordIfNeeded(in: app)
            allowPasteIfAsked(in: app)
            #if os(macOS)
            app.typeKey("a", modifierFlags: .command)
            app.typeKey("v", modifierFlags: .command)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            return
            #else
            field.press(forDuration: 1.2)
            let pasteItem = app.menuItems["Paste"]
            if pasteItem.waitForExistence(timeout: 2) {
                pasteItem.tap()
                allowPasteIfAsked(in: app)
                RunLoop.current.run(until: Date().addingTimeInterval(0.35))
                return
            }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
            #endif
        }
        XCTFail("could not paste into \(field.identifier)")
    }

    @MainActor
    private static func clear(_ field: XCUIElement, in app: XCUIApplication) {
        field.tap()
        #if os(macOS)
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        #else
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        if let current = field.value as? String,
           !current.isEmpty,
           current != field.placeholderValue,
           current != "Email",
           current != "Password"
        {
            let deletes = String(
                repeating: XCUIKeyboardKey.delete.rawValue,
                count: current.count + 8
            )
            field.typeText(deletes)
        } else {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 48))
        }
        #endif
    }

    @MainActor
    private static func tapSignIn(_ app: XCUIApplication) {
        let signIn = app.buttons["gate.signIn"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 5), "Sign in missing")
        let enabled = NSPredicate(format: "enabled == true")
        let ready = XCTNSPredicateExpectation(predicate: enabled, object: signIn)
        XCTAssertEqual(
            XCTWaiter.wait(for: [ready], timeout: 8),
            .completed,
            "Sign in stayed disabled after paste"
        )
        signIn.tap()
    }

    @MainActor
    private static func enableStayUnlocked(_ app: XCUIApplication) {
        let stay = app.switches["gate.stayUnlocked"]
        if stay.exists, stay.value as? String != "1" {
            stay.tap()
        }
    }

    private static func setPasteboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }

    @MainActor
    private static func dismissStrongPasswordIfNeeded(in app: XCUIApplication) {
        let chooseOwn = app.buttons["Choose My Own Password"]
        if chooseOwn.exists {
            chooseOwn.tap()
        }
    }

    @MainActor
    private static func allowPasteIfAsked(in app: XCUIApplication) {
        let allow = app.alerts.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 0.6) {
            allow.tap()
        }
    }
}
