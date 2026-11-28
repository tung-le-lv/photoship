import Testing
@testable import PhotoshipCore

@Test func bundleIdentifierIsStable() {
    #expect(Photoship.bundleIdentifier == "app.photoship.Photoship")
}
