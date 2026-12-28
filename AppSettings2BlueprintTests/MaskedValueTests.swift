import Foundation
import JTKit
import JTKitTestSupport
import Testing
@testable import AppSettings2Blueprint

// A Wi-Fi password Jamf returns masked (ten asterisks) in another component:
// the review says Jamf keeps the stored one, and a restore stops when the
// backup's masked payload is no longer in the Blueprint with the same
// identifier. Made-up data; no network.

private let blueprintID = "0a1b2c3d-4444-4444-8444-0123456789ab"
private let token = MockResponse.json(200, #"{"access_token":"tok","expires_in":900}"#)

/// The fixture with its Wi-Fi payload given an identifier and, optionally, a masked value at `key`.
private func json(identifier: String = "com.example.zz.wifi", masked: Bool = true, key: String = "Password") -> String {
    let password = masked ? #","\#(key)":"**********""# : ""
    return appSettingsBlueprintJSON.replacingOccurrences(
        of: #""AutoJoin":true}"#, with: #""AutoJoin":true,"payloadIdentifier":"\#(identifier)","payloadDisplayName":"ZZ Office Wi-Fi"\#(password)}"#)
}

private func detail(_ text: String) throws -> JamfPlatform.BlueprintDetail {
    try JamfPlatform.BlueprintDetail(data: Data(text.utf8))
}

private func apiRequests(_ method: String) -> [RecordedRequest] {
    MockURLProtocol.requests.filter { $0.path != "/auth/token" && $0.method == method }
}

@Suite("Masked passwords in other components")
struct MaskedValueTests {
    @Test("The backup's masked payloads the Blueprint no longer holds: gone, or without a masked value at the same key")
    func missingPayloads() throws {
        let backup = try detail(json())
        #expect(BlueprintWriter.maskedPayloadsMissing(backup: backup, latest: backup).isEmpty, "still there, with the mask")
        #expect(BlueprintWriter.maskedPayloadsMissing(backup: backup, latest: try detail(json(masked: false))) == ["ZZ Office Wi-Fi"],
                "the same identifier, but the password was removed")
        #expect(BlueprintWriter.maskedPayloadsMissing(backup: backup, latest: try detail(json(key: "Passphrase"))) == ["ZZ Office Wi-Fi"],
                "a masked value at another key only")
        #expect(BlueprintWriter.maskedPayloadsMissing(backup: backup, latest: try detail(json(identifier: "com.example.zz.new"))) == ["ZZ Office Wi-Fi"])
        let removed = appSettingsBlueprintJSON.replacingOccurrences(of: #""SSID_STR":"Example – Guest","AutoJoin":true"#, with: #""SSID_STR":"Example – Guest""#)
        #expect(BlueprintWriter.maskedPayloadsMissing(backup: backup, latest: try detail(removed)) == ["ZZ Office Wi-Fi"])
        #expect(BlueprintWriter.maskedPayloadsMissing(backup: try detail(json(masked: false)),
                                                      latest: try detail(json(identifier: "com.example.zz.new"))).isEmpty,
                "a backup without a mask restores as before")
    }

    @Test("The message names the payload and says nothing was sent")
    func message() {
        let text = BlueprintWriter.WriteError.maskedNotInBlueprint(name: "ZZ Lab", payloads: ["ZZ Office Wi-Fi"]).errorDescription ?? ""
        #expect(text.contains("“ZZ Office Wi-Fi”") && text.contains("“ZZ Lab”") && text.contains("Nothing was sent"), "\(text)")
        #expect(!BlueprintWriter.WriteError.maskedNotInBlueprint(name: "ZZ Lab", payloads: ["A"]).mayHaveWritten)
    }
}

@Suite("A restore that would remove a hidden password")
struct MaskedRemovalTests {
    @Test("The Blueprint's masked payloads the backup doesn't have: not in the backup, or without the password there")
    func removedPayloads() throws {
        let now = try detail(json())
        #expect(BlueprintWriter.maskedPayloadsRemoved(backup: now, latest: now).isEmpty, "the backup has it too")
        #expect(BlueprintWriter.maskedPayloadsRemoved(backup: try detail(json(masked: false)), latest: now) == ["ZZ Office Wi-Fi"],
                "the same payload, without a password in the backup")
        #expect(BlueprintWriter.maskedPayloadsRemoved(backup: try detail(json(key: "Passphrase")), latest: now) == ["ZZ Office Wi-Fi"],
                "a masked value at another key only")
        #expect(BlueprintWriter.maskedPayloadsRemoved(backup: try detail(json(identifier: "com.example.zz.old")), latest: now) == ["ZZ Office Wi-Fi"],
                "the backup's payload has another identifier")
        #expect(BlueprintWriter.maskedPayloadsRemoved(backup: try detail(appSettingsBlueprintJSON), latest: now) == ["ZZ Office Wi-Fi"])
        #expect(BlueprintWriter.maskedPayloadsRemoved(backup: now, latest: try detail(json(masked: false))).isEmpty,
                "a Blueprint without a hidden password loses none")
    }

    @Test("The confirmation names the payload and says the password is removed and can't be brought back")
    func confirmation() {
        let plain = BlueprintWriter.restoreMessage(backupDate: "1 Dec 2026 at 10:00:00", removing: [])
        #expect(plain == "The Blueprint’s steps are replaced with those from 1 Dec 2026 at 10:00:00. Deploy afterwards to apply them to devices.")
        let one = BlueprintWriter.restoreMessage(backupDate: "1 Dec 2026 at 10:00:00", removing: ["ZZ Office Wi-Fi"])
        #expect(one.hasPrefix(plain))
        #expect(one.contains("The Blueprint now holds a password in payload “ZZ Office Wi-Fi” that this backup doesn’t have."))
        #expect(one.contains("Restoring removes that password, and the app can’t bring it back"))
        let two = BlueprintWriter.restoreMessage(backupDate: nil, removing: ["A", "B"])
        #expect(two.contains("passwords in payloads “A”, “B”") && two.contains("can’t bring them back"))
    }

    @Test("The refusal names the payload and says nothing was sent")
    func message() {
        let error = BlueprintWriter.WriteError.maskedWouldBeRemoved(name: "ZZ Lab", payloads: ["ZZ Office Wi-Fi"])
        let text = error.errorDescription ?? ""
        #expect(text.contains("“ZZ Office Wi-Fi”") && text.contains("“ZZ Lab”") && text.contains("Nothing was sent"), "\(text)")
        #expect(!error.mayHaveWritten)
    }
}

