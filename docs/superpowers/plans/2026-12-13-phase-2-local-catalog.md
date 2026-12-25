# Phase 2 — Local Catalog Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship v0.2.0: the user can add, edit, filter, sort, search and delete items by hand in all 6 sections, with covers from Photos or Files, on a Home and Settings that follow Apple's iOS 26/27 design rules.

**Architecture:** SwiftData store (one `@Model CatalogItem` for all sections, inside a `VersionedSchema` so later phases can migrate). Covers are JPEG files on disk (full ≤1000 px + thumbnail) referenced by file name, loaded off the main thread through a small cache. Pure logic (year parsing, statuses, filters, sorting) lives in plain Swift types with unit tests; views stay thin. As in phase 1, all building and testing happens on GitHub Actions: each task's "run" step is a push to the phase branch plus watching CI.

**Tech Stack:** Swift 6, SwiftUI, SwiftData, PhotosUI (`PhotosPicker`), `fileImporter`, ImageIO (downsampling), Swift Testing, XCTest UI tests, XcodeGen, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-12-content-manager-design.md` (updated in Task 1 with the 2026-12-13 rulings) · Roadmap: `docs/superpowers/plans/2026-12-12-roadmap.md` · Reference screenshots (NOT in the repo, look only): `C:\Users\Computer\Desktop\Content\Memory\Screenshots\IMG_1055–1084.PNG`

## Global Constraints

- iOS deployment target **26.0**, newest Xcode on the runner; bundle ID **`com.nowfrog.contentmanager`** never changes (data must survive updates).
- `MARKETING_VERSION` = **`0.2.0`**; branch **`phase-2-local-catalog`**.
- **All user-visible text in English.** Dark appearance.
- Sections and order exactly: **Books, Comics, Mangas, Movies, TV Shows, Videogames**.
- Statuses exactly (display text):
  - Books, Comics, Mangas: **Unread · Being Read · Read**
  - Movies: **Didn't Watch · Watched**
  - TV Shows: **Didn't Watch · Watching · Watched**
  - Videogames: **Upcoming · Backlog · Playing · Played**
- Manual fields: Books/Comics/Mangas → **Authors, Series, Volume, Language**; Movies/TV Shows → **Directors, Actors**; Videogames → **Platform, Region** (Region: **PAL · NTSC · JAPAN · none**).
- Common fields: **Title** (required), **Year** (a 4-digit year, **TBA**, or empty), **Cover**, **Notes**, **Date Added** (set on creation, used for sorting). **Only the year is ever shown — never month or day.**
- **TBA is only a year value, never a status.**
- Covers: JPEG, long side **≤ 1000 px**; never replaced automatically.
- Lists read only local data: **no network calls anywhere in this phase.**
- Never silent errors: every failed save, cover import or delete shows an alert.
- Never commit secrets, backups, personal data or the reference screenshots.
- Tooling on Windows: git = `C:/Program Files/Git/cmd/git.exe`, gh = `C:/Program Files/GitHub CLI/gh.exe`. Commit messages end with the session's attribution lines.
- **Design (the user's explicit request):** follow Apple's Human Interface Guidelines for iOS 26/27 — system list styles, system spacing and margins, large titles, standard toolbars and search placement (Liquid Glass comes from the system components). **No hard-coded paddings that fight system metrics.** Every UI task verifies the CI screenshots against this rule.

## Review Focus

1. **Year typed badly** ("20 25", "abc", "12345", " tba ", empty) → "tba" in any case means TBA; empty means no year; anything not 4 digits in 1000…9999 shows "Enter a 4-digit year or TBA" and Save stays disabled. → Task 2 test `yearParsing`.
2. **Title empty or only spaces** → Save disabled; titles and every text field are trimmed on save; empty list entries (an author of only spaces) are dropped. → Task 7 tests `draftValidation`, `draftNormalizesWhitespace`.
3. **Huge or odd photo picked as cover** (48 MP HEIC, PNG with transparency, very tall panorama, a non-image file from Files) → stored as JPEG ≤1000 px with a thumbnail; a non-image shows "Couldn't use this image." instead of failing silently. → Task 4 tests `resizesLargeImage`, `flattensTransparency`, `rejectsNonImageData`.
4. **The same name typed differently** ("Akira Toriyama", "akira toriyama ", "AKIRA TORIYAMA") → one filter entry with the combined count, shown with the first-seen spelling. → Task 6 test `valuesGroupCaseAndWhitespaceInsensitively`.
5. **Deleting an item or replacing its cover** → old cover files are removed from disk; no orphan files; app restart shows the same data. → Task 4 test `deleteRemovesBothFiles`, Task 8 UI test `testDeleteItemRemovesItFromGrid`, Task 7 UI test `testItemSurvivesRelaunch`.

---

## File Structure

```
App/ContentManagerApp.swift                     + ModelContainer setup, launch-argument hooks for UI tests
App/Sources/Catalog/CatalogSection.swift        + statuses(), defaultStatus, manual field set
App/Sources/Catalog/Model/CatalogSchemaV1.swift VersionedSchema + CatalogItem @Model
App/Sources/Catalog/Model/ItemStatus.swift      enum of all statuses + display text
App/Sources/Catalog/Model/ItemYear.swift        enum none/year/tba + parsing
App/Sources/Catalog/Model/GameRegion.swift      PAL/NTSC/JAPAN
App/Sources/Catalog/Model/CatalogStore.swift    container factory (persistent / in-memory), seeding for UI tests
App/Sources/Catalog/Covers/CoverStore.swift     save/resize/thumbnail/delete JPEG files
App/Sources/Catalog/Covers/CoverImage.swift     SwiftUI view: async thumbnail/full image + grey placeholder tile
App/Sources/Catalog/Query/CatalogSort.swift     sort options + comparator
App/Sources/Catalog/Query/CatalogFilter.swift   filter model, value grouping with counts, apply
App/Sources/Home/HomeView.swift                 redesigned (counts, global search)
App/Sources/Home/GlobalSearchResults.swift      search results across sections
App/Sources/Section/SectionView.swift           grid + toolbar (sort, filter, add) + in-section search
App/Sources/Section/FiltersView.swift           filter categories → values with counts
App/Sources/Item/ItemDraft.swift                editable value type + validation/normalization
App/Sources/Item/ItemEditorView.swift           add/edit form
App/Sources/Item/ItemDetailView.swift           detail: cover, status buttons, fields, cover menu, delete
App/Sources/Item/CoverPickerModifier.swift      PhotosPicker + fileImporter → CoverStore
App/Sources/Settings/APIKey.swift               − comicVineAPIKey
(delete) App/Sources/Home/SectionPlaceholderView.swift
Tests/Unit/*.swift, Tests/UI/*.swift            new tests per task
docs/…                                          spec, roadmap, INSTALL.md updated
```

---

### Task 1: Rulings of 2026-12-13 into docs, drop Comic Vine key, bump version

**Files:**
- Modify: `docs/superpowers/specs/2026-12-12-content-manager-design.md`, `docs/superpowers/plans/2026-12-12-roadmap.md`, `docs/INSTALL.md`, `App/Sources/Settings/APIKey.swift`, `App/ContentManagerApp.swift`, `project.yml`, `Tests/Unit/APIKeyStoreTests.swift`, `Tests/UI/SettingsUITests.swift`

**Interfaces:**
- Produces: `enum APIKey { case tmdbReadAccessToken, igdbClientID, igdbClientSecret }` (3 keys).

- [ ] **Step 1: Branch** — `git checkout -b phase-2-local-catalog`.
- [ ] **Step 2: Spec edits** (Italian, same style as the file):
  - §5.4 table: Comics and Mangas → "Open Library, con Google Books come riserva (ISBN o titolo)", no key; remove the Comic Vine and AniList rows.
  - New §5.3 bullet "Titoli": Books/Comics/Mangas keep **exactly the title the ISBN source returns**, in whatever language; Movies/TV Shows use the **international (English) TMDB title**; Videogames: JAPAN → official title in **rōmaji** only, PAL/NTSC → official regional title (unchanged). Manual add always available in every section.
  - §3 and §6: installation is with **Sideloadly** from the PC (7-day signature, Sideloadly auto-refresh with the PC on the same Wi-Fi); the SideStore source stays published but is optional.
  - §5.2 Home: add "segue le linee guida grafiche Apple (HIG) di iOS 26/27: spaziature e stili di sistema".
  - Header line: `Stato: approvata il 2026-12-12, aggiornata il 2026-12-13`.
- [ ] **Step 3: Roadmap** — phase 1 row "con SideStore" → "con Sideloadly"; phase 5 row unchanged in scope but "Tutte le fonti" now means TMDB, TVmaze, IGDB, Open Library, Google Books.
- [ ] **Step 4: INSTALL.md** — rewrite the first-install and update sections for Sideloadly (drag the `.ipa`, same Apple ID always, never delete the app, enable auto-refresh, Developer Mode); keep the SideStore source as an "alternativa" paragraph.
- [ ] **Step 5: Tests first** — update `APIKeyStoreTests.freshStoreReportsAllKeysNotSet` to expect exactly `[.tmdbReadAccessToken, .igdbClientID, .igdbClientSecret]` and `SettingsUITests` to expect 3 rows and **no** element containing "Comic Vine".
- [ ] **Step 6: Code** — remove `comicVineAPIKey`; in `ContentManagerApp.init` delete the leftover Keychain account `"comicVineAPIKey"` once (`try? store.delete(account:)`, ignore errors); `MARKETING_VERSION: "0.2.0"`.
- [ ] **Step 7: Push, watch CI** — `git push -u origin phase-2-local-catalog` then `gh run watch --exit-status $(gh run list --branch phase-2-local-catalog --limit 1 --json databaseId -q '.[0].databaseId')`. Expected: green; screenshot `03-Settings` shows 3 keys, version `0.2.0`.
- [ ] **Step 8: Commit** — `docs: 2026-12-13 rulings (ISBN-only books, titles, Sideloadly); drop Comic Vine key`.

---

### Task 2: Data model (SwiftData schema v1, statuses, year, region)

**Files:**
- Create: `App/Sources/Catalog/Model/{CatalogSchemaV1,ItemStatus,ItemYear,GameRegion,CatalogStore}.swift`, `Tests/Unit/ItemYearTests.swift`, `Tests/Unit/ItemStatusTests.swift`, `Tests/Unit/CatalogStoreTests.swift`
- Modify: `App/Sources/Catalog/CatalogSection.swift`, `App/ContentManagerApp.swift`

**Interfaces:**
- Produces:
  - `enum ItemYear: Equatable, Comparable, Sendable { case none, year(Int), tba; static func parse(_ text: String) -> ItemYear?` (nil = invalid) `; var displayText: String` ("", "2027", "TBA") `}`. Order: `year` ascending < `tba` < `none`.
  - `enum ItemStatus: String, Codable, CaseIterable, Sendable { case unread, beingRead, read, didntWatch, watching, watched, upcoming, backlog, playing, played; var title: String }`
  - `enum GameRegion: String, Codable, CaseIterable, Sendable { case pal, ntsc, japan; var title: String }` ("PAL", "NTSC", "JAPAN").
  - `CatalogSection`: `var statuses: [ItemStatus]`, `func defaultStatus(for year: ItemYear, currentYear: Int) -> ItemStatus`, `var manualFields: [ManualField]` with `enum ManualField: String, CaseIterable { case authors, series, volume, language, directors, actors, platform, region; var title: String }`.
  - `@Model final class CatalogItem` (in `CatalogSchemaV1`): `id: UUID` (unique), `sectionRaw: String`, `title: String`, `yearValue: Int?`, `yearIsTBA: Bool`, `statusRaw: String`, `notes: String`, `dateAdded: Date`, `coverFileName: String?`, `authors: [String]`, `series: String`, `volume: String`, `language: String`, `directors: [String]`, `actors: [String]`, `platform: String`, `regionRaw: String?`; computed `section`, `year: ItemYear` (get/set), `status`, `region`.
  - `enum CatalogStore { static func makeContainer(inMemory: Bool) throws -> ModelContainer }` — persistent store named `"ContentManager"` in Application Support; `static func seedSample(into: ModelContext)` (DEBUG only) inserting ≥ 40 items spread over all sections, statuses, years incl. TBA and none, repeated authors with different case, no covers.
  - Launch arguments (DEBUG only): `-uiTestingInMemoryStore` → in-memory container; `-seedSampleCatalog` → seed after creation.

- [ ] **Step 1: Failing tests**

```swift
@Test func yearParsing() {
    #expect(ItemYear.parse("2027") == .year(2027))
    #expect(ItemYear.parse(" tba ") == .tba)
    #expect(ItemYear.parse("TBA") == .tba)
    #expect(ItemYear.parse("") == ItemYear.none)
    #expect(ItemYear.parse("   ") == ItemYear.none)
    for bad in ["20 25", "abc", "12345", "999", "0000", "2025.0"] { #expect(ItemYear.parse(bad) == nil) }
}
@Test func yearOrdering() { #expect([ItemYear.none, .tba, .year(2030), .year(1999)].sorted() == [.year(1999), .year(2030), .tba, .none]) }
@Test func statusesPerSection() {
    #expect(CatalogSection.books.statuses.map(\.title) == ["Unread", "Being Read", "Read"])
    #expect(CatalogSection.movies.statuses.map(\.title) == ["Didn't Watch", "Watched"])
    #expect(CatalogSection.tvShows.statuses.map(\.title) == ["Didn't Watch", "Watching", "Watched"])
    #expect(CatalogSection.videogames.statuses.map(\.title) == ["Upcoming", "Backlog", "Playing", "Played"])
}
@Test func defaultStatus() {
    #expect(CatalogSection.comics.defaultStatus(for: .none, currentYear: 2026) == .unread)
    #expect(CatalogSection.tvShows.defaultStatus(for: .year(2020), currentYear: 2026) == .didntWatch)
    #expect(CatalogSection.videogames.defaultStatus(for: .tba, currentYear: 2026) == .upcoming)
    #expect(CatalogSection.videogames.defaultStatus(for: .year(2027), currentYear: 2026) == .upcoming)
    #expect(CatalogSection.videogames.defaultStatus(for: .year(2026), currentYear: 2026) == .backlog)
    #expect(CatalogSection.videogames.defaultStatus(for: .none, currentYear: 2026) == .backlog)
}
@Test func manualFieldsPerSection() {
    #expect(CatalogSection.mangas.manualFields == [.authors, .series, .volume, .language])
    #expect(CatalogSection.movies.manualFields == [.directors, .actors])
    #expect(CatalogSection.videogames.manualFields == [.platform, .region])
}
@Test func itemRoundTripsInStore() throws  // insert a videogame with .tba, region .japan, save, fetch in a new context → equal values
@Test func persistentStoreKeepsDataAcrossContainers() throws // makeContainer at a temp URL twice → item still there
```

- [ ] **Step 2: Push, watch CI** — Expected: FAIL (types missing).
- [ ] **Step 3: Implement** the Interfaces above. `CatalogItem.year` setter writes `yearValue`/`yearIsTBA` consistently. `makeContainer` takes an optional URL parameter for the persistence test (`makeContainer(inMemory: Bool, url: URL? = nil)`). Inject the container in `ContentManagerApp` with `.modelContainer(_:)`; if creating the persistent container throws, show a full-screen error view with the message (never crash, never silently fall back to memory).
- [ ] **Step 4: Push, watch CI** — Expected: all green.
- [ ] **Step 5: Commit** — `feat: SwiftData catalog model with statuses, year and region`.

---

### Task 3: Tab bar (Library · Add · Search · Settings), Library tiles, catalog-wide search

*Revised 2026-12-24 by the user's request; supersedes the list-style Home. Commits b663268/f46ccfe on the branch implement the old list design and are reworked by this task.*

**Files:**
- Create: `App/Sources/Root/RootTabView.swift`, `App/Sources/Home/LibraryView.swift`, `App/Sources/Home/SectionTile.swift`, `App/Sources/Home/SearchTabView.swift` (reuse/rename `GlobalSearchResults.swift`), `App/Sources/Add/AddTabView.swift`
- Modify: `App/ContentManagerApp.swift` (root = `RootTabView`), `App/Sources/Catalog/CatalogSection.swift` (tile colors), `App/Sources/Settings/SettingsView.swift`, `Tests/UI/HomeUITests.swift`, `Tests/UI/SettingsUITests.swift`
- Delete: `App/Sources/Home/HomeView.swift` (replaced by `LibraryView`)

**Interfaces:**
- Consumes: `CatalogItem`, `CatalogSection`, launch args from Task 2.
- Produces:
  - `RootTabView`: SwiftUI `TabView` (system Liquid Glass tab bar) with exactly 4 tabs in this order: **Library** (`square.grid.2x2.fill`), **Add** (`plus.circle.fill`), **Search** (`magnifyingglass`), **Settings** (`gearshape`). Search is an ordinary third tab (NOT `role: .search`, which would detach it to the end). Each tab has its own `NavigationStack`. Tab ids: `tab.library`, `tab.add`, `tab.search`, `tab.settings` (accessibility identifiers on the tab items; UI tests tap `app.tabBars.buttons["Library"]` etc.).
  - `LibraryView`: `.navigationTitle("Content")`, large title; a `ScrollView` with two columns side by side: **left column Books, Comics, Mangas; right column Movies, TV Shows, Videogames** (top to bottom). Tile ids `home.section.<raw>`; tapping pushes the section screen (`SectionPlaceholderView` until Task 5).
  - `SectionTile(section:)`: rounded rectangle (continuous corner radius ≈ 28), height ≈ 0.62 × tile width (wide-short like the reference), diagonal `LinearGradient` of the section's two colors, large white SF Symbol (`section.systemImage`, ~56 pt, semibold) at top-right, section title (`.title3.bold()`, white) at bottom-left. **No count, no subtitle.** System spacing between tiles (16 pt grid gutter = the standard layout margin) and the standard horizontal margins.
  - `CatalogSection.tileColors: (Color, Color)` — books orange→brown, comics red→crimson, mangas pink→magenta, movies red-orange→dark red, tvShows blue→indigo, videogames green→dark green (exact hues builder's choice, vivid like the reference, white text must stay legible).
  - `SearchTabView`: `.navigationTitle("Search")`, `.searchable(prompt: "Search All Items")` always visible; empty query → `ContentUnavailableView("Search Your Catalog", systemImage: "magnifyingglass", description: Text("Find any book, comic, manga, movie, show or game."))`; results grouped by section (header = section title), row = title + year (secondary), id `search.result.<uuid>`, pushes `Text(item.title)` until Task 8 provides `ItemDetailView`; no match → `ContentUnavailableView.search`. Matching: `localizedStandardContains` on title.
  - `AddTabView`: `.navigationTitle("Add")`, insetGrouped list of the 6 sections (same order as `CatalogSection.allCases`, `Label(title, systemImage:)`), ids `add.section.<raw>`; tapping one opens the add flow for that section (Task 7 provides `ItemEditorView(mode: .add(section))`; until then a placeholder sheet `Text("Add \(section.title)")`).
  - Settings tab hosts the existing `SettingsView` (keys, About/version), unchanged except it no longer needs a Home entry row.

- [ ] **Step 1: Failing UI tests** (all launched with `-uiTestingInMemoryStore`, waits 15 s): `testTabBarHasFourTabsInOrder` (tab bar buttons labels == ["Library", "Add", "Search", "Settings"] by x position), `testLibraryShowsSixTilesInTwoColumns` (tiles exist; books/comics/mangas share minX and increase in minY; movies/tvShows/videogames share a larger minX; `navigationBars["Content"]` exists), `testTileOpensSection`, `testSearchTabFindsItemInAnySection` (with `-seedSampleCatalog`: type a seeded videogame title → a `search.result.*` row with that title; "zzzz" → "No Results"), `testAddTabListsSixSections`, keep `testHomeIsEnglishOnItalianDevice` adapted to tiles + tab labels. Screenshots `01-Library`, `01b-Search`, `01c-Add`, `03-Settings`.
- [ ] **Step 2: Push, watch CI** — Expected: new tests FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push, watch CI; look at the screenshots** — Library: big title "Content", 2×3 tiles left/right columns as specified, tiles evenly spaced, nothing touching the screen edges, floating glass tab bar with 4 items. Fix anything cramped and re-run.
- [ ] **Step 5: Commit** — `feat: tab bar with Library tiles, Add, Search and Settings`.


---

### Task 4: Cover storage and cover view

**Files:**
- Create: `App/Sources/Catalog/Covers/CoverStore.swift`, `App/Sources/Catalog/Covers/CoverImage.swift`, `Tests/Unit/CoverStoreTests.swift`

**Interfaces:**
- Produces:
  - `struct CoverStore: Sendable { init(directory: URL); static let shared /* Application Support/Covers */; func save(imageData: Data) throws -> String /* returns file name "<uuid>.jpg" */; func url(for fileName: String, thumbnail: Bool) -> URL; func delete(fileName: String) throws }` — writes `<uuid>.jpg` (long side ≤ 1000 px, JPEG quality 0.85) and `<uuid>_thumb.jpg` (long side ≤ 360 px). `enum CoverError: Error { case notAnImage, writeFailed }`.
  - `struct CoverImage: View { init(fileName: String?, title: String, subtitle: String, thumbnail: Bool) }` — loads off the main thread with ImageIO downsampling through an `NSCache`; with no cover shows a grey tile (`Color(.systemGray4)`) with the title (bold, up to 4 lines) at the top and the subtitle (first author/director/platform) at the bottom, like BookBuddy (reference `IMG_1059`). 2:3 aspect ratio.

- [ ] **Step 1: Failing tests** — `resizesLargeImage` (6000×4000 PNG → main long side 1000, thumb long side 360, both JPEG), `keepsSmallImageSize` (300×450 stays 300×450), `flattensTransparency` (PNG with alpha → JPEG decodes, no crash), `rejectsNonImageData` (`Data("hello".utf8)` throws `CoverError.notAnImage`), `deleteRemovesBothFiles`, `deleteMissingFileDoesNotThrow`. Generate images in-test with `UIGraphicsImageRenderer`.
- [ ] **Step 2: Push, watch CI** — FAIL.
- [ ] **Step 3: Implement** with `CGImageSourceCreateThumbnailAtIndex` (`kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceThumbnailMaxPixelSize`, `kCGImageSourceCreateThumbnailWithTransform`) and render onto an opaque context before JPEG encoding.
- [ ] **Step 4: Push, watch CI** — green.
- [ ] **Step 5: Commit** — `feat: cover store with resized JPEG and thumbnails`.

---

### Task 5: Section screen — grid, sort, in-section search, empty state

**Files:**
- Create: `App/Sources/Section/SectionView.swift`, `App/Sources/Catalog/Query/CatalogSort.swift`, `Tests/Unit/CatalogSortTests.swift`, `Tests/UI/SectionUITests.swift`
- Modify: `App/Sources/Home/LibraryView.swift` (tile destination), delete `App/Sources/Home/SectionPlaceholderView.swift`, update phase-1 UI test that used `section.placeholder`.

**Interfaces:**
- Consumes: `CatalogItem`, `CoverImage`.
- Produces:
  - `enum CatalogSort: String, CaseIterable { case title, year, dateAdded; var title: String /* "Title", "Year", "Date Added" */; func sorted(_ items: [CatalogItem], ascending: Bool) -> [CatalogItem] }` — title: `localizedStandardCompare`; year: by `ItemYear` order (years, then TBA, then none) with title as tiebreak; dateAdded: newest first when `ascending == false`. Default: **Title ascending**. Choice persisted per section with `@AppStorage("sort.<section>")`.
  - `SectionView(section:)` — `LazyVGrid` with 3 flexible columns, system spacing; each cell `CoverImage(thumbnail: true)`, id `grid.item.<uuid>`, tap → `ItemDetailView` (temporary destination until Task 8). Toolbar: sort `Menu` (id `section.sort`, checkmark on current, "Ascending/Descending" toggle), filter button (id `section.filter`, wired in Task 6), add button `+` (id `section.add`, wired in Task 7). `.searchable(prompt: "Search <Section>")` filters by title. Empty section: `ContentUnavailableView("No <Section> Yet", systemImage: section.systemImage, description: Text("Tap + to add one."))` with id `section.empty`.

- [ ] **Step 1: Failing tests** — unit: `sortByTitleIgnoresCaseAndAccents` (["éclair", "Apple", "banana"] → Apple, banana, éclair), `sortByYearPutsTBAThenNoneLast`, `sortByDateAddedNewestFirst`. UI: `testGridShowsSeededItemsAndSortChangesOrder` (Books seeded; first cell title changes after choosing Year), `testSectionSearchFiltersByTitle`, `testEmptySectionShowsAddHint`. Screenshots `02-Section-Books`, `02b-Section-Empty`.
- [ ] **Step 2: Push, watch CI** — FAIL.
- [ ] **Step 3: Implement.** Fetch with `@Query(filter: #Predicate { $0.sectionRaw == raw })`, sort in memory via `CatalogSort` (handles TBA/none ordering a `SortDescriptor` cannot).
- [ ] **Step 4: Push, watch CI; look at `02-Section-Books`** — 3 columns, grey placeholder tiles readable, toolbar uses standard glass buttons.
- [ ] **Step 5: Commit** — `feat: section grid with sort and search`.

---

### Task 6: Filters with counts

**Files:**
- Create: `App/Sources/Catalog/Query/CatalogFilter.swift`, `App/Sources/Section/FiltersView.swift`, `Tests/Unit/CatalogFilterTests.swift`, `Tests/UI/FilterUITests.swift`
- Modify: `App/Sources/Section/SectionView.swift`

**Interfaces:**
- Produces:
  - `enum FilterDimension: Hashable { case status, year, field(ManualField) }` — per section: `[.status, .year] + manualFields.map(.field)`; titles "Status", "Year", then the field titles ("Authors", "Series", "Volume", "Language", "Directors", "Actors", "Platform", "Region").
  - `struct FilterValue: Hashable { let key: String /* normalized */; let display: String; let count: Int }` — the empty value displays **"Unassigned"** (like BookBuddy `IMG_1064`) and sorts first; years sort newest first, then "TBA"; statuses in section order; other values alphabetical (`localizedStandardCompare`).
  - `struct CatalogFilter: Equatable { var selections: [FilterDimension: String] /* normalized key */; func apply(_ items: [CatalogItem]) -> [CatalogItem]; static func values(for: FilterDimension, in: [CatalogItem]) -> [FilterValue] }` — normalization: trimmed, case- and diacritic-folded; multi-value fields (authors, directors, actors) count an item once per distinct value.
  - UI: the filter button opens `FiltersView` in a sheet: list of dimensions (each with a chevron), drilling into one shows its values with counts (id `filter.value.<dimension>.<display>`) and a search field; picking a value applies it and closes the sheet. Active filters appear as removable capsules above the grid (id `filter.active.<dimension>`) and the filter icon becomes filled. Multiple dimensions combine with AND.

- [ ] **Step 1: Failing tests** — unit: `valuesGroupCaseAndWhitespaceInsensitively` (authors "Akira Toriyama", "akira toriyama ", "AKIRA TORIYAMA" → one value, count 3, display "Akira Toriyama"), `unassignedCountsItemsWithoutValue`, `yearValuesNewestFirstThenTBA`, `multiValueFieldCountsItemOncePerValue`, `applyCombinesDimensionsWithAnd`, `statusValuesFollowSectionOrder`. UI: `testFilterByStatusShowsOnlyMatchingItems` (counts match the grid after applying), `testRemovingActiveFilterRestoresGrid`. Screenshots `04-Filters`, `04b-Filter-Authors`.
- [ ] **Step 2: Push, watch CI** — FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Push, watch CI; look at screenshots** (insetGrouped lists, counts grey right-aligned like the reference).
- [ ] **Step 5: Commit** — `feat: filters by status, year and manual fields with counts`.

---

### Task 7: Add and edit by hand

**Files:**
- Create: `App/Sources/Item/ItemDraft.swift`, `App/Sources/Item/ItemEditorView.swift`, `App/Sources/Item/CoverPickerModifier.swift`, `Tests/Unit/ItemDraftTests.swift`, `Tests/UI/EditorUITests.swift`
- Modify: `App/Sources/Section/SectionView.swift` (`+` opens the editor sheet), `App/Sources/Add/AddTabView.swift` (tapping a section opens the same editor sheet in add mode)

**Interfaces:**
- Consumes: `CatalogItem`, `ItemYear.parse`, `CatalogSection.defaultStatus`, `CoverStore`.
- Produces:
  - `struct ItemDraft: Equatable { var title, yearText, notes, series, volume, language, platform: String; var authors, directors, actors: [String]; var status: ItemStatus; var region: GameRegion?; var pendingCoverData: Data?; var removeCover: Bool; init(section:); init(item:); var validationMessage: String? /* nil when valid */; func apply(to: CatalogItem, coverStore: CoverStore) throws; func makeItem(section:, coverStore:) throws -> CatalogItem }` — validation messages exactly: **"Title is required"**, **"Enter a 4-digit year or TBA"**.
  - `.coverPicker(isPresented:onPick:)` modifier offering **"Choose from Photos"** (`PhotosPicker`, images only) and **"Choose from Files"** (`fileImporter`, `[.image]`), returning `Data`.
  - `ItemEditorView(mode: .add(section) | .edit(item))` — `Form` with sections: cover (tap to change, "Remove Cover"), **Title**, **Year** (placeholder "Year or TBA", default keyboard because TBA has letters, autocapitalization `.characters`), **Status** (`Picker` segmented when ≤ 3 statuses, menu for games), section fields (list fields as rows with "Add Author/Director/Actor" buttons and swipe-to-delete; Platform: text field with suggestions from platforms already in the catalog; Region: picker "None/PAL/NTSC/JAPAN"), **Notes** (multi-line). Toolbar "Cancel" / "Save" (Save disabled while `validationMessage != nil`; the message is shown under the offending field in red). In add mode the status follows `defaultStatus` until the user touches it.
  - Field ids: `editor.title`, `editor.year`, `editor.status`, `editor.save`, `editor.cancel`, `editor.addAuthor` etc.

- [ ] **Step 1: Failing tests** — unit: `draftValidation` (empty/space title → "Title is required"; year "abc" → "Enter a 4-digit year or TBA"; valid → nil), `draftNormalizesWhitespace` (title "  Akira  " → "Akira"; authors ["  ", " Otomo "] → ["Otomo"]), `draftRoundTripsItem` (init(item:) → apply → same values), `newGameDraftDefaultsToUpcomingForTBA`, `applyReplacingCoverDeletesOldFile`, `removeCoverDeletesFiles`. UI: `testAddBookManuallyAppearsInGrid`, `testSaveDisabledForBadYear`, `testItemSurvivesRelaunch` (persistent store: first launch with `-uiTestingResetStore`, add an item, `app.terminate()`; second launch with no store arguments → item still there). Screenshots `05-Editor-Book`, `05b-Editor-Game`.
- [ ] **Step 2: Push, watch CI** — FAIL.
- [ ] **Step 3: Implement.** Add `-uiTestingResetStore` handling to `CatalogStore` (DEBUG only: delete the store files before opening).
- [ ] **Step 4: Push, watch CI; look at screenshots** (standard Form spacing, no custom paddings).
- [ ] **Step 5: Commit** — `feat: add and edit items by hand with cover from Photos or Files`.

---

### Task 8: Item detail — status, cover menu, delete

**Files:**
- Create: `App/Sources/Item/ItemDetailView.swift`, `Tests/UI/DetailUITests.swift`
- Modify: `SectionView.swift`, `SearchTabView.swift` (real destinations)

**Interfaces:**
- Consumes: `CatalogItem`, `CoverImage`, `ItemEditorView`, `.coverPicker`, `CoverStore`.
- Produces: `ItemDetailView(item:)` — `ScrollView`: large cover (full image, rounded, shadow), title (`.title2.bold()`), year (secondary; hidden when none), status as a row of capsule buttons for the section's statuses (selected one tinted; ids `detail.status.<raw>`; tap saves immediately), manual fields as a grouped list (only non-empty ones; lists joined with ", "), notes, "Added <year>" footer (year only). Toolbar: **Edit** (opens editor sheet), menu `…` with **"Change Cover"** (→ coverPicker), **"Remove Cover"** (when present), **"Delete"** (destructive; `confirmationDialog` "Delete "<title>"? This can't be undone." with buttons "Delete" / "Cancel"). Deleting deletes the cover files and pops back.

- [ ] **Step 1: Failing UI tests** — `testChangingStatusUpdatesFilterCounts` (set a seeded Unread book to Read; back in the section the Status filter count for Read increased by 1), `testDeleteItemRemovesItFromGrid`, `testDetailShowsOnlyYear` (seeded item with year 2019 shows "2019" and no month/day text). Screenshots `06-Detail-Book`, `06b-Detail-Game`, `06c-Delete-Confirm`.
- [ ] **Step 2: Push, watch CI** — FAIL.
- [ ] **Step 3: Implement.** Every failure (save, cover import, delete) → `.alert` with a one-line English message ("Couldn't save changes.", "Couldn't use this image.", "Couldn't delete the item.").
- [ ] **Step 4: Push, watch CI; look at screenshots.**
- [ ] **Step 5: Commit** — `feat: item detail with status buttons, cover menu and delete`.

---

### Task 9: Phase close — review, bug hunt, release v0.2.0

- [ ] **Step 1:** Final whole-branch review (most capable model) against this plan, the spec and the Review Focus list; one fix wave; scoped re-review.
- [ ] **Step 2:** Secret/PII scan: `git grep -n -I -E "eyJhbGci|gho_|ghp_|Bearer [A-Za-z0-9]|api_key=|client_secret|BEGIN (RSA|EC|PRIVATE)"` and `git ls-files | grep -i -E "backup|\.csv|\.sqlite|IMG_10"` → no output. The local keys file `Desktop\Content\Memory\chiavi-api.txt` is outside the repo and must never be read into tests or fixtures in this phase.
- [ ] **Step 3:** Look at every CI screenshot one last time for HIG spacing, English-only text, year-only dates.
- [ ] **Step 4:** PR `phase-2-local-catalog` → `main`, checks green, squash-merge "Phase 2: local catalog (v0.2.0)", tag `v0.2.0`, watch the release run, download the IPA to `C:\Users\Computer\Desktop\Content\ContentManager-0.2.0-<build>.ipa`.
- [ ] **Step 5:** Archive the SDD ledger to `Memory\Archive\sdd\`, update memory notes, send the user the summary (Italian) with what to try on the iPhone (Sideloadly: drag the new IPA over the old app, same Apple ID). Do NOT stop (user ruling 2026-12-24): go straight on to Phase 3 (import/export + migration) so the next sideload can import the old backups; deliver both IPAs together.
