# StorageManager

A native macOS (SwiftUI) app to see what's filling your disk and reclaim space safely.
Built from [docs/plans/2026-06-14-001-feat-macos-storage-manager-plan.md](docs/plans/2026-06-14-001-feat-macos-storage-manager-plan.md).

## What it does

- **Browse** — scan your Home folder, see the biggest files and folders largest-first, drill down. Honest about space that *isn't* freed by deleting files (APFS purgeable, iCloud-offloaded, items already in Trash).
- **Clean Junk** — tiered, allowlist-only junk: Xcode DerivedData (always safe), app caches + logs (skips running apps, discloses cost), and old downloads (off by default).
- **Trash** — staged deletions are reversible; emptying is the one explicit, double-confirmed action that actually frees space.

## Safety model

- Deletion is **Trash-only** by default. A build-time gate (`BuildGuardTests`) forbids permanent-delete primitives (`removeItem`/`unlink`) anywhere except the file-system wrapper, and the only permanent path is `TrashService.emptySelected`, behind an explicit confirmation.
- A hardcoded **`PathGuard`** denylist keeps credential/system paths (Keychains, Cookies, Mail, `.ssh`, …) and package-bundle internals (`.photoslibrary`, `.app`) out of scan, junk, and delete.

## Build & run

The Xcode project is generated from `project.yml` (it is gitignored). You need [XcodeGen](https://github.com/yonasdev/XcodeGen) (`brew install xcodegen`) and Xcode.

```bash
xcodegen generate
open StorageManager.xcodeproj   # then Run (⌘R)
```

Run the tests from the command line:

```bash
xcodebuild test -project StorageManager.xcodeproj -scheme StorageManager -destination 'platform=macOS'
```

## Full Disk Access

The app is **non-sandboxed** and needs **Full Disk Access** to see `~/Library` and other apps' data. On first launch it walks you through granting it in System Settings → Privacy & Security, then offers a relaunch (the grant only takes effect after restarting the app).

> Note: macOS keys the FDA grant to the app's **code-signing identity**. Build with a stable signing identity (run from Xcode with your team selected) so the grant survives rebuilds — an ad-hoc-signed binary loses Full Disk Access on every build.

## Layout

- `StorageManager/Engine/` — `ScanEngine`, `JunkScanner`, `DeleteService`, `TrashService`, `PathGuard`, `FileNode`
- `StorageManager/Support/` — `FileSystem` seam, `ByteFormatting`, `FullDiskAccess`
- `StorageManager/ViewModels/` — `AppModel`
- `StorageManager/Views/` — Browse, Junk, Trash, Confirmation, Onboarding
- `StorageManagerTests/` — engine unit tests + the build guard