extension MockNetworkTests {
    @Suite("Masked passwords: review and restore")
    @MainActor
    struct MaskedWriteTests {
        @Test("The review says Jamf hides the password and keeps the stored one; the write sends the rest unchanged")
        func reviewNote() async throws {
            let masked = json()
            MockURLProtocol.install { $0.path == "/auth/token" ? token : .json(200, masked) }
            let app = TestApp.model(connected: true)
            let loaded = try detail(masked)
            app.storeDetail(loaded)
            app.ruleSet.load(from: loaded, location: loaded.appSettingsLocations.first { $0.isStrictComponent }!)
            app.ruleSet.update("Add") { $0.deniedApps.append(AppRule(bundleID: "com.apple.tips")) }
            let prepared = try await app.makeWriter().prepare(
                loaded: loaded, declarations: DeclarationEncoder.declarations(for: app.ruleSet.ruleSet),
                target: .existingComponent(stepIndex: 0, componentIndex: 3))
            #expect(prepared.maskedNote == "Jamf hides the password in payload “ZZ Office Wi-Fi” and keeps the stored one.")
            let body = String(decoding: prepared.patchBody, as: UTF8.self)
            #expect(body.contains(#""payloadIdentifier":"com.example.zz.wifi","payloadDisplayName":"ZZ Office Wi-Fi","Password":"**********""#), "sent back as received")
            try? FileManager.default.removeItem(at: app.backupRoot)
        }

        @Test("A restore stops before the backup and the PATCH when the masked payload is gone or no longer holds the password, and runs when it does")
        func restore() async throws {
            for (current, writes) in [(json(identifier: "com.example.zz.new"), false), (json(masked: false), false), (json(), true)] {
                MockURLProtocol.install { request in
                    if request.path == "/auth/token" { return token }
                    if request.method == "PATCH" { return MockResponse(status: 204, body: Data()) }
                    return .json(200, writes ? json() : current)
                }
                let app = TestApp.model(connected: true)
                let url = try BackupStore.write(try detail(json()), root: app.backupRoot)
                let saved = try #require(BackupStore.backups(for: blueprintID, root: app.backupRoot).first { $0.url.lastPathComponent == url.lastPathComponent })
                if writes {
                    _ = try await app.makeWriter().restore(saved, loaded: try detail(current))
                    #expect(apiRequests("PATCH").count == 1)
                } else {
                    await #expect {
                        _ = try await app.makeWriter().restore(saved, loaded: try detail(current))
                    } throws: { error in
                        if case .maskedNotInBlueprint(_, let payloads)? = error as? BlueprintWriter.WriteError { return payloads == ["ZZ Office Wi-Fi"] }
                        return false
                    }
                    #expect(apiRequests("PATCH").isEmpty, "nothing sent")
                    #expect(BackupStore.backups(for: blueprintID, root: app.backupRoot).count == 1, "no new backup")
                }
                try? FileManager.default.removeItem(at: app.backupRoot)
            }
        }

        @Test("A restore that would remove a hidden password stops before the backup and the PATCH unless it was confirmed for that payload")
        func restoreRemovingPassword() async throws {
            // The Blueprint holds the password now; the backup is from before it was set.
            MockURLProtocol.install { request in
                if request.path == "/auth/token" { return token }
                if request.method == "PATCH" { return MockResponse(status: 204, body: Data()) }
                return .json(200, apiRequests("PATCH").isEmpty ? json() : json(masked: false))
            }
            let app = TestApp.model(connected: true)
            defer { try? FileManager.default.removeItem(at: app.backupRoot) }
            let url = try BackupStore.write(try detail(json(masked: false)), root: app.backupRoot)
            let saved = try #require(BackupStore.backups(for: blueprintID, root: app.backupRoot).first { $0.url.lastPathComponent == url.lastPathComponent })
            for confirmed in [[], ["Another Payload"]] {
                await #expect {
                    _ = try await app.makeWriter().restore(saved, loaded: try detail(json()), confirmedRemoving: confirmed)
                } throws: { error in
                    if case .maskedWouldBeRemoved(_, let payloads)? = error as? BlueprintWriter.WriteError { return payloads == ["ZZ Office Wi-Fi"] }
                    return false
                }
            }
            #expect(apiRequests("PATCH").isEmpty, "nothing sent")
            #expect(BackupStore.backups(for: blueprintID, root: app.backupRoot).count == 1, "no new backup")

            // Confirmed for exactly that payload: the restore runs.
            let result = try await app.makeWriter().restore(saved, loaded: try detail(json()), confirmedRemoving: ["ZZ Office Wi-Fi"])
            #expect(apiRequests("PATCH").count == 1)
            #expect(result.isVerified)
        }
    }
}
