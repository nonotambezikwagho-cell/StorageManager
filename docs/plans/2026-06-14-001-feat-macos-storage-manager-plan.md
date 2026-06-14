---
title: "feat: macOS Storage Manager — see and safely reclaim disk space"
type: feat
date: 2026-06-14
status: draft
depth: standard
origin: none (solo plan from direct request)
---

# feat: macOS Storage Manager — see and safely reclaim disk space

**Target repo:** StorageManager (greenfield — this repo). App working title: **StorageManager** (placeholder; rename freely).

## Summary

A native macOS (SwiftUI) app for a MacBook M4 Air that solves "I'm out of space and deleting files is painful." It does two things: **shows** where storage went (biggest files and folders, drill-down, accurate on-disk sizes) and **cleans** safely (find known-safe junk, delete only to Trash, always preview and confirm). Safety is the defining constraint: nothing is ever permanently deleted, so any mistake is recoverable from the Trash.

The plan targets a working single-window app with a scan engine, a storage browser, a junk finder, and a Trash-only delete flow. Duplicate detection, treemap visualization, and scheduled cleanup are explicitly deferred.

---

## Problem Frame

Freeing space on macOS today means manually hunting through Finder, guessing what is large, fearing what is safe to remove, and getting misled by macOS reporting "used" space that deleting files can't reclaim (APFS purgeable space, iCloud-offloaded placeholders). The user wants one tool that makes the situation legible and lets them reclaim space without anxiety.

**Who it's for:** a single user on their own Mac (not App Store distribution).

**Core outcome:** open the app → understand what's eating the disk → reclaim space confidently, with zero risk of irreversible loss.

---

## Requirements

- **R1 — Scan & visualize.** User picks a volume or folder; the app shows total size and per-item sizes, sorted largest-first, with drill-down into subfolders.
- **R2 — Accurate sizing.** Sizes reflect actual on-disk footprint (allocated size), not logical size; sparse, compressed, and hard-linked files are handled sanely.
- **R3 — Safe multi-delete.** User selects one or many items and deletes them, with a preview of exactly what will be removed and an explicit confirmation step.
- **R4 — Never permanent.** No code path permanently deletes; everything moves to Trash and is recoverable. (Defining safety invariant.)
- **R5 — Junk finder.** App detects known-safe-to-clean categories (user caches, logs, Xcode DerivedData, old Downloads, leftover support files from removed apps) and reports reclaimable size per category.
- **R6 — Cleanup flow.** User reviews junk by category and reclaims it through the same Trash-only delete flow, with a running "space you'll get back" total.
- **R7 — Permission onboarding.** First run guides the user through granting Full Disk Access and degrades gracefully (clear messaging, partial scan) when it's absent.
- **R8 — Honest about non-reclaimable space.** The app distinguishes deletable files from space that deleting files can't free (APFS purgeable / local snapshots, iCloud-offloaded placeholders) and never implies otherwise.
- **R9 — Responsive scanning.** Scanning never blocks the UI, reports progress, and is cancellable.

---

## High-Level Technical Design

Layered: SwiftUI views → view models → three engine services (scan, junk, delete) → a `FileSystem` protocol that wraps `FileManager`. The protocol seam is what makes the dangerous logic (sizing, deletion) unit-testable against throwaway temp directories instead of the real disk.

```mermaid
flowchart TD
  UI["SwiftUI Views<br/>(Browser, Junk, Confirm, Onboarding)"] --> VM["View Models<br/>(Scan, Cleanup)"]
  VM --> SE["ScanEngine<br/>(async tree + sizes)"]
  VM --> JS["JunkScanner<br/>(allowlisted categories)"]
  VM --> DS["DeleteService<br/>(Trash-only)"]
  SE --> FS["FileSystem protocol"]
  JS --> FS
  DS --> FS
  FS --> FM[("FileManager / APFS")]
```

Primary flow — scan, review, reclaim:

