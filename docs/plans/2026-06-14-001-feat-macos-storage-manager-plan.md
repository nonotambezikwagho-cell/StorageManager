---
title: "feat: macOS Storage Manager — see and safely reclaim disk space"
type: feat
date: 2026-06-14
status: reviewed
depth: deep
deepened: 2026-06-14
origin: none (solo plan from direct request)
---

# feat: macOS Storage Manager — see and safely reclaim disk space

**Target repo:** StorageManager (greenfield — this repo). App working title: **StorageManager** (placeholder; rename freely).

> Reviewed 2026-06-14 via ce-doc-review (5 personas). Structural fixes from that pass are integrated: the Trash reclaim model (B1), Full Disk Access relaunch + signing coupling (B2/B3), tiered junk + protected-path denylist (H1), bounded scan memory (H3), and iCloud/purgeable detection (H4/M2). Remaining UI-design decisions are captured in Open Questions.

## Summary

A native macOS (SwiftUI) app for a MacBook M4 Air that solves "I'm out of space and deleting files is painful." It **shows** where storage went (biggest files and folders, accurate on-disk sizes) and **safely reclaims** space (find tiered, known-safe junk; move to Trash with preview and confirmation; then actually free the space through a guarded, explicit Trash-empty step). Safety is the defining constraint: the default destructive action is reversible (Trash), and the one irreversible action (emptying) is isolated, explicit, and per-selection — never silent or bulk.

The plan targets a working single-window app with a scan engine, storage browser, tiered junk finder, Trash-only delete flow, and a Trash-reclaim step. Duplicate detection, treemap visualization, and scheduled cleanup are deferred.

---

## Problem Frame

Freeing space on macOS today means manually hunting through Finder, guessing what is large, fearing what is safe to remove, and getting misled by "used" space that deleting files can't reclaim (APFS purgeable space, iCloud-offloaded placeholders, and — the subtle one — files moved to Trash but never emptied). The user wants one tool that makes the situation legible and lets them reclaim space without anxiety.

**Who it's for:** a single user on their own Mac (not App Store distribution).

**Core outcome:** open the app → understand what's eating the disk → reclaim space confidently, with a clear line between "staged for deletion (reversible)" and "actually freed (explicit, confirmed)".

---

## Requirements

- **R1 — Scan & visualize.** User picks a volume or folder; the app shows total size and per-item sizes, sorted largest-first, with drill-down.
- **R2 — Accurate sizing.** Sizes reflect on-disk footprint (allocated size); sparse, compressed, hard-linked, and APFS-cloned files are handled without double-counting.
- **R3 — Safe multi-delete.** User selects one or many items and deletes them, with a preview of exactly what will be removed and explicit confirmation.
- **R4 — Reversible by default.** The default delete moves to Trash; no code path performs silent or bulk permanent deletion.
- **R5 — Tiered junk finder.** App detects junk grouped by **risk tier** (regenerable build output → regenerable-with-cost → heuristic) and reports reclaimable size per category, defaulting risky tiers OFF.
- **R6 — Cleanup flow.** User reviews junk by category and stages it for deletion through the same Trash flow, with a running **"pending in Trash"** total (not a false "freed" claim).
- **R7 — Permission onboarding.** First run guides Full Disk Access, including the required **app relaunch**, and is honest when the partial (no-FDA) scan is not useful.
- **R8 — Honest accounting.** The app distinguishes deletable files from space that deleting files can't free: APFS purgeable/local snapshots, iCloud-offloaded placeholders, and **files already in Trash**.
- **R9 — Responsive scanning.** Scanning never blocks the UI, reports progress, is cancellable, and is bounded in memory on large/full disks.
- **R10 — Real reclaim, explicitly.** The app surfaces current Trash size as a first-class, one-action reclaim lever and provides a guarded, explicit "empty selected from Trash" step — the only path that permanently frees space.
- **R11 — Protected-path safety.** A hardcoded denylist of credential, system, and package-bundle paths is never presented as deletable nor accepted by the delete service, regardless of where it appears in the tree.

