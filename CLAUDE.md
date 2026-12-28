# AppSettings2Blueprint: instructions for Claude

At the start of every conversation, run ../JTKit/Scripts/check-versions.sh (or fetch it from GitHub if ../JTKit isn’t there) and mention the result in one line if anything is out of date.

Shared code and the standards for every app: see JTKit's CLAUDE.md and ROADMAP.md (github.com/JordyThery/JTKit, or ../JTKit in the workspace). This app's own unscheduled ideas are in ROADMAP.md (nothing planned).

## What the app does

A macOS app for Mac admins who use Jamf. It finds app identifiers (App Store, Apple built-in apps, local Mac apps), builds Apple's `com.apple.configuration.app.settings` (DDM) rules in a validated editor, and writes them to a Jamf Blueprint through the Jamf Platform API, then deploys after confirmation. Identifier discovery is based on Anthony Darlow's App Settings Utility (MIT); keep that credit in README.md, THIRD-PARTY-NOTICES.md and About › Acknowledgements.

It is not a policy advisor: it shows what each identifier matches; the admin decides what to allow or deny.

## How to work on it

- App-only work: open `AppSettings2Blueprint.xcodeproj`. Its notes load there and it builds against the published JTKit.
- Anything that changes JTKit: work in `~/Developer/Apps.xcworkspace`.
- Build releases from the app's own project. Never have the app open in both the project and the workspace.
- Commit and push to a branch without asking (decided by Jordy on 2026-12-28); he approves each milestone before it’s merged into main. After merging into main, push main to origin straight away (keep GitHub in sync). Before pushing, check the new commits contain no credentials, Environment IDs, tenant names or screenshots. The repo is public; `.gitignore` ignores PNGs in the repo root because they are often credential screenshots. README images go in `docs/`.

## Architecture