```mermaid
sequenceDiagram
  actor User
  User->>UI: Pick folder / Scan
  UI->>SE: scan(url) on background actor
  SE-->>UI: progress + FileNode tree (streamed)
  User->>UI: Select items (or pick junk categories)
  UI->>DS: preview(selection)
  DS-->>UI: total reclaim + warnings (locked / non-reclaimable)
  User->>UI: Confirm
  UI->>DS: trash(selection)
  DS->>FM: trashItem(at:) per item
  DS-->>UI: result — moved to Trash, undoable
```

---

## Output Structure

```text
StorageManager/
├── StorageManager.xcodeproj/
├── StorageManager/
│   ├── App/
│   │   ├── StorageManagerApp.swift
│   │   └── ContentView.swift
│   ├── Engine/
│   │   ├── FileNode.swift
│   │   ├── ScanEngine.swift
│   │   ├── JunkScanner.swift
│   │   └── DeleteService.swift
│   ├── ViewModels/
│   │   ├── ScanViewModel.swift
│   │   └── CleanupViewModel.swift
│   ├── Views/
│   │   ├── StorageBrowserView.swift
│   │   ├── JunkCleanupView.swift
│   │   ├── DeleteConfirmationView.swift
│   │   └── OnboardingView.swift
│   ├── Support/
│   │   ├── FileSystem.swift
│   │   └── ByteFormatting.swift
│   ├── Resources/Assets.xcassets/
│   └── StorageManager.entitlements
├── StorageManagerTests/
│   ├── ScanEngineTests.swift
│   ├── JunkScannerTests.swift
│   └── DeleteServiceTests.swift
└── docs/plans/2026-06-14-001-feat-macos-storage-manager-plan.md
```

The tree is the expected shape, not a constraint — per-unit **Files** lists are authoritative.

---

## Key Technical Decisions

- **KTD1 — Non-sandboxed app + Full Disk Access.** Distributed personally, not via the App Store, so the app runs un-sandboxed and asks the user to grant Full Disk Access (System Settings → Privacy & Security). This is the only practical way to scan `~/Library`, other apps' data, and the whole home folder. *Alternative rejected:* App Sandbox + security-scoped bookmarks — far more friction and blind to most of what fills a disk. *Trade-off:* a one-time manual permission grant, which U7 onboards.
- **KTD2 — Deletion is Trash-only; `removeItem` is banned.** All deletion goes through `FileManager.trashItem(at:resultingItemURL:)`. The codebase contains no `removeItem`/POSIX `unlink` path on user files. This is how R4 (never permanent) becomes a structural guarantee, not a UI promise. A test asserts the service never calls a hard-delete primitive.
- **KTD3 — Allocated-size accounting via prefetched resource keys.** Sizing uses `URL.resourceValues(forKeys:)` with `.totalFileAllocatedSizeKey` (fallback `.fileAllocatedSizeKey`/`.fileSizeKey`), enumerated through `FileManager.enumerator` with those keys prefetched and `.skipsHiddenFiles` off. Folder sizes aggregate bottom-up. Hard-linked inodes are counted once per scan to avoid inflation.
- **KTD4 — Junk detection is allowlist-only.** JunkScanner only reports a curated set of known-safe locations and categories. It never heuristically flags unknown user files as "junk." Safety beats completeness; false positives here risk real data.
- **KTD5 — `FileSystem` protocol seam.** ScanEngine, JunkScanner, and DeleteService depend on a `FileSystem` protocol, not `FileManager` directly, so all three are unit-tested against temp directories with controlled fixtures. Concurrency via Swift `actor` for the engine; cancellation via structured `Task`.
- **KTD6 — Honest non-reclaimable accounting.** The app surfaces APFS purgeable space / local snapshots and iCloud-offloaded placeholders (dataless files, detected via `.isUbiquitousItemKey` / ubiquitous resource keys) as *visible but not freed-by-deletion*. Scanning must read allocated size **without** triggering downloads of offloaded files.

---

## Implementation Units

### U1. Project scaffold, entitlements, and FileSystem seam

