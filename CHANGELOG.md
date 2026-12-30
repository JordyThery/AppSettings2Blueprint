# Changelog

## 1.3.4 — 2026-12-30

- When a Blueprint holds a password Jamf hides, such as a Wi-Fi password, Review Changes says that Jamf keeps the stored one. Restoring a backup stops before writing when that payload is no longer in the Blueprint or no longer holds the password, as the backup holds asterisks, not the password. When the Blueprint holds such a password that the backup doesn’t have, the restore confirmation names the payload and says that restoring removes the password and the app can’t bring it back.
- **Edit Scope**: when the scope was changed in Jamf in the meantime, Back now starts from the new scope and keeps only your own changes, so groups another admin added are no longer removed. A removal must be confirmed again.
- Restoring a backup no longer removes older backups first, so with a retention other than Forever the backup you restore stays available, also when Jamf refuses the restore. Old backups are now removed after a write or scope change that Jamf confirmed.
- When two App Settings declarations each have an allow list, opening them points out that devices allow only what is on every list while the editor joins them, and deploying such a Blueprint asks for the extra allow list confirmation.
- A Shared iPad App Settings declaration that holds only permission defaults now opens as iOS / iPadOS with Shared iPad on, instead of as macOS.
- An empty app or binary list kept from a Blueprint is now marked as an error when the rule set targets the other platform, and its tab stays visible so the list can be removed. Switching the platform of a rule set that holds only such a list now asks first.
- **Refresh Blueprints** now also reloads the details of a Blueprint that changed in Jamf, so Load into Editor and Deploy no longer read the earlier copy.
- The deploy confirmation now says “up to” the number of devices, as a device in more than one group is counted for each.
- When Jamf didn’t answer clearly, the write and Edit Scope sheets are titled “Write Not Verified” and “Scope Change Not Verified”, as the change may or may not have been made. Review Changes no longer says a never-deployed Blueprint shows Out of Date after writing.
- The editor warns about a TeamID that isn’t a team identifier (10 uppercase letters and digits, or *APPLE*), such as a pasted certificate name, which would never match.
- An empty **AllowedApps** list now gets an editor warning, and deploying it asks for the extra allow list confirmation, as an empty AllowedBinaries does: it hides every app.
- **Local Mac Apps** accepts a dropped symbolic link to an executable, such as a command in Homebrew’s bin folder, instead of refusing it as not an app.
- When Jamf refuses the sign-in, the message now says plainly that the client ID or secret isn’t accepted; the technical details are in the activity log.
- **Settings › Connections** now lists blueprints:create and blueprints:deploy as optional permissions, needed only to write to a new Blueprint and to deploy from the app.

## 1.3.3 — 2026-12-03

- Requests to Jamf identify AppSettings2Blueprint by name and version, as Jamf recommends.
- When a server answers an error with a web page, the error message no longer shows the page’s code; the activity log still keeps the full answer.

## 1.3.2 — 2026-11-28

- **Write to Jamf** keeps the rule set it writes: while the sheet is open, File › New, Open and Import CSV, the View menu's sections and the Blueprint menu's commands are unavailable, so the editor can't be replaced and the sheet can't close in the middle of a write.
- An empty **AllowedBinaries** or **AllowedApps** list in a Blueprint is now shown in the editor, with a Remove button, and pointed out when it's loaded. An empty AllowedBinaries allows nothing, so deploying it asks for the extra confirmation, as for an allow list without the recommended baseline. Two declarations that combine an allow list with an empty one, which together allow nothing, are pointed out the same way.
- **Write to Jamf** says when other Blueprints are still being checked for App Settings in the same device groups, or couldn't be checked, instead of showing no overlap warning.
- Two App Settings declarations combined into one no longer write a setting the app doesn't edit twice; the first value is kept and the load note names it.
- **Review Changes…** no longer writes another backup each time while the Blueprint is unchanged.
- Connection and Keychain messages in the system log no longer show connection identifiers or error details.
- Improved stability of loading Blueprint details and App Store searches.

## 1.3.1 — 2026-11-16

