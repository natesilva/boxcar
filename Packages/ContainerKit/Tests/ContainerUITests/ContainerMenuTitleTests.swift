import AppKit
import Testing
@testable import ContainerUI

struct ContainerMenuTitleTests {
    @Test func uuidIsShortened() {
        #expect(containerMenuTitle("a1b2c3d4-e5f6-7890-abcd-ef1234567890") == "a1b2c3d4…")
    }

    @Test func plainNameIsUnchanged() {
        #expect(containerMenuTitle("my-app") == "my-app")
    }

    @Test func uppercaseUUIDIsShortened() {
        #expect(containerMenuTitle("A1B2C3D4-E5F6-7890-ABCD-EF1234567890") == "A1B2C3D4…")
    }
}

struct CopyContainerNameTests {
    @Test func writesNameToThePasteboard() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        copyContainerName("fervent_darwin", to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "fervent_darwin")
    }

    @Test func writesFullUUIDNotShortenedForm() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let uuid = "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
        copyContainerName(uuid, to: pasteboard)
        #expect(pasteboard.string(forType: .string) == uuid)
    }
}