- **Goal:** Buildable, runnable SwiftUI macOS app shell with the testable file-system abstraction in place.
- **Requirements:** Enables R1–R9 (foundation).
- **Dependencies:** none.
- **Files:** `StorageManager.xcodeproj`, `StorageManager/App/StorageManagerApp.swift`, `StorageManager/App/ContentView.swift`, `StorageManager/StorageManager.entitlements`, `StorageManager/Support/FileSystem.swift`, `StorageManager/Support/ByteFormatting.swift`, `StorageManagerTests/` (target setup).
- **Approach:** Xcode app target, deployment target current macOS, **App Sandbox OFF**, hardened-runtime as needed. Define `FileSystem` protocol (enumerate, resource values, trash, attributes) plus a `LiveFileSystem` (wraps `FileManager`) and a `FakeFileSystem` for tests. Add a human-readable byte formatter.
- **Patterns to follow:** standard SwiftUI `App` + `WindowGroup`; protocol-witness dependency injection.
- **Test scenarios:**
  - `ByteFormatting` renders bytes/KB/MB/GB/TB with expected rounding (e.g. 1536 → "1.5 KB"; 0 → "Zero KB").
  - `FakeFileSystem` returns seeded entries for enumerate/resource-value calls (fixture sanity).
  - `Test expectation: none -- app/entitlement scaffolding is non-behavioral` for the Xcode/entitlement config itself.
- **Verification:** app launches to an empty shell; test target runs green.

### U2. Async disk-scan engine

- **Goal:** Scan a directory into a `FileNode` tree with accurate on-disk sizes, off the main thread, cancellable, with progress.
- **Requirements:** R1, R2, R9.
- **Dependencies:** U1.
- **Files:** `StorageManager/Engine/FileNode.swift`, `StorageManager/Engine/ScanEngine.swift`, `StorageManager/ViewModels/ScanViewModel.swift`, `StorageManagerTests/ScanEngineTests.swift`.
- **Approach:** `ScanEngine` is an `actor`. Enumerate with prefetched resource keys (KTD3), build `FileNode` (url, name, isDirectory, allocatedSize, children), aggregate folder sizes bottom-up, dedupe hard-linked inodes, skip-and-record permission-denied subtrees instead of failing the whole scan. Emit progress (items scanned / bytes so far) and honor `Task` cancellation.
- **Execution note:** implement the sizing and aggregation logic test-first — it is the correctness core.
- **Patterns to follow:** `FileManager.enumerator(at:includingPropertiesForKeys:options:)`; structured-concurrency cancellation.
- **Test scenarios:**
  - Happy path: a fixture tree (nested folders + files) yields correct per-node and rolled-up folder sizes.
  - Allocated vs logical: a sparse/compressed fixture reports allocated size, not logical.
  - Hard links: two paths to one inode are counted once in the total.
  - Permission denied: an unreadable subdirectory is skipped and surfaced as a "couldn't read" node; the scan still completes.
  - Cancellation: cancelling mid-scan stops promptly and yields a partial tree without crashing.
  - Empty directory: returns a zero-size node, no error.
- **Verification:** scanning a known fixture matches hand-computed sizes; cancellation returns within a short bound.

### U3. Storage browser UI

- **Goal:** Let the user pick a root and explore the tree, sorted largest-first, with size bars and drill-down.
- **Requirements:** R1, R8, R9.
- **Dependencies:** U2.
- **Files:** `StorageManager/Views/StorageBrowserView.swift`, `StorageManager/ViewModels/ScanViewModel.swift` (extend).
- **Approach:** Root picker (`NSOpenPanel`) defaulting to home; hierarchical list/outline with per-row relative size bar, size label, item count; expandable folders. Show a volume summary header (capacity / used / available) and an **honest** callout for purgeable + iCloud-offloaded space (KTD6, R8). Progress + cancel control during scan.
- **Patterns to follow:** SwiftUI `List`/`OutlineGroup`/`Table`; `fileImporter` or `NSOpenPanel`.
- **Test scenarios:**
  - Sorting: view model orders children by allocated size descending; ties stable by name.
  - Drill-down: expanding a folder shows its children with correct sizes (view-model level).
  - Offloaded/purgeable: a fixture containing an offloaded placeholder renders the "not reclaimable by deleting" affordance.
  - Empty/edge: scanning an empty folder shows an empty-state, not a spinner forever.
- **Verification:** scanning home shows the largest folders on top and drills down correctly; purgeable/offloaded space is visibly distinguished.

