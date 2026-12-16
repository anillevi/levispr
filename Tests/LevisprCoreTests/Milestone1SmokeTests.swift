import Testing
@testable import LevisprCore

@Suite("Milestone 1 Smoke Tests")
struct Milestone1SmokeTests {
    @Test("Permissions snapshot requires both mic and accessibility")
    func permissionsSnapshotAllGranted() {
        #expect(PermissionsSnapshot(microphone: .granted, accessibility: true).allGranted)
        #expect(!PermissionsSnapshot(microphone: .denied, accessibility: true).allGranted)
        #expect(!PermissionsSnapshot(microphone: .granted, accessibility: false).allGranted)
    }
}
