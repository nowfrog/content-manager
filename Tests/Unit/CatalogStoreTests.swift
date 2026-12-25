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

@MainActor @Test func unknownStatusReadsAsTheSectionsFirstStatus() {
    let game = CatalogItem(section: .videogames, title: "X")
    game.statusRaw = "not a status"
    #expect(game.status == .upcoming)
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