---

## High-Level Technical Design

Layered: SwiftUI views → view models → engine services (scan, junk, delete, trash) → a `FileSystem` protocol that wraps `FileManager`. The protocol seam makes the dangerous logic (sizing, deletion, denylist enforcement) unit-testable against throwaway temp directories.

```mermaid
flowchart TD
  UI["SwiftUI Views<br/>(Browser, Junk, Confirm, Trash, Onboarding)"] --> VM["View Models<br/>(Scan, Cleanup, Trash)"]
  VM --> SE["ScanEngine<br/>(bounded async tree + sizes)"]
  VM --> JS["JunkScanner<br/>(tiered + denylist)"]
  VM --> DS["DeleteService<br/>(Trash-only + guards)"]
  VM --> TS["TrashService<br/>(size + guarded empty)"]
  SE --> GD["PathGuard<br/>(denylist + package check)"]
  JS --> GD
  DS --> GD
  GD --> FS["FileSystem protocol"]
  TS --> FS
  FS --> FM[("FileManager / APFS")]
```

Primary flow — scan, stage, reclaim:

```mermaid
sequenceDiagram
  actor User
  User->>UI: Pick folder / Scan
  UI->>SE: scan(url) on background actor (bounded)
  SE->>GD: filter denylisted / package-internal paths
  SE-->>UI: progress + lightweight FileNode tree (streamed)
  User->>UI: Select items (or pick junk tiers)
  UI->>DS: preview(selection)
  DS->>GD: reject protected paths; flag clones/hard-links
  DS-->>UI: honest reclaim estimate + warnings
  User->>UI: Confirm
  UI->>DS: trash(selection)
  DS-->>UI: result — moved to Trash (pending, reversible)
  User->>UI: Reclaim → empty selected from Trash (guarded)
  UI->>TS: emptySelected(confirmed)
  TS-->>UI: space actually freed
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
│   │   ├── DeleteService.swift
│   │   ├── TrashService.swift
│   │   └── PathGuard.swift
│   ├── ViewModels/
│   │   ├── ScanViewModel.swift
│   │   ├── CleanupViewModel.swift
│   │   └── TrashViewModel.swift
│   ├── Views/
│   │   ├── StorageBrowserView.swift
│   │   ├── JunkCleanupView.swift
│   │   ├── DeleteConfirmationView.swift
│   │   ├── TrashReclaimView.swift
│   │   └── OnboardingView.swift
│   ├── Support/
│   │   ├── FileSystem.swift
│   │   └── ByteFormatting.swift
│   ├── Resources/Assets.xcassets/
│   └── StorageManager.entitlements
├── StorageManagerTests/
│   ├── ScanEngineTests.swift
│   ├── JunkScannerTests.swift
│   ├── DeleteServiceTests.swift
│   ├── TrashServiceTests.swift
│   └── PathGuardTests.swift
└── docs/plans/2026-06-14-001-feat-macos-storage-manager-plan.md
```

---

## Key Technical Decisions

