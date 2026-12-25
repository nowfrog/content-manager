# Phase 3 — Import, Export and Migration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The user can import their whole real catalog (converted once from the old apps' backups) from a `.zip`, export the catalog to the same `.zip` format, and see anything that did not convert cleanly in Settings › Issues.

**Architecture:** A versioned `catalog.json` + `covers/` zip is the single interchange format. A pure decoding/validation layer (`CatalogArchive`) turns a zip into an `ImportPlan`; an `@MainActor` importer applies it to SwiftData in one save, normalizing every cover through `CoverStore`; an exporter writes the reverse. The one-time conversion of the old backups is a stdlib-only Python tool in `tools/migration/`, tested with synthetic fixtures; it runs only on the developer PC and its output never enters the repo.

**Tech Stack:** Swift 6, SwiftUI, SwiftData (schema V2 + lightweight migration), ZIPFoundation (SPM), ImageIO; Python 3 stdlib (`sqlite3`, `csv`, `json`, `zipfile`, `urllib`) for the tool.

**Spec:** `docs/superpowers/specs/2026-12-12-content-manager-design.md` — sections 5.7 (issues), 5.8 (import/export), 5.9 (migration).

## Global Constraints

- App text is **English only**. Years only — never month or day — anywhere in the UI.
- iOS deployment target 26.0; Swift 6 strict concurrency; tests in Swift Testing (unit) and XCTest (UI); CI on the `xcode-27` runner is the only test runner.
- The public repo **never** contains backups, the converted catalog, personal covers, API keys, or personal names. Tool tests use synthetic fixtures generated inside the test. The tool reads API tokens only from a file path passed on the command line and never prints them.
- Nothing is ever mapped by guess: an unknown source value fails the conversion loudly; an uncertain online match becomes an Issue ("Unmatched"), never a link.
- Imports never overwrite anything silently: Replace asks first; Merge skips duplicates and reports how many.
- Errors are never silent: every failed or partial import/export shows a message and, for per-item problems, an Issue.
- `catalog.json` format: `"format": "content-manager-catalog"`, `"version": 1`. Dates are ISO 8601 UTC with whole seconds (`2026-12-25T10:00:00Z`).
- Cover entries live at `covers/<item-id>.<ext>`; on import every cover is re-encoded by `CoverStore` (JPEG, max 1000 px, plus thumbnail) whatever its source format (JPEG, PNG, HEIC, WebP).

## Review Focus

1. A zip that is not ours (random zip, a zip without `catalog.json`, a `catalog.json` with `"version": 2`, a truncated file) → a clear message, nothing changes in the catalog.
2. Entry names with `../`, absolute paths or a cover path that does not belong to its item → ignored with an Issue; no file is ever written outside the Covers directory.
3. Replace import failing half-way (bad cover bytes, save error) → the old catalog and its covers are untouched, staged cover files are deleted.
4. Merge import of the same zip twice → second run adds 0 items and says "N duplicates skipped".
5. Export → Import (Replace) round trip keeps every field, status, year/TBA, dateAdded order and cover of every item.

---

### Task 1: Schema V2, issues store, CoverStore hardening

**Files:**
- Create: `App/Sources/Catalog/Model/CatalogSchemaV2.swift`, `App/Sources/Catalog/Model/CatalogIssue.swift`
- Modify: `App/Sources/Catalog/Model/CatalogSchemaV1.swift` (keep V1 frozen; move the `CatalogItem` typealias and the migration plan to V2), `App/Sources/Catalog/Model/CatalogStore.swift`, `App/Sources/Catalog/Covers/CoverStore.swift`, `App/Sources/Catalog/Covers/CoverImage.swift`
- Test: `Tests/Unit/CatalogMigrationTests.swift`, `Tests/Unit/CoverStoreTests.swift`