### U4. Safe delete service (Trash-only)

- **Goal:** The safety core — move selected items to Trash with preview and confirmation; never permanent.
- **Requirements:** R3, R4.
- **Dependencies:** U1 (usable from U3 selection and U6 cleanup).
- **Files:** `StorageManager/Engine/DeleteService.swift`, `StorageManager/Views/DeleteConfirmationView.swift`, `StorageManagerTests/DeleteServiceTests.swift`.
- **Approach:** `DeleteService.preview(selection)` returns total reclaim, item count, and warnings (locked/SIP-protected/non-reclaimable). `DeleteService.trash(selection)` calls `FileManager.trashItem` per item (KTD2), collecting per-item success/failure without aborting the batch. No hard-delete primitive anywhere. Confirmation view shows exactly what will be trashed before the user commits.
- **Execution note:** test-first; this unit is where data loss would happen if it's wrong.
- **Patterns to follow:** `trashItem(at:resultingItemURL:)`; partial-batch result aggregation.
- **Test scenarios:**
  - Happy path: trashing a fixture file removes it from its location and reports it moved (against `FakeFileSystem`, assert `trash` called, not a delete).
  - **Invariant:** `DeleteService` never invokes a hard-delete/`removeItem` primitive (spy on `FileSystem`).
  - Multi-select: a batch of N items returns N results; one failure (e.g. locked file) doesn't stop the rest.
  - Preview accuracy: previewed total reclaim equals the summed allocated size of the selection.
  - Protected path: attempting a system/SIP path yields a clear failure, not a crash, and trashes nothing.
  - Empty selection: no-op, no error.
- **Verification:** selected items land in Trash and restore correctly; the spy test proves no permanent-delete path exists.

### U5. Junk scanner (allowlisted categories)

- **Goal:** Find known-safe-to-clean junk and report reclaimable size per category.
- **Requirements:** R5, R8.
- **Dependencies:** U2 (reuses sizing).
- **Files:** `StorageManager/Engine/JunkScanner.swift`, `StorageManagerTests/JunkScannerTests.swift`.
- **Approach:** Curated category allowlist (KTD4): user caches (`~/Library/Caches`), logs (`~/Library/Logs`), Xcode `DerivedData`, Downloads older than a threshold (default 30 days), and leftover `~/Library/Application Support` / container folders whose owning app is no longer installed. Each category yields items + summed reclaimable size + a short "why this is safe" note. Conservative by default; leftover-app detection must be high-confidence or it stays out.
- **Patterns to follow:** reuse `ScanEngine` sizing; date filter via `.contentModificationDateKey`.
- **Test scenarios:**
  - Caches/logs: fixture under a fake caches dir is categorized with correct size.
  - Downloads age filter: files older than the threshold are flagged; newer ones are not (boundary at exactly the threshold tested).
  - Leftover detection: support folder for an "installed" app is NOT flagged; for an "uninstalled" app IS flagged (app-presence injected via `FileSystem`).
  - Allowlist guard: a random user document path is never categorized as junk.
  - Empty category: a category with nothing to clean reports zero, not an error.
- **Verification:** junk view lists only allowlisted categories with believable sizes; no user documents appear.

### U6. Cleanup flow (junk → safe delete)

- **Goal:** Review junk by category and reclaim it through the U4 Trash-only flow with a running reclaim total.
- **Requirements:** R6, R3, R4.
- **Dependencies:** U4, U5.
- **Files:** `StorageManager/Views/JunkCleanupView.swift`, `StorageManager/ViewModels/CleanupViewModel.swift`.
- **Approach:** Category list with per-category checkboxes and sizes; selecting categories/items updates a live "space you'll get back" total; "Clean" routes the selection into `DeleteService.preview` → `DeleteConfirmationView` → `trash`. Same confirmation and Trash guarantees as manual deletion.
- **Test scenarios:**
  - Selection math: selecting two categories sums their reclaimable sizes for the live total.
  - Routing: confirming cleanup calls `DeleteService.trash` with exactly the selected items (no extras).
  - Partial failure: if some junk items fail to trash, the summary reports succeeded/failed counts accurately.
  - Deselect-all: zero selection disables the Clean action.