- **KTD1 — Non-sandboxed app + Full Disk Access, with stable signing.** Distributed personally, not via the App Store, so the app runs un-sandboxed with Full Disk Access (the only practical way to see `~/Library`, other apps' data, and the whole home folder). **Critically, the FDA grant is keyed to the code-signing identity**: an ad-hoc or per-build-resigned binary loses FDA on every rebuild. Therefore the app requires a **stable signing identity** (Developer ID or a persistent self-signed cert) and **Hardened Runtime enabled unconditionally**; notarization is required before the binary ever leaves this machine. *Alternative rejected:* App Sandbox + bookmarks — blind to most of what fills a disk.
- **KTD2 — Deletion is Trash-only, enforced at build time.** All deletion goes through `FileManager.trashItem`. No `removeItem`/`unlink` on user files anywhere except the isolated `TrashService.emptySelected` path (KTD8). Enforcement is **structural, not just a spy test**: a build/lint gate (grep for `removeItem`/`unlink` across the target, allowlisting only `TrashService`) fails the build on violation. A unit spy test backs it up.
- **KTD3 — Bounded allocated-size accounting.** Sizing uses `URL.resourceValues` with `.totalFileAllocatedSizeKey` (fallbacks `.fileAllocatedSizeKey`/`.fileSizeKey`), enumerated via `FileManager.enumerator` with keys prefetched. To stay bounded on a multi-million-file disk: `FileNode` stores **paths as lightweight strings, not `URL`**; children are **lazily materialized on expand**; the UI surfaces **top-N per folder** with a "show more". Identity for hard-link/clone dedupe uses **`.fileResourceIdentifierKey`** (not raw inode); first-seen counts full size, later links/clones count zero.
- **KTD4 — Tiered, allowlist-only junk with explicit risk tiers.** JunkScanner reports only curated categories, split into tiers: **Tier 1 regenerable build output** (Xcode `DerivedData`) — always safe, default ON; **Tier 2 regenerable-with-cost** (`~/Library/Caches`, `~/Library/Logs`) — default ON but requires owning app **not running** and discloses re-download/re-index/logout cost; **Tier 3 heuristic** (old Downloads, leftover-app folders) — **default OFF**, explicit opt-in with warning. Each tier carries its own disclosure copy. No heuristic ever flags unknown user files.
- **KTD5 — `FileSystem` protocol seam, metadata-only by contract.** ScanEngine/JunkScanner/DeleteService depend on `FileSystem`, not `FileManager`, so they're testable against temp dirs. The protocol exposes **metadata and trash/enumerate only — never file-content reads**; any future content-reading feature (duplicate hashing) must route through `PathGuard` first. Concurrency via a Swift `actor`; cancellation via structured `Task`.
- **KTD6 — Honest non-reclaimable accounting, with real APIs.** Purgeable space = `volumeAvailableCapacityForImportantUsageKey` − `volumeAvailableCapacityKey`; local snapshots are surfaced (not acted on) via `tmutil listLocalSnapshots`. iCloud-offloaded files are detected via `.ubiquitousItemDownloadingStatusKey == .notDownloaded` (plus the dataless flag), **read by metadata only so enumeration never faults a download**. Non-iCloud File Provider placeholders (Dropbox/OneDrive) are noted as a separate, out-of-scope mechanism.
- **KTD7 — `PathGuard`: hardcoded denylist + package-bundle guard.** A single guard, consulted by scan, junk, and delete before any path is shown-as-deletable or trashed. **Denylist** (prefix match): `~/Library/Keychains`, `~/Library/Cookies`, `~/Library/Mail`, `~/Library/Calendars`, `~/Library/Reminders`, `~/Library/Group Containers`, `~/Library/Containers`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.config`, APFS snapshot/`.timemachine` paths, `/System`. **Package guard:** known bundle types (`.photoslibrary`, `.app`, `.framework`, `.plugin`, `.sparsebundle`, Mail) are indivisible — the service refuses to trash a strict internal descendant without the package root and warns when a selection is inside one.
- **KTD8 — Reclaim model: Trash stages, emptying frees.** Moving to Trash on a single-volume Mac frees nothing until emptied, so the app never claims "freed" for a trash action — it shows **"pending in Trash"**. Real reclamation happens only through `TrashService.emptySelected`: an explicit, isolated, per-selection, double-confirmed action (the sole permanent-delete path). The app also surfaces **current total Trash size** as a first-class reclaim lever on the main view.

---

## Implementation Units

### U1. Project scaffold, signing, entitlements, and the guarded FileSystem seam

- **Goal:** Buildable, properly-signed SwiftUI macOS app shell with the testable file-system abstraction and the build-time delete gate.
- **Requirements:** foundation for all; R4, R11.
- **Dependencies:** none.
- **Files:** `StorageManager.xcodeproj`, `StorageManager/App/StorageManagerApp.swift`, `StorageManager/App/ContentView.swift`, `StorageManager/StorageManager.entitlements`, `StorageManager/Support/FileSystem.swift`, `StorageManager/Support/ByteFormatting.swift`, `StorageManager/Engine/PathGuard.swift`, `StorageManagerTests/PathGuardTests.swift`.
- **Approach:** App target, App Sandbox OFF, **Hardened Runtime ON, stable signing identity** (KTD1). Define `FileSystem` protocol (enumerate, resource values, trash, attributes — **no content read**, KTD5) with `LiveFileSystem` + `FakeFileSystem`. Implement `PathGuard` (denylist + package check, KTD7). Add the **build-phase lint gate** banning `removeItem`/`unlink` outside `TrashService` (KTD2).
- **Test scenarios:**
  - `PathGuard` rejects each denylisted prefix (`~/Library/Keychains`, `~/.ssh`, `.timemachine`, etc.) and a descendant of each.
  - `PathGuard` flags a strict descendant of a `.photoslibrary`/`.app` as package-internal.
  - `PathGuard` allows an ordinary user path.
  - `ByteFormatting` renders bytes→TB with expected rounding; 0 → "Zero KB".
  - `Test expectation: none -- Xcode/entitlement/signing config is non-behavioral` (verify via build).
- **Verification:** signed app launches; lint gate fails a build containing a stray `removeItem`; test target green.

### U2. Bounded async disk-scan engine

- **Goal:** Scan into a memory-bounded `FileNode` tree with accurate on-disk sizes, off-main, cancellable, with progress; never fault iCloud downloads.
- **Requirements:** R1, R2, R8, R9.
- **Dependencies:** U1.
- **Files:** `StorageManager/Engine/FileNode.swift`, `StorageManager/Engine/ScanEngine.swift`, `StorageManager/ViewModels/ScanViewModel.swift`, `StorageManagerTests/ScanEngineTests.swift`.
- **Approach:** `actor` engine; enumerate with prefetched keys; lightweight string-path nodes; lazy children; aggregate sizes bottom-up; dedupe via `.fileResourceIdentifierKey` (KTD3); detect iCloud dataless via `.ubiquitousItemDownloadingStatusKey` metadata-only (KTD6); route every path through `PathGuard`; skip-and-record permission/TCC-denied subtrees (including empty-result TCC denials) as "couldn't read" nodes; honor cancellation.
- **Execution note:** implement sizing, dedupe, and aggregation test-first — the correctness core.
- **Test scenarios:**
  - Happy path: fixture tree yields correct per-node and rolled-up sizes.
  - Allocated vs logical on a sparse/compressed fixture.
  - Hard-link/clone: two paths to one resource identifier counted once; rollup is non-additive and correct.
  - iCloud dataless fixture: reported as not-downloaded **and** enumeration does not change its download status.
  - Permission/TCC denied subtree (error AND empty-result variants): skipped, surfaced, scan completes.
  - Cancellation mid-scan returns a partial tree without crashing.
- **Verification:** fixture sizes match hand-computed; memory stays bounded on a synthetic wide/deep tree; offloaded fixtures never download.

### U3. Storage browser UI

- **Goal:** Explore the tree largest-first with drill-down and honest size accounting; surface Trash size as a reclaim lever.
- **Requirements:** R1, R8, R9, R10.
- **Dependencies:** U2, U7-shell.
- **Files:** `StorageManager/Views/StorageBrowserView.swift`, `StorageManager/ViewModels/ScanViewModel.swift` (extend).
- **Approach:** Root picker (`NSOpenPanel`, default home); hierarchical list with per-row size bar + label, top-N + "show more"; volume summary header showing capacity/used/available, **purgeable** (capacity delta, KTD6), iCloud-offloaded (distinct row treatment), and **current Trash size** with a "Reclaim" affordance into U8. In-progress, empty (pre-scan / no-results), and cancelled-partial states are first-class (see Open Questions for exact copy).
- **Test scenarios:**
  - Sorting: children ordered by allocated size desc, stable on ties.
  - Drill-down (view-model) shows correct child sizes; lazy expand requests children once.
  - Offloaded/purgeable: fixture renders the "not reclaimable by deleting" affordance; purgeable computed from the capacity delta.
  - Empty/edge: empty folder shows empty-state, not an infinite spinner.
- **Verification:** scanning home shows largest folders on top; purgeable, iCloud, and Trash space are visibly distinguished from deletable files.

### U4. Safe delete service (Trash-only) + guards

- **Goal:** The safety core — move selections to Trash with preview, guards, and honest reclaim estimates; never permanent.
- **Requirements:** R3, R4, R11.
- **Dependencies:** U1.
- **Files:** `StorageManager/Engine/DeleteService.swift`, `StorageManager/Views/DeleteConfirmationView.swift`, `StorageManagerTests/DeleteServiceTests.swift`.
- **Approach:** `preview(selection)` returns count, **honest reclaim estimate** (subtracting hard-link/clone siblings not in the selection — KTD3), and warnings (denylisted, package-internal, locked, non-reclaimable). It routes every path through `PathGuard` and **rejects protected paths before the confirmation dialog**. `trash(selection)` calls `FileManager.trashItem` per item (KTD2), aggregating per-item success/failure without aborting; on a full disk a trash failure returns a clear "couldn't move — disk full" result. No hard-delete primitive here.
- **Execution note:** test-first; data loss would happen here if wrong.
- **Test scenarios:**
  - Happy path: trashing a fixture calls `trash`, not a delete (spy).
  - **Invariant:** never invokes `removeItem`/`unlink` (spy) — complements the build gate.
  - `PathGuard` rejection: a denylisted or package-internal path is refused in preview, never reaches `trash`.
  - Multi-select: N items → N results; one locked failure doesn't stop the rest; full-disk failure surfaces clearly.
  - Reclaim honesty: selection containing one of two hard-links reports ~0 reclaim for that inode.
  - Empty selection: no-op.
- **Verification:** selected items land in Trash and restore; protected paths cannot be trashed; reclaim estimate matches actual freed-on-empty for the linked-file case.

### U5. Tiered junk scanner

- **Goal:** Find junk grouped by risk tier with honest per-tier disclosure; risky tiers default OFF.
- **Requirements:** R5, R8, R11.
- **Dependencies:** U2.
- **Files:** `StorageManager/Engine/JunkScanner.swift`, `StorageManagerTests/JunkScannerTests.swift`.
- **Approach:** Tiers per KTD4. Tier 2 caches require the owning app **not running** (Launch Services / running-apps check) before a cache subfolder is offered, and carry logout/re-download disclosure. Tier 3 Downloads uses **date-added (`.addedToDirectoryDateKey`)**, not content-mod date, and is default OFF. Leftover-app detection in v1 is restricted to **bundle-ID-named `~/Library/Containers`/`Group Containers`** checked via `NSWorkspace.urlForApplication(withBundleIdentifier:)`; **name-based `Application Support` matching is excluded from v1**. Every candidate passes `PathGuard` first.
- **Test scenarios:**
  - Tier 1 DerivedData fixture categorized with correct size, default ON.
  - Tier 2 cache: offered only when owning app not running; running-app fixture suppresses it; disclosure text present.
  - Tier 3 Downloads: date-added boundary tested; category default OFF.
  - Leftover: bundle-ID container for an absent app flagged; present app not flagged; name-based Application Support never flagged in v1.
  - Denylist/allowlist guard: keychain/cookie/ssh paths and arbitrary user docs never categorized.
- **Verification:** junk view shows tiers with correct defaults and disclosures; no protected or unknown user data appears.

### U6. Cleanup flow (junk → staged in Trash)

- **Goal:** Review junk by tier and stage it via the U4 flow, with an honest "pending in Trash" total.
- **Requirements:** R6, R3, R4.
- **Dependencies:** U4, U5.
- **Files:** `StorageManager/Views/JunkCleanupView.swift`, `StorageManager/ViewModels/CleanupViewModel.swift`.
- **Approach:** Tiered category list with per-category selection, sizes, and disclosure; live **"pending in Trash"** total (never "freed"); "Clean" routes selection → `DeleteService.preview` → `DeleteConfirmationView` → `trash`, then points the user to U8 to actually reclaim. Partial-failure summary surfaced (placement in Open Questions).
- **Test scenarios:**
  - Selection math sums selected tiers into the pending total.
  - Routing: confirming calls `trash` with exactly the selected items.
  - Partial failure reports accurate succeeded/failed counts.
  - Deselect-all disables Clean.
- **Verification:** selecting tiers and confirming stages exactly those items in Trash and reports the pending total; the user is guided to reclaim.

### U7. Full Disk Access onboarding with relaunch + honest degraded mode

- **Goal:** Get the user to a fully-permissioned, working state; be honest when no-FDA mode isn't useful.
- **Requirements:** R7.
- **Dependencies:** U1.
- **Files:** `StorageManager/Views/OnboardingView.swift`, `StorageManager/App/ContentView.swift` (first-run gate).
- **Approach:** Detect FDA by probing a **canonically TCC-gated path** (attempt to read `~/Library/Application Support/com.apple.TCC/TCC.db`): permission-error → denied, success → granted; distinguish denied from empty-but-allowed (KTD6/M3). Onboarding deep-links to the Privacy pane **best-effort only** (cannot auto-add the app) and provides an explicit **"Quit & Reopen"** step, since FDA takes effect only after relaunch (B2); re-probe only after relaunch. Degraded mode: the plan **decides** (see Open Questions) between hard-gating on FDA vs. a partial scan only if that subset is demonstrably non-trivial; a persistent "Grant Full Disk Access" banner remains available without re-launching the onboarding.
- **Test scenarios:**
  - Probe: TCC.db read throws permission error → "denied"; success → "granted"; empty-but-allowed not misread as denied.
  - Relaunch flow: after a simulated grant, state updates only post-relaunch, not live.
  - Degraded mode: denied state renders the limited view with a persistent grant affordance; the limited-scan-usefulness assertion holds (non-trivial or hard-gated).
  - `Test expectation: no test for the OS deep-link handoff itself; access-detection and degradation tests above are in scope.`
- **Verification:** a fresh, un-permissioned user reaches a working state via grant + relaunch; denial yields a clearly-labeled, non-dead-end experience.

### U8. Trash reclaim (the only permanent-free path)

- **Goal:** Turn "pending in Trash" into actually-freed space through a guarded, explicit step; surface current Trash size.
- **Requirements:** R10, R8.
- **Dependencies:** U1, U4.
- **Files:** `StorageManager/Engine/TrashService.swift`, `StorageManager/Views/TrashReclaimView.swift`, `StorageManager/ViewModels/TrashViewModel.swift`, `StorageManagerTests/TrashServiceTests.swift`.
- **Approach:** `TrashService` lists `~/.Trash` contents with sizes and computes total Trash size (shown in U3). `emptySelected(items)` is the **sole** permanent-delete path (the build gate allowlists only this file), gated behind a distinct, explicit double-confirmation that names exactly what will be permanently removed and that it is irreversible. No "empty all" one-click without per-selection review.
- **Execution note:** test-first; this is the irreversible action.
- **Test scenarios:**
  - Trash listing reports items with correct sizes; total matches U3's figure.
  - `emptySelected` permanently removes exactly the confirmed items and frees their space (against `FakeFileSystem`).
  - Guard: emptying requires explicit confirmation; an unconfirmed call is a no-op.
  - Empty selection / empty Trash: no-op, clear state.
- **Verification:** emptying selected Trash items actually reduces used space; nothing is removed without explicit per-selection confirmation.

---

## Scope Boundaries

### Deferred to Follow-Up Work
- **Duplicate finder** (size-bucket → content-hash). Requires content reads — must route through `PathGuard` and respect KTD5's metadata-only default; explicitly a separate subsystem.
- **Treemap / visual disk map** — the sortable browser delivers the core "where did it go" value.
- **Scheduled / background cleanup**, menu-bar agent.
- **Acting on purgeable space** (thinning APFS snapshots) — surfaced honestly (R8/KTD6); acting on it is separate and riskier.

### Non-goals (outside this product's identity)
- App Store distribution / sandboxed build.
- Cleaning other users' accounts or remote/network volumes.
- **Silent or bulk permanent deletion.** Permanent deletion exists only as the isolated, per-selection, double-confirmed `TrashService.emptySelected` path (KTD8) — never automatic, never one-click-all.
- "Optimization" theater (memory cleaners, snake oil).

---

## Risks & Mitigations

- **Data loss (highest).** Structural: Trash-only by default (KTD2 + build gate), `PathGuard` denylist/package guard (KTD7), tiered junk with risky tiers default-OFF (KTD4), the only permanent path isolated and double-confirmed (KTD8), reclaim-estimate honesty for links/clones.
- **"Reclaim" that doesn't reclaim.** KTD8 reframes trash as "pending" and provides the explicit empty step + Trash-size lever, so the app never claims space freed that isn't.
- **Lost FDA on rebuild.** Stable signing identity + Hardened Runtime (KTD1); document that re-signing re-requires FDA.
- **FDA never takes effect.** Relaunch flow in U7; probe a truly-gated path.
- **Memory/perf on full disks.** Lightweight nodes, lazy children, top-N (KTD3).
- **Triggering iCloud downloads.** Metadata-only reads; test asserts no status change (KTD6/U2).
- **Trashing protected/system/package paths.** `PathGuard` refuses before confirmation (KTD7).

---

## Open Questions / Deferred to Implementation

**UI design decisions (from design review — resolve during U3/U4/U6/U7, ideally with a quick mock):**
- **Navigation model** between Browser, Junk, and Trash views — sidebar vs. toolbar segments vs. tabs; and the "recommended starting point" for a novice on cold open.
- **Cold-open / first-launch decision tree:** what the app shows on first open, after a grant+relaunch, and on subsequent launches (auto-scan home? remember last folder?).
- **`DeleteConfirmationView` content:** file list vs. category summary for large selections; button labels ("Move to Trash" vs "Delete"); where warnings surface; whether it's editable.
- **Post-delete summary placement** (sheet/banner/toast), partial-failure copy, the **undo affordance**, and whether the tree auto-refreshes.
- **Non-reclaimable affordance:** exact placement/copy for purgeable + iCloud rows; how a ~0-byte offloaded row reads to a novice.
- **Multi-select model:** checkbox column vs. modifier-click; folder-selects-children behavior; mixed-depth selection display.
- **Degraded (no-FDA) decision:** confirm what is actually scannable without FDA; if near-empty, hard-gate instead of a partial mode.

**Technical:**
- Exact Tier-2 cache disclosure copy and the running-app check mechanism.
- Tier-3 default thresholds (Downloads date-added window) — kept OFF by default regardless.
- Minimum macOS deployment target — confirm against the M4 Air's installed OS at U1.
- Browser control choice (`Table`/`OutlineGroup`/`List`) decided against real scan volumes with the top-N strategy.

---

## Sources & Research

Solo plan; no upstream brainstorm. Landscape and platform constraints incorporated from established macOS storage-tool prior art (DaisyDisk, GrandPerspective, OmniDiskSweeper for visualization; AppCleaner for leftover detection) and Apple file-system APIs (`FileManager.trashItem`, allocated-size and ubiquitous resource keys, `.fileResourceIdentifierKey`, Full Disk Access/TCC, `tmutil` snapshots, volume-capacity keys for purgeable). **Build-vs-buy note:** the case for building rather than assembling DaisyDisk + AppCleaner + Finder's Storage pane is learning/control and the specific Trash-only-by-default + explicit-reclaim safety model this plan commits to (KTD8) — which no single existing tool packages the same way. No web-research agent was dispatched; if you want the Tier-2/Tier-3 junk rules and TCC probe path pinned to current Apple documentation before building, say so and I'll run a focused pass.
