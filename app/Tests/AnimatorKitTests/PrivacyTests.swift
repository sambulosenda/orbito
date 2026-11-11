import AnimatorKit
import XCTest

/// What the privacy scan takes for private text, one line at a time. The trap these guard: a
/// 16-digit card number was too long to be a phone number and had no letters to be a key, so it
/// was never blurred.
final class PrivacyTests: XCTestCase {
    private func found(_ text: String) -> [String] {
        PrivacyScan.privateText(in: text).map { "\($0.label): \(text[$0.range])" }
    }

    func testCardNumbersAreFoundInGroupsAndInOneRun() {
        XCTAssertEqual(found("Card 4242 4242 4242 4242 exp 12/29"), ["Card: 4242 4242 4242 4242"])
        XCTAssertEqual(found("4242424242424242"), ["Card: 4242424242424242"])
        XCTAssertEqual(found("Amex 3782 822463 10005"), ["Card: 3782 822463 10005"])
        XCTAssertEqual(found("5555-5555-5555-4444"), ["Card: 5555-5555-5555-4444"])
    }

    func testALongNumberThatIsNotACardIsLeftAlone() {
        // Sixteen digits, but the check digit is wrong: an order number, not a card.
        XCTAssertEqual(found("Order 1234 5678 9012 3456"), [])
    }

    func testBankAccountNumbersAreFound() {
        XCTAssertEqual(found("IBAN GB82 WEST 1234 5698 7654 32"), ["IBAN: GB82 WEST 1234 5698 7654 32"])
        XCTAssertEqual(found("DE89370400440532013000"), ["IBAN: DE89370400440532013000"])
        // The same shape with a wrong check isn't called an account number. (Its digits are still
        // blurred, as any run of 8 to 15 is: they could be a phone number.)
        XCTAssertFalse(found("GB00 WEST 1234 5698 7654 32").contains { $0.hasPrefix("IBAN") })
    }

    func testWhatStandsBesideANumberDoesNotHideIt() {
        // The match takes in what looks like one more group: a currency, a security code, a
        // reference before it. The number is still found, and only the number.
        XCTAssertEqual(found("ES9121000418450200051332 EUR"), ["IBAN: ES9121000418450200051332"])
        XCTAssertEqual(found("BE68 5390 0754 7034 BANK"), ["IBAN: BE68 5390 0754 7034"])
        XCTAssertEqual(found("4242 4242 4242 4242 123"), ["Card: 4242 4242 4242 4242"])
        XCTAssertEqual(found("Ref 77 4242 4242 4242 4242"), ["Card: 4242 4242 4242 4242"])
    }

    func testEmailsPhonesAndKeysAreStillFound() {
        XCTAssertEqual(found("Signed in as jo.bloggs@example.co.uk"), ["Email: jo.bloggs@example.co.uk"])
        XCTAssertEqual(found("Call +44 20 7946 0958"), ["Phone: +44 20 7946 0958"])
        // A key as text recognition tends to read it, the underscores as spaces. (Nothing here is
        // written in a real key's exact form: scanners that guard a repository stop those.)
        XCTAssertEqual(found("sk live EXAMPLEexample0000KEY"), ["Key: sk live EXAMPLEexample0000KEY"])
        // And a made-up token: long, with capitals, small letters and digits.
        XCTAssertEqual(found("Token aB3dE5gH7jK9mN1pQ2rS"), ["Key: aB3dE5gH7jK9mN1pQ2rS"])
    }

    func testOrdinaryTextIsLeftAlone() {
        XCTAssertEqual(found("Settings"), [])
        XCTAssertEqual(found("Home Screen & App Library"), [])
        XCTAssertEqual(found("3 items · £24.99"), [])
    }
}