- `App/`: `AppModel` (active connection, Blueprint list, device groups, Jamf School detection), `RuleSetDocument` (the rule set, undo), `JamfWriteModel`, `DeployModel`, `EditScopeModel`, `AppStoreModel`, `LocalAppsModel`, `AboutInfo` (About and the App Settings Utility acknowledgement), `UnderTest` (the under-tests guard, see Testing).
- `Rules/`: `RuleSet`, `BinaryRule`, `PermissionDefault`, `RuleValidator`, `DeclarationEncoder` / `DeclarationDecoder` (rule set to and from declarations).
- `Blueprints/`: `AppSettingsLocator` (finds and replaces the App Settings component), `BlueprintWriter` (prepare, back up, write, verify, restore), `BackupStore` (folder, retention key and live-check folder on JTKit's `TimestampedBackupStore`).
- `Lookup/`: `AppStoreClient`, `CodeSignatureInspector`, `MachOSlices`, `LocalAppScanner`, `AppleBuiltInApps` (with `Resources/AppleBuiltInApps.json`).
- `Interop/`: App Settings Utility's two CSV formats, import and export.
- `API/`: `RequestAllowList` and `PlatformAPIClient` (builds JTKit's client with the app's allow-list and hint); `APIError`.
- `Connection/`: `ConnectionProfile`, `ProfileStore` (on JTKit's `ConnectionStore`).
- `Core/TextDiff` (review diff), `Views/` (SwiftUI; `RetryWaitBanner` shows a sheet's `RequestWaits` with Stop).

From JTKit: `JamfPlatform` (client, Blueprints list/get/create/PATCH steps/PATCH scope/deploy/report, device groups, deploy watch, error format, `PermissionProblem`, `PermissionCheck` for Test Connection, environments, the division-lock sentence), `LosslessJSON`, `JamfRegion`, `RequestRecorder` + `RequestWaits` (retry waits with Stop) + `ActivityLog` + `ActivityLogWindow`, `ConnectionStore` + `KeychainSecretStore` + `ConnectionsSettingsTab` + `ConnectionPicker` + `ConnectionCommands`, `TimestampedBackupStore` + `BackupRetention`, `DemoMode` + `DemoModeToggle`, `LiveLaunch` (the release check's live-check switch), `TestRun` (under tests: attempt logs, refusing session), `AboutWindow` + `Acknowledgement`, `SettingsWindow`, `UpdateChecker` + `AppInfoCommands`. Unit tests use `JTKitTestSupport` and, for the live checks, `JTKitLiveCheck`; UI tests use `JTKitUITestSupport`.

App-specific (stays here): declaration encoding/decoding, rules and validation, `AppSettingsLocator`, `BlueprintWriter`, CSV, App Store and code-signature lookups, the allow-list, Jamf School detection.

Extend JTKit instead of adding another copy. If something here would be useful to another app, it belongs in JTKit (via the workspace).

**Stored data, never rename:** UserDefaults `connectionProfiles` and `selectedConnectionProfileID`; `ConnectionProfile` field names; region values `us`/`eu`/`apac`; Keychain service `AppSettings2Blueprint.client-secret`, account = profile UUID; backups in `~/Library/Application Support/AppSettings2Blueprint/Backups/<blueprint ID>/`.

## Writing to Blueprints: rules

- The Blueprints API applies PATCH as a JSON merge-patch, which replaces arrays wholesale. Always send the complete `steps` array, with everything outside the App Settings component exactly as received (`LosslessJSON` keeps key order and number text). Never reformat or re-sort JSON.
- Only the `com.jamf.ddm-strict` component is edited. App Settings in other components are shown, not changed.
- Order of a write: fetch again, check `updated` and the steps are unchanged, back up, PATCH, verify against a read-back. If the Blueprint changed on the server, write nothing.
- Backups are never overwritten: `.withoutOverwriting` only, never combined with `.atomic`; folders 0700, files 0600 (they hold other components' secrets). JTKit's `TimestampedBackupStore` carries this out; don't add an app-side writer. The backup before a change reuses the Blueprint's newest backup when it holds exactly the same bytes (`BackupStore.backUp`), so a repeated review adds no copy. Old backups are removed only by the retention the user chooses in Settings › General (default Forever), never the newest one of a Blueprint, and only after a verified write or scope change (`BlueprintWriter.pruneBackups`); never in the backup step and never during a restore, so the backup being restored can't be removed before its PATCH.
- After a write request was sent, a failure (no clear answer, or the read-back failing) is `WriteError.notVerified`/`.outcomeUnknown`: the sheet shows "not verified" with Close only, never Back, so a create can't be repeated.
- Deploy fetches the Blueprint again just before the POST; if `updated`, steps or scope differ from what was confirmed, it shows the confirmation again, unconfirmed.
- Never send `divisionId`. Division-assigned Blueprints are read-only (JTKit's `DIVISION_PATCH_NOT_ALLOWED`).
- The allow-list permits only GET, `POST /auth/token`, Blueprint create, PATCH and deploy. Never add DELETE or undeploy.
- Writing never deploys. Deploy needs a confirmation listing groups and device count, and a second one for a macOS allow list without `AlwaysAllowManagedApps` or the Apple-signed baseline (an empty `AllowedBinaries` counts: it allows nothing), for `AllowedBinaries` or `AllowedApps` in more than one declaration of a component (devices intersect them), and for an empty `AllowedApps` (it hides every app). Removing groups from a deployed Blueprint needs an extra confirmation.
- Edit Scope sends only the scope, after the same checks and backup, and verifies the steps are unchanged.

## Verified Jamf behavior

- The Jamf UI writes App Settings as component `com.jamf.ddm-strict`, channelType `SYSTEM`, with declaration members in the order `kind, type, payload, channelType`. An empty component has `payload: {}`. New declarations follow the same order.
- A Blueprint created in the Jamf UI can have `scope: null` and `description: null`, even though POST requires at least one device group.
- PATCH of `steps` on a Blueprint with `scope: null` fails with 400 NotBlank (field `scopeId`). The app refuses before backup or PATCH (`BlueprintWriter.WriteError.noScope`). A scope-only PATCH `{"scope":{"deviceGroups":[…]}}` on such a Blueprint succeeds (204); after that, steps PATCHes work.
- Any scope change to a deployed Blueprint makes it Out of Date. After a write, a never-deployed Blueprint stays Not Deployed.
- The Blueprints API returns a Wi-Fi payload's `Password`, and `UserName`, `UserPassword` and `OuterIdentity` in its `EAPClientConfiguration`, as ten asterisks (sandbox, 11.34.1, 2026-12-24). Steps sent back with the mask are accepted (204) while the payload's `payloadIdentifier` is unchanged, also with other changes around it; with a new identifier, in a payload that never had the value or in a new Blueprint the answer is 400 `VALIDATION_FAILURE`; leaving the key out deletes the stored value. A device has confirmed that Jamf keeps the real password (2026-12-27, Jamf Pro 11.34.1): after such a write with a new App Settings component and a deployment, an iPad on iPadOS 27.3 joined the Wi-Fi network without anyone typing the password. Only a WPA2 password was tested, not the user name and password of an enterprise (EAP) network. So a write sends the mask back unchanged and the review says so (`PreparedWrite.maskedNote`), and a restore stops before the backup and PATCH when a masked payload of the backup is no longer in the Blueprint with the same identifier, or no longer has a masked value at the same key (`WriteError.maskedNotInBlueprint`). The other way round, a backup without the password restored over a Blueprint that holds one deletes it for good: the restore confirmation names that payload and says the app can't bring the password back (`BlueprintWriter.maskedPayloadsRemoved`, `restoreMessage`), and `restore` stops before the backup and PATCH unless it was confirmed for exactly those payloads (`WriteError.maskedWouldBeRemoved`). Masks are found with JTKit's `JamfPlatform.MaskedValues`.
- PATCH of `name` or `description` returns 204 and does not change the deployment state. A name over 200 characters gives 400 Size; an empty or null name is accepted although the spec says minLength 1. (From notes; the app doesn't rename yet.)
- **Jamf School** environments work through the same Platform API: list, detail, create, PATCH steps and deploy (202, then PENDING, then SUCCEEDED) all behave as on Jamf Pro, and App Settings read back identically. School's own components are `com.jamf.ddm.*` with Jamf-specific `configuration` objects, no `declarations`. School device group IDs are numeric strings, not UUIDs. The device-groups list returns 404 `TENANT_NOT_FOUND`; that is how the app detects School (`AppModel.isJamfSchool`).

## Apple's channel rules (from Apple's app.settings schema)

- macOS: `AllowedBinaries`, `DeniedBinaries` and `AlwaysAllowManagedApps` are system-channel only; `Privacy` is user-channel only. iOS: system channel; Shared iPad: user channel.
- `apply: combined`: Allowed* lists intersect, Denied* lists union, `AlwaysAllowManagedApps` is a boolean OR, enums take the last value.
- Decided by Jordy: a macOS rule set is written as a SYSTEM declaration (binaries) and a USER declaration (Privacy), SYSTEM first, both in the same `com.jamf.ddm-strict` component. The Shared iPad option writes the iOS declaration on USER.
- Keys the app doesn't know are kept and written back unchanged.

## Product decisions

- Jamf School: no scope editing and no new-Blueprint creation (no device group list). Deploy stays available and shows group IDs instead of names and counts. Scope editing is a Jamf Pro feature.
- App Store lookups are logged in the activity log as "App Store" and are not retried. Lookups never include Jamf data or credentials.
- Keep README's Permissions and Network tables complete when adding an endpoint or host. The Permissions table moves with the code, in the same commit, whenever a permission is added, removed or renamed; `ReadmePermissionsTests` checks it against `AppModel.readChecks` and its list of write permissions.
- A connection or Demo Mode switch is applied by `AppModel` (it observes `connectionKey`: demo, the connection's ID, region, Environment ID and client ID; a rename isn't a switch), never by a view. Sheets store or link a result only while `connectionGeneration` is still theirs.
- Menu commands (File: New, Open, Save, Import CSV; Blueprint: Write to Jamf, Reload, Edit Scope, Backups, Deploy) set `AppModel.editorCommand`/`blueprintCommand`; `ContentView` shows the section, which runs it with its own confirmations. While Write to Jamf is open (`AppModel.isWritingToJamf`), New, Open, Import CSV, the View menu's sections, the Blueprint menu's commands and Fetch by ID are off (a section switch would close the sheet mid-write), and the write links and marks saved only the rule set it wrote. Each sheet has its own `RequestWaits` (`AppModel.service(waits:)`). Sheets are made resizable with `resizableSheet(minWidth:minHeight:)`; a synthesized XCUI drag doesn't resize any window, so that isn't UI-tested.
- Secrets are read with `readSecret`; a Keychain that refuses or is locked is `APIError.keychainUnreadable`, never "no complete connection".
- The activity log records no Blueprint request or response bodies (JTKit's default; only error answers): other components can hold Wi-Fi passwords. Don't set `recordsBodies`.
- Under the live-check switch (`LiveLaunch`) backups go to `LiveLaunch.appFilesFolder("Backups")`, the connection store holds only the release check's connections and the selection isn't saved.

## Watchlist

What this app waits for from Apple, Jamf or Microsoft, or must recheck: see WATCHLIST.md.

## Testing

- **Unit tests** (Swift Testing, `AppSettings2BlueprintTests`): scheme `AppSettings2Blueprint`, ⌘U or `xcodebuild test -scheme AppSettings2Blueprint -only-testing:AppSettings2BlueprintTests`. No real network: `Support/MockURLProtocol` and `JTKitTestSupport`. Test settings live in the test process's temporary folder (`Support/TestSettings`), never in Preferences.
- **Under tests** (`App/UnderTest`, JTKit's `TestRun`): the unit-test host and a sandbox launch (the UI tests) start with settings and secrets of their own (`AppModel.forLaunch()`: a throwaway domain or the sandbox suite, `SandboxSecretStore`, Demo Mode off, no App Store lookups, no update check), and Xcode previews use `AppModel.preview()`; no saved connection, Keychain item or real setting is read. The update checker then counts as a sandbox one (no daily or manual check). A model still given the saved connections (`ProfileStore.holdsSavedConnections`) refuses the sign-in's Keychain read (`AppModel.savedCredentials`) and gets JTKit's refusing session: every request, sign-in included, is refused before it's sent, and every refusal is written to the attempt log (`AppSettings2Blueprint-under-test` in the temporary folder). The live checks record "no request to a saved connection under tests" before the live steps and as the last step, so any attempt fails the release check; `release-check.sh` empties the log first. Demo Mode is answered inside the app and never refused.
- Run a release check or UI test when it’s needed, without asking (decided by Jordy on 2026-12-28); it may run unattended (start with `nohup`, then poll). One at a time on this Mac: the release check takes the shared lock itself, any other UI test goes behind `../JTKit/Scripts/test-lock.sh "AppSettings2Blueprint UI test" xcodebuild test …`, never through the Xcode MCP (“Testing” in JTKit’s CLAUDE.md).
- **UI tests** (`AppSettings2BlueprintUITests`, own scheme): never run the full suite or `Scripts/run-ui-tests.sh` without test names; pick the single tests that fit the change (see "Testing" in JTKit's CLAUDE.md). For a single named test: `Scripts/run-ui-tests.sh Class/testName`. Use the script, not the Xcode MCP (Xcode crashed during UI test runs). They drive the Debug build and need no Jamf credentials.
  - On failure: UI tree in `/tmp/as2b-uidump.txt`, screenshots in `/tmp/as2b-uitest-attachments`.
  - The README screenshots are `WebsiteScreenshotUITests`' Demo Mode shots: `as2b-editor` → `docs/screenshot-ruleset.png`, `as2b-lookup` → `docs/screenshot-localapps.png` (exported to `/tmp/as2b-uitest-attachments`). `ScreenshotUITests` takes older ones without Demo Mode. Hands off the Mac while either runs.
  - Every UI test launches with `-JTKitSandbox YES`: no saved connection, Keychain item or real preference is read or written; the app's own settings go to the sandbox suite (`AppModel.defaults`).
  - Launch arguments (`-sidebarSelection`, `-checksForUpdates NO`, `-NSNavLastRootDirectory`) override UserDefaults writes. So persisted app state is read once into `@State`, never bound with `@AppStorage`.
  - XCUI on macOS 27: SwiftUI `Text` exposes its string as `value` (label empty); a SwiftUI `Table` is an outline; TabView tabs are `.tab` elements; confirmation-dialog buttons need sheet/dialog scoping (otherwise the Touch Bar copy matches); undo needs editing to end first (a focused text field keeps its typing on the window's undo stack). A title with the heading trait exposes its string as the label: find it with `staticTexts["…"]`, not a predicate's `firstMatch`. A fresh test runner crashes (CGS_REQUIRE_INIT) when its first event is a key press, so `DemoSmokeUITests.didLaunch` clicks the title bar first.
  - Extend the `AppSettingsUITestCase` helpers instead of raw queries. Add accessibility identifiers or labels in the app when an element is hard to find.
- **Release check**: `Scripts/release-check.sh` (scheme "AppSettings2Blueprint Release Check"; `--local-jtkit` before a JTKit version is tagged). Own-project build against the published JTKit and sign-in, unit tests, `DemoSmokeUITests` in demo mode (the only UI tests it runs), live checks on jamf-test-a over the Platform API, report. `--fault saved-connection-attempt` (with `--local-jtkit`) checks that a request to a saved connection under tests fails the run. Tenants come only from the local allow-list outside git. Never name a tenant in this repo.
  - Live checks (`LiveCheckTests.swift`, skipped on ⌘U): an empty **static** `JTKTEST AS …` computer group (checked for 0 members before scoping and again before deploying; never a smart group), a `JTKTEST` Blueprint with one app setting created and written by `BlueprintWriter` with the app's own client and allow-list, deployed, read back, then removed. Backups go to a temporary folder. Deleting test objects is done only by the test code through JTKit's guarded network; the app's own allow-list still never sends DELETE or undeploy.
  - Verified 2026-10-28: a deployed Blueprint can be deleted directly (no undeploy). Jamf removes it in the background; until then the group's DELETE answers 422 `HAS_DEPENDENCIES`, so the check waits and retries only that answer.
  - The fingerprint compares `connectionProfiles`, `selectedConnectionProfileID`, `demoMode`, `sidebarSelection`, `appStoreStorefront`, `includeUserApplicationsFolder`, `backupRetentionDays` (single settings: the preferences file also holds window frames), `Backups/` and the Keychain item names.

## Releasing

1. Set the version (`MARKETING_VERSION`) and build number (`CURRENT_PROJECT_VERSION`) of the app target.
2. CHANGELOG.md: move "Unreleased" under the new version; short, user-facing bullets. Update README.md if features, permissions or hosts changed. Release notes (CHANGELOG entries and GitHub release notes) are for the end user: professional and concise, saying what changed for them, and never mentioning the release check, reviews, tests, test targets, AI tools, JTKit step numbers or how a problem was found (decided by Jordy on 2026-11-01).
3. Build from `AppSettings2Blueprint.xcodeproj` against the published JTKit. Hardened Runtime stays on; the app is not sandboxed.
4. Sign and notarize only when Jordy asks for AppSettings2Blueprint by name in that conversation, after his check by hand; a go for one release never counts for another (JTKit/CLAUDE.md, “Releasing an app”). From the committed release version: `../JTKit/Scripts/sign-and-notarize.sh --app "AppSettings2Blueprint" --version X.Y.Z --zip AppSettings2Blueprint-X.Y.Z.zip`. It archives, exports with Developer ID, notarizes, staples, checks with `codesign`, `spctl` and `stapler`, makes the zip and checks a copy from it; stop and tell Jordy if it stops. After Jordy approves the notes, attach the zip to `gh release create`, tagged `vX.Y.Z`. The updater reads GitHub's latest release, so the tag must be a version (suffixes like `v1.2.1-hotfix` are understood).
5. A shields release badge fetched before the release exists stays cached: purge GitHub's camo cache after shields' 5-minute cache has expired.
6. Website: follow ../jordythery.be/CLAUDE.md on main, section "When an app is released": check src/content/apps/appsettings2blueprint.md against the released README and CHANGELOG, run npm run build (it must pass), and open a pull request on branch <app>-<version>. Jordy merges, which publishes the site.

Before any of this, follow the release gate in JTKit/ROADMAP.md.

## Repo conventions

Public MIT repo under github.com/JordyThery, laid out like his other apps: README with centered `docs/icon.png`, tagline, release/macOS/license badges, a "Support" section linking buymeacoffee.com/jordythery, and `.github/FUNDING.yml`. Bundle IDs start with `be.jordythery.`.