**Interfaces:**
- Produces: `CatalogSchemaV2` (version 2.0.0) with models `[CatalogItem, CatalogIssue]`. `CatalogItem` gains, all optional/defaulted: `tmdbID: Int?`, `imdbID: String?`, `tvmazeID: Int?`, `igdbID: Int?`, `isbn: String?`, `tvNextEpisode: String?` (`"S01E18"` form), `tvAllAiredWatched: Bool = false`. Every V1 property, accessor and `init(section:title:)` stays identical.
- `@Model final class CatalogIssue { id: UUID; kind: String; title: String; detail: String; createdAt: Date }` with `init(kind:title:detail:)`. `kind` values used in this phase: `"import"`, `"unmatched"`.
- `CatalogMigrationPlan.schemas = [V1, V2]`, one `.lightweight(fromVersion: V1, toVersion: V2)` stage.
- `CoverStore.url(for:thumbnail:)` and `delete(fileName:)` accept only names matching `^[A-F0-9-]{36}\.jpg$` (case-insensitive); anything else → `CoverError.invalidName` (delete) / `nil` (url — change the return type to `URL?` and update callers). `delete` removes the thumbnail even if the main file is missing, and throws only after trying both.
- `CoverStore.save(imageData:)` logs (`Logger`, subsystem = bundle id, category `"covers"`) write failures before throwing.
- `CoverImage`'s `NSCache` gets `totalCostLimit = 64 MB`, cost = decoded byte size.

- [ ] **Step 1:** Failing tests: a V1 store on disk with two items opens through `CatalogStore.makeContainer(inMemory: false, url:)` and both items survive with all new fields `nil`/`false`; `CatalogIssue` insert + fetch; `url(for: "../x.jpg", thumbnail: false) == nil`; `delete(fileName: "../x.jpg")` throws `invalidName`; delete with only the thumbnail present removes it.
- [ ] **Step 2:** Run CI (push the branch) — expected FAIL on the new tests.
- [ ] **Step 3:** Implement as in Interfaces. The V1 file keeps its own nested `CatalogItem` class untouched so the migration has a real source model.
- [ ] **Step 4:** CI green; existing 68 unit + 25 UI tests still pass.
- [ ] **Step 5:** Commit `feat: schema v2 with external ids and issues; safer cover names`.

### Task 2: Catalog archive format and validation (pure)

**Files:**
- Modify: `project.yml` (SPM package `ZIPFoundation`, `from: 0.9.19`, linked to the app target)
- Create: `App/Sources/Transfer/CatalogArchive.swift` (Codable DTOs), `App/Sources/Transfer/ImportPlan.swift`, `App/Sources/Transfer/ArchiveReader.swift`
- Test: `Tests/Unit/CatalogArchiveTests.swift`, `Tests/Unit/ArchiveReaderTests.swift`

**Interfaces:**
- `struct CatalogArchive: Codable { format: String; version: Int; exportedAt: Date; items: [ArchivedItem]; issues: [ArchivedIssue] }` (`issues` defaults to `[]` when absent).
- `struct ArchivedItem: Codable` keys, exactly: `id` (UUID string), `section` (`CatalogSection.rawValue`), `title`, `year` (Int, the string `"TBA"`, or null), `status` (`ItemStatus.rawValue`), `notes`, `dateAdded`, `cover` (`"covers/<id>.<ext>"` or null), `authors`, `series`, `volume`, `language`, `directors`, `actors`, `platform`, `region` (`"pal"|"ntsc"|"japan"` or null), `externalIDs` `{tmdb, imdb, tvmaze, igdb, isbn}` (each optional), `tv` `{nextEpisode: String?, allAiredWatched: Bool}` (optional). Missing optional keys decode to defaults.
- `struct ArchivedIssue: Codable { kind: String; title: String; detail: String }`.
- `enum ArchiveError: LocalizedError` with exact messages: `.notAnArchive` "This isn't a Content Manager export.", `.newerVersion` "This file was made by a newer version of Content Manager.", `.unreadable` "Couldn't read this file.".
- `struct ArchiveReader { init(url: URL) throws; func catalog() throws -> CatalogArchive; func coverData(at path: String) throws -> Data }` — `catalog.json` max 50 MB; a cover entry max 30 MB; any path that is absolute, contains `..`, or is not exactly `covers/<that item's id>.<ext>` is rejected.
- `struct ImportPlan { items: [PlannedItem]; issues: [ArchivedIssue] }` built by `static func make(from: CatalogArchive) -> ImportPlan`: titles/notes/fields normalized with the editor's rules (`ItemDraft` whitespace normalization; empty title → item skipped + issue "Skipped an item with no title"); unknown section → skipped + issue; unknown status → section's `defaultStatus` + issue "Unknown status '<raw>' for '<title>' — set to <Status>."; region on a non-game ignored; duplicate ids inside the file → later one skipped + issue.

