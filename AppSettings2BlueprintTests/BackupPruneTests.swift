import Foundation
import JTKit
import JTKitTestSupport
import Testing
@testable import AppSettings2Blueprint

private let blueprintID = "0a1b2c3d-4444-4444-8444-0123456789ab"
private let scopedGroup = "11111111-2222-4333-8444-555555555555"
private let token = MockResponse.json(200, #"{"access_token":"tok","expires_in":900}"#)

private var fixture: JamfPlatform.BlueprintDetail {
    try! JamfPlatform.BlueprintDetail(data: Data(appSettingsBlueprintJSON.utf8))
}

private func apiRequests(_ method: String) -> [RecordedRequest] {
    MockURLProtocol.requests.filter { $0.path != "/auth/token" && $0.method == method }
}

extension MockNetworkTests {
    @Suite("Backups are pruned only after a verified write")
    @MainActor
    struct PruneAfterWriteTests {
        /// A server holding the fixture renamed (so a fresh backup differs from
        /// the old one), and a 60-day-old backup of the fixture under a
        /// 30-day retention: the case where a prune removes the old backup.
        private func oldBackupSetup(patchStatus: Int) throws -> (AppModel, JamfPlatform.BlueprintDetail, BlueprintBackup) {
            let state = ServerState(appSettingsBlueprintJSON)
            state.change(.string("Renamed"), at: [.key("name")])
            MockURLProtocol.install { request in
                if request.path == "/auth/token" { return token }
                if request.method == "PATCH" {
                    guard patchStatus == 204 else { return .json(patchStatus, #"{"httpStatus":409,"errors":[{"code":"CONFLICT"}]}"#) }
                    state.applyPatch(request.body)
                    return MockResponse(status: 204, body: Data())
                }
                return .json(200, state.text)
            }
            let app = TestApp.model(connected: true)
            app.backupRetention = .thirtyDays
            let old = Date().addingTimeInterval(-60 * 86_400)
            let url = try BackupStore.write(fixture, date: old, root: app.backupRoot)
            try FileManager.default.setAttributes([.creationDate: old], ofItemAtPath: url.path(percentEncoded: false))
            let saved = try #require(BackupStore.backups(for: blueprintID, root: app.backupRoot).first)
            let loaded = try JamfPlatform.BlueprintDetail(data: Data(state.text.utf8))
            return (app, loaded, saved)
        }

        @Test("A failed restore keeps the old backup it was restoring, whatever the retention")
        func failedRestoreKeepsPickedBackup() async throws {
            let (app, loaded, saved) = try oldBackupSetup(patchStatus: 409)
            defer { try? FileManager.default.removeItem(at: app.backupRoot) }
            await #expect(throws: (any Error).self) { _ = try await app.makeWriter().restore(saved, loaded: loaded) }
            #expect(apiRequests("PATCH").count == 1)
            #expect(FileManager.default.fileExists(atPath: saved.url.path(percentEncoded: false)))
            #expect(BackupStore.backups(for: blueprintID, root: app.backupRoot).count == 2)
        }

        @Test("A restore that succeeds keeps the backup that was picked")
        func restoreKeepsPickedBackup() async throws {
            let (app, loaded, saved) = try oldBackupSetup(patchStatus: 204)
            defer { try? FileManager.default.removeItem(at: app.backupRoot) }
            let result = try await app.makeWriter().restore(saved, loaded: loaded)
            #expect(result.problems.isEmpty)
            #expect(FileManager.default.fileExists(atPath: saved.url.path(percentEncoded: false)))
        }

        @Test("Old backups are removed after a verified scope change, not after a refused one")
        func pruneAfterVerifiedWriteOnly() async throws {
            let (refusedApp, refusedLoaded, refusedSaved) = try oldBackupSetup(patchStatus: 409)
            await #expect(throws: (any Error).self) {
                _ = try await refusedApp.makeWriter().changeScope(loaded: refusedLoaded, deviceGroups: ["g-2"])
            }
            #expect(FileManager.default.fileExists(atPath: refusedSaved.url.path(percentEncoded: false)))
            try? FileManager.default.removeItem(at: refusedApp.backupRoot)

            let (app, loaded, saved) = try oldBackupSetup(patchStatus: 204)
            defer { try? FileManager.default.removeItem(at: app.backupRoot) }
            let result = try await app.makeWriter().changeScope(loaded: loaded, deviceGroups: ["g-2"])
            #expect(result.problems.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: saved.url.path(percentEncoded: false)))
            #expect(BackupStore.backups(for: blueprintID, root: app.backupRoot).count == 1)
        }
    }
}
