import Foundation
import FreefallCore
import Testing
@testable import FreefallApp

@MainActor
@Suite(.serialized) struct PermissionRepairTests {
    @Test func resetTouchesOnlyFreefallAndReportsFailures() {
        var called: [String] = []
        let failed = PermissionRepair.reset { service in
            called.append(service)
            return service == "Accessibility" ? (1, "synthetic failure") : (0, "ok")
        }
        #expect(called == ["ScreenCapture", "Accessibility", "Microphone"])
        #expect(failed.count == 1 && failed[0].contains("Accessibility"))
        #expect(PermissionRepair.bundleID == "ai.freefall.app")
    }

    @Test func repairTellsTheUserToReopenWithoutQuittingAutomatically() async {
        let state = onboardingState()
        state.repairPermissions { _ in (0, "ok") }
        #expect(state.permissionRepairRunning)
        let deadline = Date().addingTimeInterval(2)
        while state.permissionRepairRunning && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(!state.permissionRepairRunning)
        #expect(state.permissionRepairNote?.contains("Quit and reopen") == true)
    }

    @Test func restartBrainReconnectsWithoutStartingAnExternalProcess() async {
        let state = onboardingState()
        var starts = 0
        state.ensureBrain = { _, done in
            starts += 1
            done(.failed("synthetic stop"))
        }
        state.restartBrain()
        let deadline = Date().addingTimeInterval(2)
        while starts == 0 && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(starts == 1)
        #expect(state.status == .unreachable("synthetic stop"))
    }
}