- [ ] **Step 1:** Failing tests: decode a minimal v1 JSON; `"version": 2` → `newerVersion`; missing `format` → `notAnArchive`; `year: "TBA"` → `.tba`; each normalization/issue rule above; reader rejects `../covers/x.jpg`, `/covers/x.jpg`, and `covers/<other-id>.jpg`; a zip with no `catalog.json` → `notAnArchive`. Test zips are built in the test with ZIPFoundation.
- [ ] **Step 2:** CI — FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** CI green.
- [ ] **Step 5:** Commit `feat: catalog archive format and import plan`.

### Task 3: Importer and Settings › Import

**Files:**
- Create: `App/Sources/Transfer/CatalogImporter.swift`, `App/Sources/Settings/ImportView.swift`
- Modify: `App/Sources/Settings/SettingsView.swift`, `project.yml` (`INFOPLIST_KEY_UIFileSharingEnabled: YES`, `INFOPLIST_KEY_LSSupportsOpeningDocumentsInPlace: YES`)
- Test: `Tests/Unit/CatalogImporterTests.swift`, `Tests/UI/ImportUITests.swift`

**Interfaces:**
- `enum ImportMode { case replace, merge }`.
- `struct ImportSummary: Equatable { added: Int; duplicatesSkipped: Int; skipped: Int; coversAdded: Int; issues: Int }`.
- `@MainActor final class CatalogImporter { init(context: ModelContext, coverStore: CoverStore); func run(_ reader: ArchiveReader, mode: ImportMode, progress: @escaping @MainActor (Double) -> Void) async throws -> ImportSummary }`.
- Duplicate (merge): same `id`, or same section + title compared case-, diacritic- and whitespace-insensitively + same year + (videogames) same platform.
- Order of work: build plan → encode covers off the main actor (detached task per cover, sequential, `CoverStore.save`) collecting new file names → on any thrown error delete every new file and rethrow → (replace) delete all existing `CatalogItem`s → insert planned items and `CatalogIssue`s (archive issues + plan issues + per-cover "Couldn't use the cover of '<title>'.") → one `context.save()` → (replace) delete old cover files. A save failure rolls back and deletes the new files. A cover that is not an image is an issue, not a failure.
- `dateAdded` is taken from the file; nothing is re-stamped.
- `ImportView`: Settings row "Import" (`settings.import`) → `fileImporter` for `.zip` → confirmation dialog "Replace Catalog" (destructive, text "This deletes every item now in the catalog and replaces it with the file's contents.") / "Merge" / Cancel → progress view with percentage → result alert "Imported <added> items" with lines "<duplicatesSkipped> duplicates skipped", "<issues> issues — see Settings › Issues" (lines with 0 omitted). Errors show the `ArchiveError` message.
- DEBUG launch argument `-uiTestingImportFixture` makes the importer use a synthetic zip generated at launch (3 items, one cover) instead of the file picker, for the UI test.

- [ ] **Step 1:** Failing unit tests for Review Focus 1, 3, 4 (replace failure keeps old catalog + covers; double merge adds 0 and reports duplicates), unknown-status issue lands in `CatalogIssue`, HEIC/PNG cover is re-encoded to JPEG; UI test imports the fixture with Merge and sees the summary and the items in their sections.
- [ ] **Step 2:** CI — FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** CI green; screenshots `07-Import-Choice`, `07b-Import-Result`.
- [ ] **Step 5:** Commit `feat: import catalog from zip (replace or merge)`.

### Task 4: Exporter and Settings › Export

**Files:**
- Create: `App/Sources/Transfer/CatalogExporter.swift`, `App/Sources/Settings/ExportView.swift`
- Modify: `App/Sources/Settings/SettingsView.swift`
- Test: `Tests/Unit/CatalogExporterTests.swift`, `Tests/UI/ExportUITests.swift`

**Interfaces:**
- `@MainActor struct CatalogExporter { func export(context: ModelContext, coverStore: CoverStore, to directory: URL) async throws -> URL }` writes `ContentManager-<yyyy-MM-dd>.zip` (in `Documents/Exports/`, visible in Files) with `catalog.json` (pretty-printed, sorted keys, items in `dateAdded` order) and `covers/<id>.jpg` (full-size cover, not the thumbnail). Open `CatalogIssue`s are not exported.
- `ExportView`: Settings row "Export" (`settings.export`) → progress → `ShareLink` sheet for the file; failure alert "Couldn't export the catalog.".

