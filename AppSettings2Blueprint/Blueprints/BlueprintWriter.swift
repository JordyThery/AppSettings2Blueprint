import Foundation
import JTKit

/// A write that has been checked and backed up, waiting for review.
nonisolated struct PreparedWrite: Sendable {
    /// The Blueprint as fetched right before the backup.
    let latest: JamfPlatform.BlueprintDetail
    let edit: AppSettingsEdit
    let backupURL: URL
    /// The exact PATCH body: `{"steps": [...]}`.
    let patchBody: Data
    /// The component before and after, as a line diff of pretty-printed JSON.
    let diff: [DiffLine]

    var blueprintID: String { latest.id }
    var name: String { latest.overview.name }
    var changedLineCount: Int { diff.count { $0.kind != .unchanged } }

    /// For the review, when another component holds a password Jamf returns
    /// masked: the write sends it back unchanged, and Jamf keeps the stored one.
    var maskedNote: String? {
        let names = BlueprintWriter.payloadNames(latest.maskedValues)
        guard !names.isEmpty else { return nil }
        return "Jamf hides the password in \(names.count == 1 ? "payload" : "payloads") \(BlueprintWriter.quoted(names)) and keeps the stored one."
    }
}

/// What the read-back after a write showed.
nonisolated struct WriteResult: Sendable {
    let detail: JamfPlatform.BlueprintDetail
    /// The written component, as the server returned it.
    let readBackComponent: LosslessJSON?
    /// Empty when the server returned exactly what was sent (allowing for key
    /// order and number formatting).
    let problems: [String]
    let created: Bool

    var isVerified: Bool { problems.isEmpty }
}

/// What the read-back after a scope change showed.
nonisolated struct ScopeChangeResult: Sendable {
    let detail: JamfPlatform.BlueprintDetail
    let previousGroups: [String]
    let backupURL: URL
    /// Empty when the scope came back as sent and the steps are unchanged.
    let problems: [String]

    var isVerified: Bool { problems.isEmpty }
}

