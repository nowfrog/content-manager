import Testing
import Foundation
import SwiftData
@testable import ContentManager

@MainActor @Test func itemRoundTripsInStore() throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let item = CatalogItem(section: .videogames, title: "Test Game")
    item.year = .tba
    item.region = .japan
    item.platform = "Nintendo Switch"
    item.status = .upcoming
    item.authors = ["A", "B"]
    container.mainContext.insert(item)
    try container.mainContext.save()

    let fresh = ModelContext(container)
    let items = try fresh.fetch(FetchDescriptor<CatalogItem>())
    #expect(items.count == 1)
    let got = try #require(items.first)
    #expect(got.id == item.id)
    #expect(got.section == .videogames)
    #expect(got.title == "Test Game")
    #expect(got.year == .tba)
    #expect(got.region == .japan)
    #expect(got.platform == "Nintendo Switch")
    #expect(got.status == .upcoming)
    #expect(got.authors == ["A", "B"])
}

@MainActor @Test func yearSetterKeepsFieldsConsistent() {
    let item = CatalogItem(section: .books, title: "X")
    item.year = .year(1999)
    #expect(item.yearValue == 1999 && !item.yearIsTBA)
    item.year = .tba
    #expect(item.yearValue == nil && item.yearIsTBA)
    item.year = ItemYear.none
    #expect(item.yearValue == nil && !item.yearIsTBA)
    #expect(item.year == ItemYear.none)
}

@MainActor @Test func unknownStatusReadsAsTheReleasedStatus() {
    let game = CatalogItem(section: .videogames, title: "X")
    game.statusRaw = "not a status"
    #expect(game.status == .backlog)
    let movie = CatalogItem(section: .movies, title: "X")
    movie.statusRaw = ""
    #expect(movie.status == .didntWatch)
}

@MainActor @Test(arguments: CatalogSection.allCases)
func newItemHasTheSectionsDefaultStatus(section: CatalogSection) {
    let item = CatalogItem(section: section, title: "X")
    #expect(item.status == section.defaultStatus(for: ItemYear.none, currentYear: 2026))
    if section == .videogames { #expect(item.status == .backlog) }
}

@MainActor @Test func persistentStoreKeepsDataAcrossContainers() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("ContentManager.store")
    do {
        let c1 = try CatalogStore.makeContainer(inMemory: false, url: url)
        c1.mainContext.insert(CatalogItem(section: .books, title: "Persisted"))
        try c1.mainContext.save()
    }
    let c2 = try CatalogStore.makeContainer(inMemory: false, url: url)
    let items = try ModelContext(c2).fetch(FetchDescriptor<CatalogItem>())
    #expect(items.map(\.title) == ["Persisted"])
}

@MainActor @Test func deletingAShowDeletesItsEpisodes() throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = container.mainContext
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    let other = CatalogItem(section: .tvShows, title: "Other Show")
    context.insert(show)
    context.insert(other)
    for number in 1...3 {
        let episode = TVEpisode(season: 1, number: number, title: "Episode \(number)")
        context.insert(episode)
        episode.show = show
    }
    let kept = TVEpisode(season: 1, number: 1, title: "Kept")
    context.insert(kept)
    kept.show = other
    try context.save()
    #expect(show.episodes.count == 3)
    #expect(try context.fetchCount(FetchDescriptor<TVEpisode>()) == 4)

    context.delete(show)
    try context.save()
    let left = try context.fetch(FetchDescriptor<TVEpisode>())
    #expect(left.map(\.title) == ["Kept"])
    #expect(other.episodes.map(\.title) == ["Kept"])
}

@MainActor @Test func episodeDayAndCode() {
    let episode = TVEpisode(season: 2, number: 5, title: "E")
    #expect(episode.code == EpisodeCode(season: 2, number: 5))
    #expect(episode.airDay == nil)
    #expect(!episode.watched)
    episode.airDateISO = "2027-03-17"
    #expect(episode.airDay == ReleaseDay(year: 2027, month: 3, day: 17))
    episode.airDateISO = "not a date"
    #expect(episode.airDay == nil)
}