- **Apple Built-in Apps** no longer pushes the window’s content out of view. The sidebar and the list’s top bar stay visible, also when the app opens in that section.
- The **View** menu switches sections: App Store (⌘1), Apple Built-in Apps (⌘2), Local Mac Apps (⌘3), Editor (⌘4) and Blueprints (⌘5).

## 1.3.0 — 2026-11-03

- **Waiting for Jamf is shown**: when Jamf asks the app to wait before trying again, the write, scope, restore and deploy sheets say how long, with **Stop**. A wait lasts at most 60 seconds.
- A Keychain that is locked or refuses access is now reported as such, instead of as an incomplete connection.
- **Use This Connection** in **Settings › Connections** now leaves Demo Mode, as the connection picker and the Connection menu do.
- After switching the connection or Demo Mode, the editor’s rule set is no longer linked to a Blueprint of the previous connection.
- Write to Jamf: a Blueprint whose details can’t be loaded shows the error with **Try Again**, instead of “Loading the Blueprint…”.
- Blueprints without a last-modified time (some made in the Jamf UI) are no longer reported as changed in Jamf when only their deployment state changed.
- Changing a saved connection’s region keeps its stored client secret, so **Test Connection** and **Load Environments** work without typing it again.
- The review diff in Write to Jamf shows each line in full again; long lines scroll sideways.
- **Menu commands and shortcuts**: the File menu has New macOS Rule Set (⌘N), New iOS / iPadOS Rule Set (⌥⌘N), Open Rule Set… (⌘O), Save Rule Set… (⌘S) and Import CSV… (⇧⌘I). A new Blueprint menu has Write to Jamf… (⇧⌘J), Reload Blueprint (⌥⌘R), Edit Scope…, Backups… and Deploy… (⇧⌘D) for the selected Blueprint.
- The window title shows the section you’re in, such as Editor or Blueprints.
- The Write to Jamf, Edit Scope and Restore from Backup sheets can be resized.
- Copy buttons confirm with “Copied”. Error messages in the status bars and the warning about denying Apple’s own apps, the App Store among them, are easier to read.
- Switching the connection or Demo Mode from the Connection menu or Settings now also clears the previous connection’s Blueprints while the main window is closed. Renaming the connection in use keeps the editor’s link to its Blueprint.
- A write, scope change, restore or deployment that finishes after you switched connections is shown in its sheet only, and isn’t added to the new connection’s Blueprints.
- When you stop waiting for Jamf during a write, the sheet says you stopped it and offers only Close.
- Edit Scope checks that nobody changed the scope in Jamf since the sheet opened. After “changed in Jamf”, Back starts from the Blueprint as it is now.
- Stop in a sheet ends only that sheet’s wait.

## 1.2.0 — 2026-10-31

