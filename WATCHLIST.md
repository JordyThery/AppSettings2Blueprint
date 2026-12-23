# AppSettings2Blueprint: watchlist

What this app is waiting for from Apple, Jamf or Microsoft, or must recheck. Check each item when the vendor ships an update.

- **Foundation backup-writing trap (Apple):** Foundation on macOS 27 traps when `.withoutOverwriting` is combined with `.atomic`, so backups are written with `.withoutOverwriting` only. Recheck with each macOS update.
  - Rechecked 2026-12-18 on macOS 27.3 with Xcode 27.3, a small program writing into a new temporary folder (not the Backups folder): `Data.write` with `[.withoutOverwriting, .atomic]` still traps, already on the first write into the empty folder ("Fatal error: withoutOverwriting is not supported with atomic"). Unchanged: backups keep using `.withoutOverwriting` only.
- **tvOS and visionOS in Apple's App Settings schema (Apple, Jamf):** since the 27.0 schema (`app.settings.yaml`, branch `release`), `AllowedApps` and `DeniedApps` also apply to tvOS and visionOS (system channel), and `Privacy` doesn't apply there. The app's “iOS / iPadOS” platform writes the same keys, so nothing changes unless Jamf lets Blueprints target those platforms; then name them in the editor and keep Privacy out. Recheck with each schema release and Jamf Blueprints update. Noted 2026-12-23.
- **Apple's macOS example has LocationAccuracy (Apple):** the schema's `example2.json` puts `LocationAccuracy` in a macOS permission default, while the schema marks that key as not applicable on macOS. The app follows the schema, so that example opens with an error. Recheck when Apple updates the schema or its examples. Noted 2026-12-23.
