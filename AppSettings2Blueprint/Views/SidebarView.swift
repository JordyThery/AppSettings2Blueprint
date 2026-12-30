import JTKit
import SwiftUI

/// Top-level destinations: Lookup | Rule Set | Jamf, in sidebar order (the
/// View menu's ⌘1 to ⌘5 follow it).
enum SidebarItem: String, Hashable, CaseIterable {
    case appStore
    case builtInApps
    case localApps
    case ruleSet
    case blueprints

    /// The window title while the section is shown.
    var title: String {
        switch self {
        case .appStore: "App Store"
        case .builtInApps: "Apple Built-in Apps"
        case .localApps: "Local Mac Apps"
        case .ruleSet: "Editor"
        case .blueprints: "Blueprints"
        }
    }
}

struct SidebarView: View {
    @Binding var selection: SidebarItem?

    var body: some View {
        List(selection: $selection) {
            Section("Lookup") {
                Label("App Store", systemImage: "bag")
                    .tag(SidebarItem.appStore)
                Label("Apple Built-in Apps", systemImage: "apple.logo")
                    .tag(SidebarItem.builtInApps)
                Label("Local Mac Apps", systemImage: "macwindow")
                    .tag(SidebarItem.localApps)
            }
            Section("Rule Set") {
                RuleSetSidebarRow()
                    .tag(SidebarItem.ruleSet)
            }
            Section("Jamf") {
                Label("Blueprints", systemImage: "square.stack.3d.up")
                    .tag(SidebarItem.blueprints)
            }
        }
    }
}

/// A static "Editor" destination. The open document's name appears beneath it,
/// with an edited dot and an error count, so the row reads as navigation and the
/// name as document state.
private struct RuleSetSidebarRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let document = model.ruleSet
        let errors = document.issues.filter { $0.severity == .error }.count
        Label {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("Editor")
                    Spacer()
                    if errors > 0 {
                        Text("\(errors)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 5)
                            .background(.red.opacity(0.2), in: Capsule())
                            // Red on a red wash is about 2.4:1; the wash carries the color.
                            .foregroundStyle(.primary)
                            .help("\(errors) error\(errors == 1 ? "" : "s")")
                            // Said, not only shown in red.
                            .accessibilityLabel("\(errors) error\(errors == 1 ? "" : "s")")
                    }
                }
                HStack(spacing: 4) {
                    Text(document.ruleSet.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if document.isDirty {
                        Circle().fill(.secondary).frame(width: 6, height: 6)
                            .help("Unsaved changes")
                            .accessibilityElement()
                            .accessibilityLabel("Unsaved changes")
                    }
                }
            }
        } icon: {
            Image(systemName: "checklist")
        }
    }
}

/// Deployment state of a Blueprint: JTKit's badge, the state's name in the
/// primary color on a wash of the state's color.
struct DeploymentStateBadge: View {
    let state: JamfPlatform.BlueprintState

    var body: some View {
        StatusBadge(state.displayName, style: state.badgeStyle)
            .accessibilityLabel("Deployment state: \(state.displayName)")
    }
}
