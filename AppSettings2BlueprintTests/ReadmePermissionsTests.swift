import Foundation
import JTKit
import Testing
@testable import AppSettings2Blueprint

/// README.md's Permissions table moves with the code: every permission the
/// app needs is in it, and every row maps to something the app uses.
@Suite("README permissions") @MainActor
struct ReadmePermissionsTests {
    struct Row {
        var permission: String
        var scope: String
        var isRequired: Bool
    }

    /// Write permissions: Test Connection can't check them without writing, so
    /// the code has no machine-readable list of them (the Connections footer
    /// names them in a sentence). Each maps to the request the allow-list
    /// permits for it, checked below.
    static let writePermissions: [String: (method: String, path: String)] = [
        "blueprints:create": ("POST", "/blueprints/v1/blueprints"),
        "blueprints:update": ("PATCH", "/blueprints/v1/blueprints/id"),
        "blueprints:deploy": ("POST", "/blueprints/v1/blueprints/id/deploy"),
    ]

    /// Jamf Account's names (Permission column of Jamf's permissions map).
    static let jamfNames = ["blueprints": "Blueprints", "device-groups": "Device groups"]
    static let actions = ["read": "Read", "create": "Create", "update": "Update", "delete": "Delete", "deploy": "Deploy"]

    static func rows() throws -> [Row] {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let readme = try String(contentsOf: repository.appendingPathComponent("README.md"), encoding: .utf8)
        let start = try #require(readme.range(of: "\n## Permissions\n"))
        let rest = readme[start.upperBound...]
        let section = rest.range(of: "\n## ").map { rest[..<$0.lowerBound] } ?? rest
        return section.split(separator: "\n")
            .filter { $0.hasPrefix("| ") && !$0.hasPrefix("| Permission ") }
            .map { line in
                let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                let permission = cells.first ?? ""
                let scope = permission.firstRange(of: /\(`([^`]+)`\)$/).map { String(permission[$0].dropFirst(2).dropLast(2)) } ?? ""
                return Row(permission: permission, scope: scope, isRequired: cells.count > 1 && cells[1].hasPrefix("**Required.**"))
            }
    }

    @Test func tableIsWellFormed() throws {
        let rows = try Self.rows()
        #expect(!rows.isEmpty)
        for row in rows {
            let parts = row.scope.split(separator: ":").map(String.init)
            #expect(parts.count == 2, "\(row.permission): no scope in backticks")
            guard parts.count == 2 else { continue }
            let name = Self.jamfNames[parts[0]] ?? "?"
            let action = Self.actions[parts[1]] ?? "?"
            #expect(row.permission == "\(name) — \(action) (`\(row.scope)`)")
        }
        // required rows first
        let firstOptional = rows.firstIndex { !$0.isRequired } ?? rows.count
        #expect(rows[firstOptional...].allSatisfy { !$0.isRequired })
    }

    @Test func tableMatchesTheCode() throws {
        let rows = try Self.rows()
        let inTable = Set(rows.map(\.scope))
        let checked = Set(AppModel.readChecks.map(\.permission))
        let needed = checked.union(Self.writePermissions.keys)
        #expect(inTable == needed)
        // Test Connection fails without the read checks: they are required.
        for row in rows where checked.contains(row.scope) {
            #expect(row.isRequired, "\(row.scope) is checked by Test Connection")
        }
        // Each write permission's request is one the app may send.
        for (scope, request) in Self.writePermissions {
            #expect(RequestAllowList.isPermitted(method: request.method, path: request.path), "\(scope)")
        }
    }
}