@MainActor @Test func releaseDayIsStoredAsISO() {
    let movie = CatalogItem(section: .movies, title: "Example Movie")
    #expect(movie.releaseDay == nil)
    movie.releaseDay = ReleaseDay(year: 2027, month: 12, day: 18)
    #expect(movie.releaseDateISO == "2027-12-18")
    #expect(movie.releaseDay?.displayText == "18 Dec 2027")
    movie.releaseDay = nil
    #expect(movie.releaseDateISO == nil)
}

@MainActor @Test func issueConcernsItsItem() {
    let item = CatalogItem(section: .tvShows, title: "Café Show")
    let other = CatalogItem(section: .tvShows, title: "Other Show")
    #expect(CatalogIssue(kind: "unmatched", title: "Anything", detail: "", itemID: item.id).concerns(item))
    #expect(!CatalogIssue(kind: "unmatched", title: "Café Show", detail: "", itemID: other.id).concerns(item))
    #expect(CatalogIssue(kind: "unmatched", title: "CAFE show", detail: "").concerns(item))
    #expect(!CatalogIssue(kind: "unmatched", title: "Cafe Shows", detail: "").concerns(item))
    #expect(CatalogIssue(kind: "import", title: "x", detail: "").itemID == nil)
}

#if DEBUG
@MainActor @Test func seedSampleIsRichAndDeterministic() throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    CatalogStore.seedSample(into: container.mainContext)
    let items = try container.mainContext.fetch(FetchDescriptor<CatalogItem>())
    #expect(items.count >= 40)
    #expect(Set(items.map(\.section)) == Set(CatalogSection.allCases))
    #expect(Set(items.map(\.status)) == Set(ItemStatus.allCases))
    #expect(items.contains { $0.year == .tba })
    #expect(items.contains { $0.year == ItemYear.none })
    #expect(items.contains { $0.section == .videogames && $0.region == .japan && $0.platform == "Nintendo Switch" })
    #expect(items.allSatisfy { $0.coverFileName == nil })
    #expect(items.flatMap(\.authors).filter { $0.lowercased().trimmingCharacters(in: .whitespaces) == "akira toriyama" }.count >= 3)
    for item in items { #expect(item.section.statuses.contains(item.status)) }
}
#endif

#if DEBUG
@MainActor @Test func showcaseSeedHasItsShows() throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    CatalogStore.seedShowcase(into: container.mainContext)
    try container.mainContext.save()
    let items = try container.mainContext.fetch(FetchDescriptor<CatalogItem>())
    let shows = items.filter { $0.section == .tvShows }
    #expect(shows.count == 4)
    let sample = try #require(shows.first { $0.title == "Sample Show" })
    #expect(sample.episodes.count == 13)
    #expect(sample.episodes.filter(\.watched).count == 6)
    #expect(sample.status == .watching)
    #expect(sample.tvmazeID == 90001)
    #expect(sample.tvShowStatus == "Running")
    #expect(sample.tvRuntime == 50)
    #expect(sample.tvNetwork == "Example Network")
    let seasonOne = sample.episodes.filter { $0.season == 1 }.sorted { $0.number < $1.number }
    #expect(seasonOne.first?.airDateISO == "2025-01-06")
    #expect(seasonOne.last?.airDateISO == "2025-03-10")
    #expect(sample.episodes.first { $0.code == EpisodeCode(season: 2, number: 1) }?.airDateISO == "2027-03-17")
    let caughtUp = try #require(shows.first { $0.title == "Caught Up Show" })
    #expect(caughtUp.episodes.filter { $0.season == 1 }.allSatisfy { $0.watched && $0.airDay != nil })
    #expect(shows.first { $0.title == "Unlinked Show" }?.tvmazeID == nil)
    #expect(shows.first { $0.title == "Finished Show" }?.tvShowStatus == "Ended")
    let movie = try #require(items.first { $0.title == "Example Movie" })
    #expect(movie.status == .upcoming)
    #expect(movie.releaseDay == ReleaseDay(year: 2027, month: 12, day: 18))
    #expect(items.first { $0.title == "Sample Book" }?.year == .tba)
    let racer = try #require(items.first { $0.title == "Example Racer" })
    #expect(racer.region == .ntsc && racer.platform == "Nintendo 3DS" && racer.status == .backlog)
    #expect(items.count == 8)
    for item in items { #expect(item.section.statuses.contains(item.status)) }
}
#endif