- **Verification:** selecting junk categories and confirming moves exactly those items to Trash and reports the reclaimed total.

### U7. First-run onboarding & Full Disk Access flow

- **Goal:** Get the user to a working, fully-permissioned state; degrade gracefully without permission.
- **Requirements:** R7.
- **Dependencies:** U1 (polished after U3 so onboarding can preview real value).
- **Files:** `StorageManager/Views/OnboardingView.swift`, `StorageManager/App/ContentView.swift` (gate first-run).
- **Approach:** Detect whether Full Disk Access is effectively granted (probe a known-protected read and catch the failure). If not, show a step-by-step screen with a button that deep-links to the Privacy & Security pane and explains the re-launch expectation. Without access, the app still runs and scans what it can, clearly labeling the limited view.
- **Test scenarios:**
  - Access detection: the probe reports "granted" vs "denied" correctly against `FakeFileSystem` success/permission-error.
  - Graceful degradation: with access denied, the app still renders a scan of accessible paths plus the "limited — grant Full Disk Access" banner.
  - `Test expectation: none -- deep-link button is OS-handoff with no in-app logic` (manual-verify only).
- **Verification:** fresh launch walks an un-permissioned user to a working state; denying access yields a usable, clearly-labeled partial app.

---

## Scope Boundaries

### Deferred to Follow-Up Work
- **Duplicate finder** (size-bucket → content-hash). A distinct, heavier subsystem; valuable but separable from the core see-and-clean loop.
- **Treemap / visual disk map.** The sortable drill-down browser (U3) delivers the "where did it go" value; a treemap is a polish upgrade.
- **Scheduled / background cleanup** and a menu-bar agent.
- **Reclaiming purgeable space** (e.g. thinning local APFS snapshots) — surfaced honestly (R8/KTD6) but acting on it is a separate, riskier capability.

### Non-goals (outside this product's identity)
- App Store distribution / sandboxed build.
- Cleaning *other users'* accounts or remote/network volumes.
- Any permanent (non-Trash) deletion. This is a permanent non-goal, by design.
- "Optimization" theater (memory cleaners, registry-style snake oil).

---

## Risks & Mitigations

- **Data loss (highest).** Mitigated structurally: Trash-only (KTD2), mandatory preview+confirm (U4), allowlist-only junk (KTD4), and a spy test proving no hard-delete path exists.
- **Misleading "used" space.** macOS purgeable space and iCloud-offloaded placeholders mean deleting files may not move the needle; R8/KTD6 make this explicit so the tool stays trustworthy.
- **Full Disk Access friction.** Without it, scans are blind to most of the disk; U7 onboards it and degrades gracefully.
- **Performance on large/full disks.** Background actor, streamed progress, cancellation (U2); avoid retaining the whole tree's metadata redundantly.
- **Triggering iCloud downloads while scanning.** Read allocated size and ubiquitous-item keys without opening offloaded files (KTD6).
- **Touching protected/system paths.** SIP and the sealed system volume will reject writes; DeleteService treats these as clean per-item failures, never crashes.

---

## Open Questions / Deferred to Implementation

- Exact "old Downloads" threshold and which junk categories ship on by default (start: caches, logs, DerivedData, Downloads >30d; leftover-app off until detection is proven).
- Leftover-app detection confidence rule (how to decide an app is "no longer installed") — settle against real `Application Support` data during U5.
- Whether the storage browser uses `Table`, `OutlineGroup`, or `List` — decide during U3 against real scan volumes for performance.
- Minimum macOS deployment target — confirm against the M4 Air's installed OS at U1.

---

## Sources & Research

Solo plan; no upstream brainstorm. External landscape and platform constraints incorporated from established macOS storage-tool prior art (DaisyDisk, GrandPerspective, OmniDiskSweeper for visualization; AppCleaner-style leftover detection) and Apple file-system APIs (`FileManager.trashItem`, `URL` allocated-size resource keys, Full Disk Access / TCC, APFS purgeable space, iCloud dataless files). No web-research agent was dispatched; if you want the junk-category allowlist and leftover-detection rules pinned to current documentation before building, say so and I'll run a focused pass.