- **Demo Mode**: try the app without a Jamf tenant. Turn it on in the connection picker or the Connection menu (or with **Try Demo Mode** when no connection is set up). It shows a sample organization’s Blueprints and device groups; writes, scope changes, restores and deployments work on the sample data only, and nothing is sent to Jamf. Window titles end in “— Demo” while it’s on. Backups made in Demo Mode go to a temporary folder, and your saved connections and Keychain items are never touched. App Store lookups and local app scans still work as usual.
- **Load Environments** in **Settings › Connections** lists the environments an organization-scoped integration can see, so you can pick the Environment ID instead of copying it.
- **Quitting with unsaved changes** now asks whether to save the rule set first (Save…, Don’t Save, Cancel).
- **Deploy checks the Blueprint once more** just before deploying. If its scope or steps changed in Jamf since the confirmation opened, nothing is deployed and the confirmation is shown again with the new state.
- **Writes that may have reached Jamf** are no longer shown as “Nothing Was Written”. When Jamf accepted a write but reading it back failed, or didn’t answer clearly, the sheet says so and offers only Close, so a Blueprint can’t be created twice by accident.
- **Return no longer creates a Blueprint** or changes a scope: in Write to Jamf’s New Blueprint and in Edit Scope, click the button. Return still opens Review Changes… for an existing Blueprint.
- Write to Jamf opens on **Existing Blueprint** until the Blueprint list is known to be empty. A Blueprint whose details can’t be loaded says so, with **Try Again**, instead of staying on “Loading…”.
- Removing groups in **Edit Scope** also asks for the extra confirmation when the Blueprint’s deployment state is unknown.
- The second deploy confirmation for a macOS allow list without the recommended baseline now also covers App Settings in components the app doesn’t edit.
- Sheets refuse to send anything when the connection was switched while they were open.
- **Backups**: **Settings › General** explains what backups contain and has a **Keep backups** choice (Forever, 1 Year, 90 Days, 30 Days; Forever is the default). The newest backup of each Blueprint is always kept. Backup files and folders are now readable only by your user account.
- The review diff of a large allow list is computed once, off the main thread, instead of on every redraw.
- **View › Fetch Blueprint by ID…**: the toolbar’s Fetch by ID is now also in the menu bar.
- Results, warnings and errors keep their colored symbol but show their text in the normal text color, which is easier to read than orange or green text.
- About is in the app menu only; it’s no longer listed in the Window menu.
- The “Check for updates daily” switch moved from About to **Settings › Updates**; your choice is kept. **Check for Updates…** stays in the app menu.
- Text: American English throughout, “Blueprint” capitalized, “Try Again” and “Show in Finder” everywhere, and dates such as the built-in apps list’s shown as “September 11, 2026”.
- Fixed: **Write to Jamf…** opened before the Blueprints list had loaded (for example, right after launch) showed every Blueprint as “Loading…”, so none could be chosen. Their details now load as soon as the list arrives.

## 1.1 — 2026-10-23

- **Edit Scope** for Jamf Pro: change an existing Blueprint's device groups. Only the scope is sent, after a concurrency check and a backup, and the read-back is verified. Removing groups from a deployed Blueprint needs an extra confirmation. Also the way to scope an unscoped Blueprint before writing to it.
- **Jamf School**: recognized automatically. Writing to existing Blueprints and deploying work as with Jamf Pro; because the Platform API does not list Jamf School device groups, new Blueprints and scope changes are left to Jamf School, and the deploy confirmation shows group IDs.
- **Shared iPad**: an iOS rule set can be written to the user channel, as Apple requires on Shared iPad. Loading such a declaration from a Blueprint turns the option on.
- The Blueprint header shows the scope.

## 1.0 — 2026-10-23

First release.

- **Lookup**
  - App Store search across iPhone, iPad and Mac, with storefront presets; results for the same app on several platforms are merged into one record. App details come from the App Store's MDM lookup when it is available.
  - Apple built-in apps from Apple's published list (75 apps, 53 of them built in).
  - Local Mac apps from `/Applications`, `/System/Applications`, `/System/Cryptexes/App/System/Applications`, optionally `~/Applications`, or a dropped bundle: CDHash, TeamID, SigningID, PathPrefix and SigningState per architecture slice, and the composed `Bundle-ID {Designated-Requirement}` identifier.
- **Rule set**
  - Apps, Binaries and Privacy: Permission Defaults tabs, validated as you edit, with a live JSON preview.
  - A macOS rule set is written as up to two declarations — SYSTEM for binaries, USER for Privacy — as Apple's channel rules require.
  - Warns when a macOS allow list lacks `AlwaysAllowManagedApps` or the Apple-signed baseline.
  - Save and open rule sets as JSON; import and export App Settings Utility's two CSV formats.
  - Undo and redo.
- **Jamf**
  - Connect to the Jamf Platform API (US, EU, APAC) with OAuth client credentials; multiple connections, secrets in the Keychain.
  - List Blueprints, show the App Settings they contain and load one into the editor.
  - Write to a new Blueprint (with device-group scope and an optional activation predicate) or to an existing one: concurrency check, backup, diff review, PATCH of the full `steps` array, and read-back verification.
  - Restore any backup.
  - Deploy after an explicit confirmation listing the device groups and device count, then follow the deployment until it finishes.
  - Activity log with secrets redacted.
- **App**
  - About window with Acknowledgements for App Settings Utility by Anthony Darlow.
  - Daily update check against GitHub releases, which can be turned off.