- [ ] **Step 1:** Failing tests: Review Focus 5 round trip (export → `ArchiveReader` → Replace import into a fresh container: every field, status, year/TBA, dateAdded and cover byte presence equal); an item whose cover file is missing exports with `cover: null` and an export still succeeds; UI test taps Export and sees the share sheet.
- [ ] **Step 2:** CI — FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** CI green; screenshot `08-Export-Share`.
- [ ] **Step 5:** Commit `feat: export catalog to zip`.

### Task 5: Settings › Issues

**Files:**
- Create: `App/Sources/Settings/IssuesView.swift`
- Modify: `App/Sources/Settings/SettingsView.swift`
- Test: `Tests/UI/IssuesUITests.swift`

**Interfaces:**
- Settings row "Issues" with the open count as trailing badge (`settings.issues`), shown always (count 0 → "None").
- `IssuesView`: list newest first, each row title + detail (no dates), swipe action "Dismiss" deletes it, toolbar "Clear All" with confirmation "Dismiss all issues?". Empty state "No Issues".
- DEBUG `-uiTestingSeedIssues` seeds 2 issues in the in-memory store.

- [ ] **Step 1:** Failing UI test: seeded issues listed, swipe-dismiss removes one, Clear All empties the list.
- [ ] **Step 2:** CI — FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** CI green; screenshot `09-Issues`.
- [ ] **Step 5:** Commit `feat: issues list in settings`.

### Task 6: Migration tool

**Files:**
- Create: `tools/migration/convert.py`, `tools/migration/README.md` (English, no personal data: how to run it)
- Test: `Tests/Tools/test_convert.py`

