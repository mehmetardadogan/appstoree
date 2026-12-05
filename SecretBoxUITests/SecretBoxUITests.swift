import XCTest

final class SecretBoxUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingVaultCreationLockAndDashboardFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting-reset"]
        app.launch()

        // Wait for cinematic launch animation (~1.6s) to transition to Onboarding
        let nextButton = app.buttons["onboarding_next_button"]
        XCTAssertTrue(nextButton.waitForExistence(timeout: 6.0))

        // Advance through slides 1 -> 5
        for _ in 0..<4 {
            nextButton.tap()
        }

        let pinField = app.secureTextFields["onboarding_pin_field"]
        XCTAssertTrue(pinField.waitForExistence(timeout: 3.0))
        pinField.tap()
        pinField.typeText("135790")

        let confirmField = app.secureTextFields["onboarding_confirm_pin_field"]
        confirmField.tap()
        confirmField.typeText("135790")

        let ackToggle = app.switches["onboarding_ack_toggle"]
        if ackToggle.exists {
            ackToggle.tap()
        }

        let createButton = app.buttons["onboarding_create_vault_cta"]
        XCTAssertTrue(createButton.isEnabled)
        createButton.tap()

        // Verify arrival on Security Control Center (Dashboard) and test manual lock + PIN unlock
        let lockButton = app.buttons["dashboard_lock_button"]
        XCTAssertTrue(lockButton.waitForExistence(timeout: 4.0))
        lockButton.tap()

        // Enter PIN 1-3-5-7-9-0 on tactile keypad
        for digit in ["1", "3", "5", "7", "9", "0"] {
            let key = app.buttons["keypad_digit_\(digit)"]
            XCTAssertTrue(key.waitForExistence(timeout: 2.0))
            key.tap()
        }
        app.buttons["lock_submit_or_backspace"].tap()

        XCTAssertTrue(lockButton.waitForExistence(timeout: 4.0))
    }
}
