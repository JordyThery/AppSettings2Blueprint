import Foundation
import JTKit
import JTKitTestSupport
import Testing
@testable import AppSettings2Blueprint

private let blueprintID = "0a1b2c3d-4444-4444-8444-0123456789ab"
private let listPath = "/blueprints/v1/blueprints"
private let token = MockResponse.json(200, #"{"access_token":"tok","expires_in":900}"#)
private let loadedUpdated = "2026-10-02T09:30:00.222222Z"

private var fixture: JamfPlatform.BlueprintDetail {
    try! JamfPlatform.BlueprintDetail(data: Data(appSettingsBlueprintJSON.utf8))
}

@MainActor
private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

extension MockNetworkTests {
    @Suite("Refresh Blueprints and cached details")
    @MainActor
    struct RefreshDetailsTests {
        /// A server whose list reports `updated` for the fixture Blueprint,
        /// with the detail changed accordingly.
        private func install(updated: String) -> ServerState {
            let state = ServerState(appSettingsBlueprintJSON)
            if updated != loadedUpdated { state.change(.string("Renamed"), at: [.key("name")]) }
            state.change(.string(updated), at: [.key("updated")])
            MockURLProtocol.install { request in
                if request.path == "/auth/token" { return token }
                if request.path == listPath {
                    return .json(200, #"{"totalCount":1,"results":[{"id":"\#(blueprintID)","name":"Sample","updated":"\#(updated)"}]}"#)
                }
                return .json(200, state.text)
            }
            return state
        }

        @Test("A cached detail the refreshed list shows as changed is dropped; an unchanged one is kept")
        func staleDetailIsDropped() async throws {
            _ = install(updated: "2026-12-01T08:00:00Z")
            let app = TestApp.model(connected: true)
            app.storeDetail(fixture)
            app.refresh()
            await waitUntil { if case .finished = app.listState { true } else { false } }
            #expect(app.details[blueprintID] == nil)

            _ = install(updated: loadedUpdated)
            let same = TestApp.model(connected: true)
            same.storeDetail(fixture)
            same.refresh()
            await waitUntil { if case .finished = same.listState { true } else { false } }
            #expect(same.details[blueprintID] != nil)
        }

        @Test("The selected Blueprint's changed detail is fetched again")
        func selectedDetailIsReloaded() async throws {
            _ = install(updated: "2026-12-01T08:00:00Z")
            let app = TestApp.model(connected: true)
            app.storeDetail(fixture)
            app.selectedBlueprintID = blueprintID
            app.refresh()
            await waitUntil { app.details[blueprintID]?.overview.updated == "2026-12-01T08:00:00Z" }
            #expect(app.details[blueprintID]?.overview.name == "Renamed")
        }
    }
}
