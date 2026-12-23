import Foundation
import JTKit
import JTKitTestSupport
import Testing
@testable import AppSettings2Blueprint

private let scopedGroup = "11111111-2222-4333-8444-555555555555"
private let token = MockResponse.json(200, #"{"access_token":"tok","expires_in":900}"#)

private var fixture: JamfPlatform.BlueprintDetail {
    try! JamfPlatform.BlueprintDetail(data: Data(appSettingsBlueprintJSON.utf8))
}

extension MockNetworkTests {
    @Suite("Edit Scope after a change in Jamf")
    @MainActor
    struct ScopeRebaseTests {
        @Test("After another admin changed the scope, Back keeps their groups and only this sheet's own changes, unacknowledged")
        func scopeChangedElsewhereIsRebased() async throws {
            func scope(_ groups: [String]) -> LosslessJSON {
                .object(LosslessJSON.Object(["deviceGroups": .array(groups.map(LosslessJSON.string))]))
            }
            // Opened with [A, B]; meanwhile a colleague adds C in Jamf.
            let opened = ServerState(appSettingsBlueprintJSON)
            opened.change(scope([scopedGroup, "group-b"]), at: [.key("scope")])
            let loaded = try JamfPlatform.BlueprintDetail(data: Data(opened.text.utf8))
            let state = ServerState(appSettingsBlueprintJSON)
            state.change(scope([scopedGroup, "group-b", "colleague-group"]), at: [.key("scope")])
            MockURLProtocol.install { request in
                request.path == "/auth/token" ? token : .json(200, state.text)
            }
            let app = TestApp.model(connected: true)
            app.storeDetail(loaded)
            let model = EditScopeModel(app: app, detail: loaded)
            model.selected = [scopedGroup]  // removes B
            model.acknowledgesRemoval = true
            await model.performSave()
            defer { try? FileManager.default.removeItem(at: app.backupRoot) }
            guard case .failed(let message) = model.phase else { Issue.record("Expected failed, got \(model.phase)"); return }
            #expect(message.contains("changed in Jamf"), "\(message)")
            #expect(model.currentGroups == [scopedGroup, "group-b", "colleague-group"])
            #expect(model.selected == [scopedGroup, "colleague-group"], "the colleague's group stays, my own removal stays")
            #expect(model.removedGroups == ["group-b"])
            #expect(model.newGroups == [scopedGroup, "colleague-group"])
            #expect(!model.acknowledgesRemoval, "the removal must be acknowledged again")
            #expect(!MockURLProtocol.requests.contains { $0.method == "PATCH" })
        }
    }
}