/// Writes a rule set into a Blueprint: re-GET and compare, back up, build the new
/// steps, review, PATCH `{"steps": [...]}` only, GET again and verify. Or creates
/// a new Blueprint with POST. Never sends divisionId; never deletes or undeploys.
nonisolated struct BlueprintWriter: Sendable {
    /// What a write request does, for the messages after it was sent.
    enum Action: Sendable {
        case steps, create, scope, restore
    }

    enum WriteError: Error, LocalizedError {
        /// `latest` is the Blueprint as it is now, so the next try starts from it.
        case changedOnServer(name: String, loaded: String?, now: String?, latest: JamfPlatform.BlueprintDetail)
        case readOnly(name: String)
        case noScope(name: String)
        case emptyScope
        case notAnArray
        /// The backup holds payloads with a password Jamf returns masked that
        /// the Blueprint no longer holds there: the payload is gone (no
        /// longer with the same identifier), or it no longer has a masked
        /// value at the same key.
        case maskedNotInBlueprint(name: String, payloads: [String])
        /// The Blueprint holds a password Jamf returns masked that the backup
        /// doesn't have, and the restore wasn't confirmed for exactly those
        /// payloads: restoring would remove the password for good.
        case maskedWouldBeRemoved(name: String, payloads: [String])
        /// The write request succeeded, but reading the Blueprint back failed.
        case notVerified(name: String, id: String, action: Action, reason: String)
        /// The write request was sent but got no clear answer: Jamf may or may
        /// not have applied it.
        case outcomeUnknown(name: String, action: Action, reason: String)
        /// Stop was clicked while the app waited to send the write request
        /// again: an earlier attempt may have reached Jamf.
        case stopped(name: String, action: Action)

        /// True when the write may have reached Jamf: the sheet must never offer
        /// to send it again as if nothing happened.
        var mayHaveWritten: Bool {
            switch self {
            case .notVerified, .outcomeUnknown, .stopped: true
            default: false
            }
        }

        var errorDescription: String? {
            switch self {
            case let .changedOnServer(name, loaded, now, _):
                "“\(name)” was changed in Jamf after it was loaded (loaded: \(loaded ?? "unknown"), now: \(now ?? "unknown")). Reload the Blueprint and try again."
            case let .noScope(name):
                "“\(name)” has no device groups in scope. The Platform API rejects changes until it has one; set the scope with Edit Scope… first (for Jamf School, in Jamf School)."
            case let .readOnly(name):
                "“\(name)” is assigned to a division and can’t be changed through the API."
            case .emptyScope:
                "A Blueprint’s scope needs at least one device group."
            case .notAnArray:
                "The new steps aren’t an array, so nothing was sent: a partial PATCH would replace the Blueprint’s steps."
            case let .maskedNotInBlueprint(name, payloads):
                "The backup doesn’t hold the password in \(payloads.count == 1 ? "payload" : "payloads") \(BlueprintWriter.quoted(payloads)): Jamf hides it, and “\(name)” no longer holds it there, so Jamf would refuse the restore. Nothing was sent. Set up the password in Jamf instead."
            case let .maskedWouldBeRemoved(name, payloads):
                "“\(name)” now holds a password in \(payloads.count == 1 ? "payload" : "payloads") \(BlueprintWriter.quoted(payloads)) that the backup doesn’t have. Restoring would remove it, and the app can’t bring it back. Nothing was sent. Choose Restore again to confirm."
            case let .notVerified(name, id, action, reason):
                switch action {
                case .create:
                    "“\(name)” was created (ID \(id)), but reading it back failed: \(reason)\n\nDon’t create it again. Reload the Blueprints to check what Jamf holds."
                case .scope:
                    "The scope of “\(name)” was changed, but reading it back failed: \(reason)\n\nReload the Blueprint to check what Jamf holds."
                case .steps, .restore:
                    "“\(name)” was written, but reading it back failed: \(reason)\n\nReload the Blueprint to check what Jamf holds before writing again."
                }
            case let .stopped(name, action):
                switch action {
                case .create:
                    "You stopped waiting for Jamf while “\(name)” was being created. An earlier attempt may have reached Jamf.\n\nReload the Blueprints and look for it before creating it again."
                case .scope:
                    "You stopped waiting for Jamf while the scope of “\(name)” was being changed. An earlier attempt may have reached Jamf.\n\nReload the Blueprint to check what Jamf holds."
                case .steps, .restore:
                    "You stopped waiting for Jamf while “\(name)” was being written. An earlier attempt may have reached Jamf.\n\nReload the Blueprint to check what Jamf holds before writing again."
                }
            case let .outcomeUnknown(name, action, reason):
                switch action {
                case .create:
                    "Jamf didn’t answer clearly, so “\(name)” may or may not have been created: \(reason)\n\nReload the Blueprints and look for it before creating it again."
                case .scope:
                    "Jamf didn’t answer clearly, so the scope of “\(name)” may or may not have changed: \(reason)\n\nReload the Blueprint to check what Jamf holds."
                case .steps, .restore:
                    "Jamf didn’t answer clearly, so “\(name)” may or may not have been written: \(reason)\n\nReload the Blueprint to check what Jamf holds before writing again."
                }
            }
        }
    }

    let service: JamfPlatform.Blueprints
    /// Writes the full blueprint JSON before a PATCH; injectable for tests.
    var backup: @Sendable (JamfPlatform.BlueprintDetail) throws -> URL = { try BackupStore.write($0) }
    /// Removes backups the retention no longer keeps. Runs only after a write
    /// or scope change was verified, never in the backup step itself: a prune
    /// there would remove the very backup a restore is about to send (it is no
    /// longer the newest once the fresh backup is written), before the PATCH
    /// that may still fail. A restore doesn't prune at all, so the backup the
    /// admin picked stays listed; the next write prunes.
    var pruneBackups: @Sendable () -> Void = {}

    // MARK: Existing blueprint

    /// Before the review: concurrency check, backup, the new steps and their diff.
    func prepare(loaded: JamfPlatform.BlueprintDetail, declarations: [LosslessJSON], target: AppSettingsTarget) async throws -> PreparedWrite {
        let latest = try await service.detail(id: loaded.id)
        try checkUnchanged(loaded: loaded, latest: latest)
        if latest.isDivisionLocked { throw WriteError.readOnly(name: latest.overview.name) }
        if latest.scopeDeviceGroups.isEmpty { throw WriteError.noScope(name: latest.overview.name) }
        let backupURL = try backup(latest)
        let edit = try AppSettingsLocator.edit(blueprint: latest.json, declarations: declarations, target: target)
        let body = LosslessJSON.object(LosslessJSON.Object(["steps": edit.steps])).serialized()
        // Computed once here, off the main actor: a large allow list is
        // thousands of lines, too slow to diff on every redraw of the review.
        let diff = TextDiff.lines(
            from: edit.oldComponent?.serializedString(pretty: true) ?? "",
            to: edit.newComponent.serializedString(pretty: true)
        )
        return PreparedWrite(latest: latest, edit: edit, backupURL: backupURL, patchBody: body, diff: diff)
    }

    /// After the review: a last concurrency check, PATCH, GET and verify.
    func commit(_ prepared: PreparedWrite) async throws -> WriteResult {
        // The review can take a while; make sure nothing changed in the meantime.
        let current = try await service.detail(id: prepared.blueprintID)
        try checkUnchanged(loaded: prepared.latest, latest: current)
        try await send(name: prepared.name, action: .steps) {
            try await service.patchSteps(id: prepared.blueprintID, steps: prepared.edit.steps)
        }
        let readBack = try await readBack(id: prepared.blueprintID, name: prepared.name, action: .steps)
        let result = verify(readBack: readBack, sentSteps: prepared.edit.steps, componentPath: prepared.edit.componentPath, created: false)
        if result.isVerified { pruneBackups() }
        return result
    }

    // MARK: Restore

    /// PATCHes the steps of a backup back, after the same concurrency check and a
    /// fresh backup of the current state.
    ///
    /// - Parameter confirmedRemoving: the payloads the confirmation named as
    ///   losing their hidden password (`maskedPayloadsRemoved`). When the
    ///   restore would remove a hidden password from any other payload, it
    ///   stops before the backup and the PATCH.
    func restore(_ saved: BlueprintBackup, loaded: JamfPlatform.BlueprintDetail,
                 confirmedRemoving: [String] = []) async throws -> WriteResult {
        let backupDetail = try BackupStore.load(saved)
        guard let steps = backupDetail.steps, steps.arrayValue != nil else { throw WriteError.notAnArray }
        let latest = try await service.detail(id: loaded.id)
        try checkUnchanged(loaded: loaded, latest: latest)
        if latest.isDivisionLocked { throw WriteError.readOnly(name: latest.overview.name) }
        if latest.scopeDeviceGroups.isEmpty { throw WriteError.noScope(name: latest.overview.name) }
        let missing = Self.maskedPayloadsMissing(backup: backupDetail, latest: latest)
        if !missing.isEmpty { throw WriteError.maskedNotInBlueprint(name: latest.overview.name, payloads: missing) }
        let removed = Self.maskedPayloadsRemoved(backup: backupDetail, latest: latest)
        if !Set(removed).isSubset(of: confirmedRemoving) {
            throw WriteError.maskedWouldBeRemoved(name: latest.overview.name, payloads: removed)
        }
        _ = try backup(latest)
        try await send(name: latest.overview.name, action: .restore) {
            try await service.patchSteps(id: loaded.id, steps: steps)
        }
        let readBack = try await readBack(id: loaded.id, name: latest.overview.name, action: .restore)
        let same = (readBack.steps ?? .null).isSemanticallyEqual(to: steps)
        return WriteResult(
            detail: readBack, readBackComponent: nil,
            problems: same ? [] : ["The steps Jamf returned differ from the backup’s steps."],
            created: false
        )
    }

    /// A backup holds a masked password as the mask, not the password: Jamf
    /// keeps the stored one only for a payload with the same
    /// `payloadIdentifier` that still holds it, and refuses the mask
    /// anywhere else. The names of the backup's masked payloads the
    /// Blueprint no longer holds that way: gone, or without a masked value
    /// at the same key.
    static func maskedPayloadsMissing(backup: JamfPlatform.BlueprintDetail, latest: JamfPlatform.BlueprintDetail) -> [String] {
        // the Blueprint's masked values now, by payload identifier and key
        let held = Set(latest.maskedValues.compactMap { location in
            location.payloadIdentifier.map { "\($0)\u{0}\(location.key)" }
        })
        return payloadNames(backup.maskedValues.filter { location in
            guard let identifier = location.payloadIdentifier else { return true }
            return !held.contains("\(identifier)\u{0}\(location.key)")
        })
    }

    /// The other way round: the names of the Blueprint's payloads that hold a
    /// masked password now which the backup doesn't have at the same key
    /// (the payload isn't in the backup, or has no password there).
    /// Restoring sends the backup's steps, so Jamf deletes that password,
    /// and no backup can bring it back: the one made just before the restore
    /// holds the mask, not the password. A payload without an identifier is
    /// compared by its place in the steps.
    static func maskedPayloadsRemoved(backup: JamfPlatform.BlueprintDetail, latest: JamfPlatform.BlueprintDetail) -> [String] {
        func place(_ location: JamfPlatform.MaskedValues.Location) -> String {
            let payload = location.payloadIdentifier
                ?? "#\(location.stepIndex).\(location.componentIndex).\(location.payloadIndex)"
            return "\(payload)\u{0}\(location.key)"
        }
        let inBackup = Set(backup.maskedValues.map(place))
        return payloadNames(latest.maskedValues.filter { !inBackup.contains(place($0)) })
    }

    /// The restore confirmation's message: what a restore does, and, when
    /// it would remove a hidden password, which payload loses it and that
    /// the app can't bring it back.
    static func restoreMessage(backupDate: String?, removing payloads: [String]) -> String {
        let base = "The Blueprint’s steps are replaced with those from \(backupDate ?? "the backup"). Deploy afterwards to apply them to devices."
        guard !payloads.isEmpty else { return base }
        let one = payloads.count == 1
        return base + "\n\nThe Blueprint now holds \(one ? "a password in payload" : "passwords in payloads") \(quoted(payloads)) "
            + "that this backup doesn’t have. Restoring removes \(one ? "that password" : "those passwords"), "
            + "and the app can’t bring \(one ? "it" : "them") back: Jamf hides \(one ? "it" : "them"), so no backup holds \(one ? "it" : "them")."
    }

    /// Each payload's name once, in order.
    static func payloadNames(_ locations: [JamfPlatform.MaskedValues.Location]) -> [String] {
        var names = [String]()
        for name in locations.map(\.payloadName) where !names.contains(name) { names.append(name) }
        return names
    }

    static func quoted(_ names: [String]) -> String {
        names.map { "“\($0)”" }.joined(separator: ", ")
    }

    // MARK: Scope

    /// Changes a Blueprint's device groups: concurrency check, backup, PATCH
    /// `{"scope": …}` only, GET and verify that the scope matches and the steps
    /// are untouched. Unlike a steps write, this works on an unscoped Blueprint.
    func changeScope(loaded: JamfPlatform.BlueprintDetail, deviceGroups: [String]) async throws -> ScopeChangeResult {
        guard !deviceGroups.isEmpty else { throw WriteError.emptyScope }
        let latest = try await service.detail(id: loaded.id)
        try checkUnchanged(loaded: loaded, latest: latest)
        // As before a deploy: the scope itself must be as loaded, whether or
        // not Jamf changed "updated" for another admin's scope change.
        guard loaded.scopeDeviceGroups == latest.scopeDeviceGroups else {
            throw WriteError.changedOnServer(name: latest.overview.name, loaded: loaded.overview.updated,
                                             now: latest.overview.updated, latest: latest)
        }
        if latest.isDivisionLocked { throw WriteError.readOnly(name: latest.overview.name) }
        let backupURL = try backup(latest)
        try await send(name: latest.overview.name, action: .scope) {
            try await service.patchScope(id: loaded.id, deviceGroups: deviceGroups)
        }
        let readBack = try await readBack(id: loaded.id, name: latest.overview.name, action: .scope)
        var problems: [String] = []
        if Set(readBack.scopeDeviceGroups) != Set(deviceGroups) {
            problems.append("The scope Jamf returned (\(readBack.scopeDeviceGroups.joined(separator: ", "))) differs from what was sent (\(deviceGroups.joined(separator: ", "))).")
        }
        if !(readBack.steps ?? .null).isSemanticallyEqual(to: latest.steps ?? .null) {
            problems.append("The Blueprint’s steps changed, although only the scope was sent. Compare them with the backup.")
        }
        if problems.isEmpty { pruneBackups() }
        return ScopeChangeResult(
            detail: readBack, previousGroups: latest.scopeDeviceGroups, backupURL: backupURL, problems: problems
        )
    }

    // MARK: New Blueprint

    /// POST a new Blueprint with one step holding the component, then GET and verify.
    func create(
        name: String,
        description: String?,
        deviceGroups: [String],
        stepName: String,
        activationPredicate: String?,
        declarations: [LosslessJSON]
    ) async throws -> WriteResult {
        guard !deviceGroups.isEmpty else { throw WriteError.emptyScope }
        let component = AppSettingsLocator.component(declarations: declarations)
        let step = AppSettingsLocator.step(name: stepName, components: [component], activationPredicate: activationPredicate)
        let id = try await send(name: name, action: .create) {
            try await service.create(name: name, description: description, deviceGroups: deviceGroups, steps: [step])
        }
        let readBack = try await readBack(id: id, name: name, action: .create)
        return verify(
            readBack: readBack, sentSteps: .array([step]),
            componentPath: [.key("steps"), .index(0), .key("components"), .index(0)], created: true
        )
    }

    // MARK: Sending

    /// Sends one write request. A clear refusal from Jamf (4xx) means nothing
    /// was written and is passed on; no answer, a 5xx or an unreadable answer
    /// leaves it open whether Jamf applied it (`outcomeUnknown`).
    @discardableResult
    private func send<T: Sendable>(name: String, action: Action, _ request: () async throws -> T) async throws -> T {
        do {
            return try await request()
        } catch let error as JamfPlatform.APIError where error.hasCode(.divisionPatchNotAllowed) {
            throw WriteError.readOnly(name: name)
        } catch let error as JamfPlatform.APIError where Self.wasNotWritten(error) {
            throw error
        } catch is CancellationError {
            throw WriteError.stopped(name: name, action: action)
        } catch {
            throw WriteError.outcomeUnknown(name: name, action: action, reason: error.localizedDescription)
        }
    }

    /// The GET after a successful write. Its failure doesn't undo the write.
    private func readBack(id: String, name: String, action: Action) async throws -> JamfPlatform.BlueprintDetail {
        do {
            return try await service.detail(id: id)
        } catch {
            throw WriteError.notVerified(name: name, id: id, action: action, reason: error.localizedDescription)
        }
    }

    /// Errors after which the request certainly changed nothing: refused before
    /// sending, or refused by Jamf with a 4xx answer.
    static func wasNotWritten(_ error: JamfPlatform.APIError) -> Bool {
        switch error.kind {
        case .refused, .invalidEnvironmentID, .invalidIdentifier, .signIn: true
        case let .status(status, _, _, _, _): (400..<500).contains(status)
        default: false
        }
    }

    // MARK: Checks

    /// The `updated` timestamp and the steps must both be as loaded.
    func checkUnchanged(loaded: JamfPlatform.BlueprintDetail, latest: JamfPlatform.BlueprintDetail) throws {
        guard Self.isUnchanged(loaded: loaded, latest: latest) else {
            throw WriteError.changedOnServer(name: latest.overview.name, loaded: loaded.overview.updated,
                                             now: latest.overview.updated, latest: latest)
        }
    }

    /// The same `updated` time and the same steps. When either copy has no
    /// `updated` time (Blueprints made in the Jamf UI can have none), the steps
    /// and the scope decide: other fields, such as the deployment state, may
    /// change between two reads without anyone editing the Blueprint.
    static func isUnchanged(loaded: JamfPlatform.BlueprintDetail, latest: JamfPlatform.BlueprintDetail) -> Bool {
        guard loaded.id == latest.id, (loaded.steps ?? .null) == (latest.steps ?? .null) else { return false }
        guard let updated = loaded.overview.updated, let latestUpdated = latest.overview.updated else {
            return (loaded.json["scope"] ?? .null) == (latest.json["scope"] ?? .null)
        }
        return updated == latestUpdated
    }

    /// Compares the read-back with what was sent: the written component must match,
    /// and every other component must be unchanged. Key order and number
    /// formatting are allowed to differ (the server may canonicalize them).
    func verify(readBack: JamfPlatform.BlueprintDetail, sentSteps: LosslessJSON, componentPath: [LosslessJSON.PathComponent], created: Bool) -> WriteResult {
        var problems: [String] = []
        let relative = Array(componentPath.dropFirst())  // drop .key("steps")
        let sentComponent = sentSteps.value(at: relative)
        let readComponent = readBack.json.value(at: componentPath)
        if let sentComponent, let readComponent {
            if !readComponent.isSemanticallyEqual(to: sentComponent) {
                problems.append("The App Settings component Jamf returned differs from what was sent. Compare them below before deploying.")
            }
        } else {
            problems.append("The written component wasn’t found at \(componentPath.pathString) in the read-back.")
        }

        let sent = sentSteps.arrayValue ?? []
        let read = readBack.steps?.arrayValue ?? []
        if sent.count != read.count {
            problems.append("The Blueprint has \(read.count) steps after the write; \(sent.count) were sent.")
        } else {
            var changed = 0
            for (stepIndex, (sentStep, readStep)) in zip(sent, read).enumerated() {
                // A step's own fields (name, activationPredicate, …) must come
                // back as sent; a dropped predicate would change who gets the rules.
                for member in sentStep.objectValue?.members ?? [] where member.key != "components" {
                    let returned = readStep[member.key]
                    if returned == nil || returned?.isSemanticallyEqual(to: member.value) == false {
                        problems.append("Step \(stepIndex + 1)’s \(member.key) came back different from what was sent.")
                    }
                }
                let sentComponents = sentStep["components"]?.arrayValue ?? []
                let readComponents = readStep["components"]?.arrayValue ?? []
                guard sentComponents.count == readComponents.count else {
                    problems.append("Step \(stepIndex + 1) has \(readComponents.count) components after the write; \(sentComponents.count) were sent.")
                    continue
                }
                for (componentIndex, (a, b)) in zip(sentComponents, readComponents).enumerated() {
                    let path: [LosslessJSON.PathComponent] = [.key("steps"), .index(stepIndex), .key("components"), .index(componentIndex)]
                    if path != componentPath && !a.isSemanticallyEqual(to: b) { changed += 1 }
                }
            }
            if changed > 0 {
                problems.append("\(changed) other component\(changed == 1 ? "" : "s") came back different from what was sent.")
            }
        }
        return WriteResult(detail: readBack, readBackComponent: readComponent, problems: problems, created: created)
    }
}
