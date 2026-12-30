import Foundation
import JTKit

/// Reads App Settings declarations back into a rule set. Keys it does not
/// understand, and values of an unexpected type, are kept in `preserved` /
/// `extras` and written back unchanged by `DeclarationEncoder`.
nonisolated enum DeclarationDecoder {
    struct Result: Sendable {
        var ruleSet: RuleSet
        /// Things the editor should point out, e.g. both app lists set.
        var notes: [String]
        /// Lists that combined declarations held both with entries and as an
        /// empty array: on a device the allow lists intersect, so together they
        /// allowed nothing. The entries are kept and the empty array dropped.
        var droppedEmptyLists: [String] = []
        /// Allow lists (`AllowedApps`, `AllowedBinaries`) that more than one
        /// combined declaration held with entries. Devices intersect them, so
        /// only entries in every list were allowed; here they are joined,
        /// which allows more.
        var joinedAllowLists: [String] = []
    }

    private static let declarationKeys: Set<String> = ["type", "kind", "channelType", "payload"]

    /// What an empty list means, for the load note.
    private static func emptyListNote(_ key: String) -> String {
        switch key {
        case "AllowedApps": "AllowedApps is an empty list, so no app is allowed. It’s kept as it is; remove it on the Apps tab if that isn’t intended."
        case "AllowedBinaries": "AllowedBinaries is an empty list, so no binary is allowed. It’s kept as it is; remove it on the Binaries tab if that isn’t intended."
        default: "\(key) is an empty list. It’s kept as it is; remove it in the editor if it isn’t needed."
        }
    }

    /// Decodes every `com.apple.configuration.app.settings` declaration in `declarations`.
    /// The platform is inferred from the keys unless `platform` is given.
    static func decode(declarations: [LosslessJSON], name: String = "Untitled Rule Set", platform: RulePlatform? = nil) -> Result {
        var ruleSet = RuleSet(name: name)
        var notes: [String] = []
        var seenChannels = Set<String>()
        var hasIOSKeys = false
        var hasMacKeys = false
        var privacyChannels = Set<String>()
        var binaryChannels = Set<String>()
        var appListChannels = Set<String>()
        /// How many declarations added entries to each allow list.
        var allowListSources: [String: Int] = [:]
        /// Keys a combined declaration already held: the first value is kept.
        var dropped: [String] = []

        for declaration in declarations where declaration["type"]?.stringValue == DeclarationEncoder.declarationType {
            let channel = declaration["channelType"]?.stringValue ?? DeclarationEncoder.systemChannel
            if !seenChannels.insert(channel).inserted {
                notes.append("More than one \(channel) App Settings declaration was found; their contents were combined.")
            }
            var parts = ruleSet.preserved[channel] ?? PreservedDeclarationParts()
            if let object = declaration.objectValue {
                for member in object.members where !declarationKeys.contains(member.key) {
                    keep(member, in: &parts.declaration, dropped: &dropped)
                }
            }
            let payload = declaration["payload"]?.objectValue ?? LosslessJSON.Object()
            for member in payload.members {
                switch (member.key, member.value) {
                case ("Allowed", .object(let allowed)):
                    let before = ruleSet.allowedBinaries.count + ruleSet.deniedBinaries.count
                    let appsBefore = ruleSet.allowedApps.count + ruleSet.deniedApps.count
                    let allowedAppsBefore = ruleSet.allowedApps.count
                    let allowedBinariesBefore = ruleSet.allowedBinaries.count
                    decodeAllowed(allowed, into: &ruleSet, parts: &parts, dropped: &dropped, hasIOSKeys: &hasIOSKeys, hasMacKeys: &hasMacKeys)
                    if ruleSet.allowedApps.count > allowedAppsBefore { allowListSources["AllowedApps", default: 0] += 1 }
                    if ruleSet.allowedBinaries.count > allowedBinariesBefore { allowListSources["AllowedBinaries", default: 0] += 1 }
                    if ruleSet.allowedBinaries.count + ruleSet.deniedBinaries.count > before { binaryChannels.insert(channel) }
                    if ruleSet.allowedApps.count + ruleSet.deniedApps.count > appsBefore { appListChannels.insert(channel) }
                case ("Privacy", .object(let privacy)):
                    let before = ruleSet.permissionDefaults.count
                    decodePrivacy(privacy, into: &ruleSet, parts: &parts, dropped: &dropped, hasMacKeys: &hasMacKeys)
                    if ruleSet.permissionDefaults.count > before { privacyChannels.insert(channel) }
                default:
                    keep(member, in: &parts.payload, dropped: &dropped)
                }
            }
            ruleSet.preserved[channel] = parts.isEmpty ? nil : parts
        }

        // A list given both with entries and as [] by combined declarations:
        // the entries are kept, the empty array would be dropped on writing.
        var droppedEmptyLists: [String] = []
        for key in RuleSet.listKeys where ruleSet.editorCount(key) > 0 && ruleSet.keepsEmptyArray(key) {
            ruleSet.removeEmptyList(key)
            droppedEmptyLists.append(key)
            // Denied lists combine, so an empty one changes nothing.
            if key.hasPrefix("Allowed") {
                notes.append("One of the combined declarations has \(key) with entries and another an empty \(key). Devices intersect allow lists, so together they allowed nothing; here the entries are kept and the empty list is dropped.")
            }
        }

        // Allow lists from several declarations: devices intersect them, the
        // editor joins them, which allows more than the devices did.
        let joinedAllowLists = ["AllowedApps", "AllowedBinaries"].filter { allowListSources[$0, default: 0] > 1 }
        for key in joinedAllowLists {
            notes.append("More than one of the combined declarations has \(key) with entries. Devices intersect allow lists, so only entries in every list were allowed; here the lists are joined. Remove what shouldn’t be allowed.")
        }

        let userChannel = DeclarationEncoder.userChannel
        if let platform {
            ruleSet.platform = platform
        } else if hasIOSKeys && hasMacKeys {
            // An empty binary list is still a binary key.
            let hasBinaries = !ruleSet.allowedBinaries.isEmpty || !ruleSet.deniedBinaries.isEmpty
                || ruleSet.hasEmptyList("AllowedBinaries") || ruleSet.hasEmptyList("DeniedBinaries")
            ruleSet.platform = hasBinaries ? .macOS : .iOS
            notes.append("The declaration mixes iOS-only and macOS-only keys. It is opened as \(ruleSet.platform.displayName); fix the keys the editor marks before saving.")
        } else if hasMacKeys || hasIOSKeys {
            ruleSet.platform = hasMacKeys ? .macOS : .iOS
        } else {
            // Neither app lists nor binaries. macOS permission defaults use
            // composed identifiers (which would have set hasMacKeys), so
            // permission defaults on USER with plain bundle IDs are the Shared
            // iPad form, unless they set Accessibility, which exists only on
            // macOS. Any other USER declaration is most likely macOS.
            let setsMacOnlyPermission = ruleSet.permissionDefaults.contains {
                $0.values[PermissionKey.accessibility.rawValue] != nil
            }
            if privacyChannels.contains(userChannel) && !setsMacOnlyPermission {
                ruleSet.platform = .iOS
                notes.append("These permission defaults can be for Shared iPad or for a Mac: the declaration doesn’t say which. They are opened as Shared iPad; if they are for a Mac, switch the platform to macOS.")
            } else {
                ruleSet.platform = seenChannels.contains(userChannel) ? .macOS : .iOS
            }
        }

        // iOS content on the user channel is a Shared iPad declaration.
        if ruleSet.platform == .iOS {
            let iOSChannels = appListChannels.union(privacyChannels)
            if iOSChannels.contains(userChannel) {
                ruleSet.isSharedIPad = true
                if iOSChannels.contains(DeclarationEncoder.systemChannel) {
                    notes.append("App lists or permission defaults were found on both the SYSTEM and USER channels. The rule set is opened for Shared iPad and will be written to the USER declaration.")
                }
            }
        }

        let expectedPrivacyChannel = ruleSet.platform == .macOS ? userChannel : DeclarationEncoder.iOSChannel(for: ruleSet)
        if privacyChannels.contains(where: { $0 != expectedPrivacyChannel }) {
            notes.append("Permission defaults were found on a channel other than \(expectedPrivacyChannel). They will be written to the \(expectedPrivacyChannel) declaration.")
        }
        if binaryChannels.contains(where: { $0 != DeclarationEncoder.systemChannel }) {
            notes.append("Binary rules were found outside the SYSTEM channel. They will be written to the SYSTEM declaration.")
        }
        if !ruleSet.allowedApps.isEmpty && !ruleSet.deniedApps.isEmpty {
            notes.append("Both AllowedApps and DeniedApps are set. Both are kept.")
        }
        if !dropped.isEmpty {
            let keys = Array(Set(dropped)).sorted().map { "“\($0)”" }.joined(separator: ", ")
            notes.append("More than one of the combined declarations had \(keys). The first value is kept; the others are dropped.")
        }
        for key in RuleSet.listKeys where ruleSet.hasEmptyList(key) {
            notes.append(emptyListNote(key))
        }
        ruleSet.appListMode = ruleSet.deniedApps.isEmpty && (!ruleSet.allowedApps.isEmpty || ruleSet.hasEmptyList("AllowedApps")) ? .allow : .deny
        return Result(ruleSet: ruleSet, notes: notes, droppedEmptyLists: droppedEmptyLists, joinedAllowLists: joinedAllowLists)
    }

    /// Keeps a member the editor doesn't interpret; one whose key is already
    /// kept (a second declaration on the same channel) is dropped and named.
    private static func keep(_ member: LosslessJSON.Object.Member, in json: inout PreservedJSON, dropped: inout [String]) {
        if !json.append(member) { dropped.append(member.key) }
    }

    // MARK: Allowed

    private static func decodeAllowed(
        _ allowed: LosslessJSON.Object,
        into ruleSet: inout RuleSet,
        parts: inout PreservedDeclarationParts,
        dropped: inout [String],
        hasIOSKeys: inout Bool,
        hasMacKeys: inout Bool
    ) {
        for member in allowed.members {
            switch member.key {
            case "AllowedApps", "DeniedApps":
                // Only a non-empty array of strings is interpreted; anything else
                // (including an empty array, which means something different from
                // "not set") is kept verbatim.
                guard let items = member.value.arrayValue, !items.isEmpty,
                      items.allSatisfy({ $0.stringValue != nil }) else {
                    // An empty list is still an iOS key (for the platform guess).
                    if member.value.arrayValue?.isEmpty == true { hasIOSKeys = true }
                    keep(member, in: &parts.allowed, dropped: &dropped)
                    continue
                }
                hasIOSKeys = true
                let apps = items.compactMap(\.stringValue).map { AppRule(bundleID: $0) }
                if member.key == "AllowedApps" { ruleSet.allowedApps += apps } else { ruleSet.deniedApps += apps }
            case "AllowedBinaries", "DeniedBinaries":
                guard let items = member.value.arrayValue, !items.isEmpty,
                      items.allSatisfy({ $0.objectValue != nil }) else {
                    // An empty list is still a macOS key (for the platform guess).
                    if member.value.arrayValue?.isEmpty == true { hasMacKeys = true }
                    keep(member, in: &parts.allowed, dropped: &dropped)
                    continue
                }
                hasMacKeys = true
                let rules = items.compactMap(\.objectValue).map(binaryRule)
                if member.key == "AllowedBinaries" { ruleSet.allowedBinaries += rules } else { ruleSet.deniedBinaries += rules }
            case "AlwaysAllowManagedApps":
                guard let value = member.value.boolValue else {
                    keep(member, in: &parts.allowed, dropped: &dropped)
                    continue
                }
                hasMacKeys = true
                ruleSet.alwaysAllowManagedApps = value
            default:
                keep(member, in: &parts.allowed, dropped: &dropped)
            }
        }
    }

    static func binaryRule(_ object: LosslessJSON.Object) -> BinaryRule {
        var rule = BinaryRule()
        for member in object.members {
            guard let text = member.value.stringValue else {
                rule.extras.object.members.append(member)
                continue
            }
            switch member.key {
            case "CDHash": rule.cdHash = text
            case "SigningID": rule.signingID = text
            case "TeamID": rule.teamID = text
            case "PathPrefix": rule.pathPrefix = text
            case "SigningState": rule.signingState = text
            default: rule.extras.object.members.append(member)
            }
        }
        return rule
    }

    // MARK: Privacy

    private static func decodePrivacy(
        _ privacy: LosslessJSON.Object,
        into ruleSet: inout RuleSet,
        parts: inout PreservedDeclarationParts,
        dropped: inout [String],
        hasMacKeys: inout Bool
    ) {
        for member in privacy.members {
            guard member.key == "PermissionDefaults", case .object(let defaults) = member.value,
                  defaults.members.allSatisfy({ $0.value.objectValue != nil }) else {
                keep(member, in: &parts.privacy, dropped: &dropped)
                continue
            }
            for entry in defaults.members {
                guard let object = entry.value.objectValue else { continue }
                // A composed identifier ("bundle {requirement}") is the macOS form.
                if entry.key.contains(" {") { hasMacKeys = true }
                ruleSet.permissionDefaults.append(permissionDefault(key: entry.key, object: object))
            }
        }
    }

    static func permissionDefault(key: String, object: LosslessJSON.Object) -> PermissionDefault {
        var entry = PermissionDefault(appIdentifier: key)
        let permissionKeys = Set(PermissionKey.allCases.map(\.rawValue))
        for member in object.members {
            if member.key == "OrganizationJustification", let text = member.value.stringValue {
                entry.organizationJustification = text
            } else if permissionKeys.contains(member.key), let text = member.value.stringValue {
                entry.values[member.key] = text
            } else {
                entry.extras.object.members.append(member)
            }
        }
        return entry
    }
}