**Interfaces:**
- `python3 tools/migration/convert.py --backups DIR --out ZIP [--tmdb-token-file PATH] [--offline]`. Reads in `DIR`: `BOOKBUDDY_*.backup`, `MOVIEBUDDY_*.backup`, `INVENTORY_*/games.csv` (+ cover files beside it), `TVFROG_*.json`. Writes a `catalog.json` v1 zip as above. Prints a report: per source and per status counts before and after, covers written, unmatched list. Exit 1 on any unknown source value, listing every one.
- Item ids are `uuid5(NAMESPACE_URL, "<source>:<source unique id>")` so a re-run produces the same ids (merge stays idempotent).
- **BookBuddy (Core Data SQLite):** `ZBOOK` rows. Section from `ZCATEGORY.ZNAME` (`Books`/`Comics`/`Mangas`). `ZSTATUS` 1 → `read`, 0 → `unread`. Title `ZTITLE`; year `ZPUBLISHYEAR` (0/null → null); authors: `ZAUTHOR.ZDISPLAYNAME` via `ZAUTHORINFO`, then additional authors via `Z_2ADDITIONALAUTHORBOOKS (Z_2ADDITIONALAUTHORS → ZAUTHOR, Z_3ADDITIONALAUTHORBOOKS → ZBOOK)`; series `ZSERIESNAME`; volume `ZSERIESVOLUME` (`3.0` → `"3"`, `3.5` → `"3.5"`); language `ZLANGUAGE`; notes `ZNOTES`; isbn `ZISBN`; dateAdded `ZADDEDDATE` (Core Data seconds since 2001-01-01 UTC); cover blob `ZIMAGE.ZIMAGE` via `ZBOOK.ZIMAGE`.
- **MovieBuddy:** `ZMOVIE` rows. Section by `ZCONTENTTYPE` (0 → `movies`, 1 → `tvShows`). `ZLOANEDTO == "Watching"` → `watching`; else `ZSTATUS` 1 → `watched`, 0 → `didntWatch`; any other non-empty `ZLOANEDTO` → unknown value. Year: movies `ZRELEASEYEAR`, TV `ZTVSHOWFIRSTAIRYEAR`. Directors via `Z_8MOVIES (Z_8DIRECTORS1 → ZDIRECTOR, Z_14MOVIES3 → ZMOVIE)`; actors `ZSINGLECAST → ZACTOR.ZNAME` ordered by `ZORDER`. `tmdb ← ZTMDBID`, `imdb ← ZIMDBID`. Cover `ZIMAGE` blob as for books.
- **Inventory CSV:** status `wishlist → upcoming`, `backlog → backlog`, `playing → playing`, `completed → played`. Platform display names: `pc` PC, `ds` Nintendo DS, `3ds` Nintendo 3DS, `switch` Nintendo Switch, `switch2` Nintendo Switch 2, `ios` iOS, `wii` Wii, `wiiu` Wii U, `gamecube` GameCube, `gba` Game Boy Advance, `gbc` Game Boy Color, `gb` Game Boy, `snes` Super Nintendo, `nes` NES, `n64` Nintendo 64, `psp` PSP, `ps2` PlayStation 2, `ps3` PlayStation 3, `ps5` PlayStation 5 — any other value is unknown. Region `PAL/NTSC/JAPAN` → `pal/ntsc/japan`, empty → null. Year = first 4 chars of `releaseDate`; empty `releaseDate` → `"TBA"` for upcoming, null otherwise. dateAdded `addedToCollectionDate` (midnight UTC). Cover file `coverImageName` beside the CSV.
- **Distinct dateAdded:** within each source, rows sharing a timestamp get +1 s steps in source order (BookBuddy/MovieBuddy by `Z_PK`, CSV by row order).
- **TV linking (skipped with `--offline`):** for each TV show: IMDb id from `ZIMDBID`, or else TMDB `GET /3/tv/{tmdb}/external_ids` (Bearer token from the token file's `TMDB_READ_ACCESS_TOKEN=` line) for `imdb_id`/`tvdb_id`; then TVmaze `GET /lookup/shows?imdb=` (fallback `?thetvdb=`). Accept only when the TVmaze name matches the title after normalization (case, `&`/`and`, punctuation, diacritics) or `difflib` ratio ≥ 0.85; otherwise no link + `unmatched` issue. Requests throttled to ≤ 2/s, User-Agent `content-manager-migration`. All HTTP goes through one injectable `fetch_json(url, headers)` so tests never touch the network.
- **TVfrog:** each `following[].title` is matched (same normalization) to a MovieBuddy show in state `watching`; no match → `unmatched` issue, never a new item. `watchlist[].next` (`S01E18`) → `tv.nextEpisode` on the matched show; matched shows without a watchlist entry → `tv.allAiredWatched = true`. Every `watched` TV show → `tv.allAiredWatched = true`.
- Videogames are not linked to IGDB in this phase (ruling: linking needs the in-app IGDB client of phase 5; the 12 Upcoming games import with status and year and get linked there).

- [ ] **Step 1:** Failing tests: build tiny synthetic BookBuddy/MovieBuddy SQLite files (only the tables/columns above) and a CSV + JSON in a temp dir; assert section/status/year/authors/directors/actors/volume mapping, uuid5 stability across two runs, distinct dateAdded order, unknown CSV status → exit 1 listing it, `--offline` produces no network calls, fake `fetch_json` drives accepted and rejected TVmaze matches, TVfrog next-episode and all-aired flags, zip contains `catalog.json` that the Task 2 schema accepts (key set check) and `covers/<id>.<ext>` entries.
- [ ] **Step 2:** `python -m unittest discover -s Tests/Tools -v` — FAIL.
- [ ] **Step 3:** Implement (stdlib only).
- [ ] **Step 4:** Tests pass locally and in CI's "Tool tests" step.
- [ ] **Step 5:** Commit `feat: one-time migration tool for the old apps' backups`.

### Task 7: Phase close — real conversion, review, release v0.3.0

- [ ] **Step 1 (controller only, never a subagent):** run the tool on the real backups from the PC, output to `C:\Users\Computer\Desktop\Content\ContentManager-Import-2026-12-25.zip` (outside the repo). The report's counts must match the spec (233 / 1,336 / 525; all statuses accounted for); covers count recorded; unmatched list reviewed by hand.
- [ ] **Step 2:** Final whole-branch review (most capable model) against this plan, the spec and the Review Focus list; one fix wave; scoped re-review.
- [ ] **Step 3:** Secret/PII scan as in phase 2 plus `git grep -i -E "<personal names>"` → nothing; `git ls-files | grep -i -E "backup|\.csv|\.sqlite|Import-"` → nothing.
- [ ] **Step 4:** PR `phase-3-import-export` → `main`, checks green, squash-merge "Phase 3: import, export and migration (v0.3.0)", tag `v0.3.0`, download the IPA to `C:\Users\Computer\Desktop\Content\ContentManager-0.3.0-<build>.ipa`.
- [ ] **Step 5:** Archive the ledger, update memory, tell the user (Italian): install v0.3.0 with Sideloadly, copy the import zip to the iPhone (Files › On My iPhone › Content Manager), Settings › Import › Replace, then check the counts per section.
