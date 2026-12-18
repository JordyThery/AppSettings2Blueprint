# AppSettings2Blueprint: watchlist

What this app is waiting for from Apple, Jamf or Microsoft, or must recheck. Check each item when the vendor ships an update.

- **Foundation backup-writing trap (Apple):** Foundation on macOS 27 traps when `.withoutOverwriting` is combined with `.atomic`, so backups are written with `.withoutOverwriting` only. Recheck with each macOS update.
  - Rechecked 2026-12-18 on macOS 27.3 with Xcode 27.3, a small program writing into a new temporary folder (not the Backups folder): `Data.write` with `[.withoutOverwriting, .atomic]` still traps, already on the first write into the empty folder ("Fatal error: withoutOverwriting is not supported with atomic"). Unchanged: backups keep using `.withoutOverwriting` only.
