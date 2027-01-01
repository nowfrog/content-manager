import Foundation
import Testing
@testable import ContentManager

private let firstID = "11111111-1111-1111-1111-111111111111"
private let secondID = "22222222-2222-2222-2222-222222222222"

private func json(_ object: Any) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
}

/// An item with only the required keys, plus whatever the test sets.
private func item(_ values: [String: Any] = [:]) -> [String: Any] {
    var item: [String: Any] = [
        "id": firstID, "section": "books", "title": "Title", "status": "unread",
        "dateAdded": "2026-12-25T10:00:00Z",
    ]
    item.merge(values) { _, new in new }
    return item
}

private func catalogObject(items: [[String: Any]]) -> [String: Any] {
    ["format": "content-manager-catalog", "version": 1,
     "exportedAt": "2026-12-25T10:00:00Z", "items": items]
}

private func plan(_ items: [[String: Any]]) throws -> ImportPlan {
    ImportPlan.make(from: try CatalogArchive.decode(from: json(catalogObject(items: items))))
}

private func details(_ plan: ImportPlan) -> [String] { plan.issues.map(\.detail) }

// MARK: - Decoding

@Test func readsAVersionOneFile() throws {
    let archive = try CatalogArchive.decode(from: json(catalogObject(items: [item()])))

    #expect(archive.format == "content-manager-catalog")
    #expect(archive.version == 1)
    #expect(archive.exportedAt == Date(timeIntervalSince1970: 1_798_192_800))
    #expect(archive.issues.isEmpty)
    let decoded = try #require(archive.items.first)
    #expect(decoded.id == UUID(uuidString: firstID))
    #expect(decoded.year == ItemYear.none)
    #expect(decoded.notes == "")
    #expect(decoded.cover == nil)
    #expect(decoded.authors == [] && decoded.directors == [] && decoded.actors == [])
    #expect(decoded.series == "" && decoded.volume == "" && decoded.language == "" && decoded.platform == "")
    #expect(decoded.region == nil)
    #expect(decoded.externalIDs == ArchivedItem.ExternalIDs())
    #expect(decoded.tv == nil)
    #expect(decoded.releaseDate == nil)
    #expect(decoded.show == nil)
    #expect(decoded.episodes == [])
}

@Test func decodesTheYearForms() throws {
    let years: [(Any, ItemYear)] = [("TBA", .tba), (1999, .year(1999)), (NSNull(), ItemYear.none)]
    for (value, expected) in years {
        let archive = try CatalogArchive.decode(from: json(catalogObject(items: [item(["year": value])])))
        #expect(archive.items.first?.year == expected)
    }
}

@Test func rejectsVersionThree() throws {
    // Even with content this version cannot make sense of.
    let data = try json(["format": "content-manager-catalog", "version": 3, "things": []])
    #expect(throws: ArchiveError.newerVersion) { try CatalogArchive.decode(from: data) }
}

@Test func rejectsForeignJSON() throws {
    for object: [String: Any] in [["version": 1, "items": []], ["format": "other", "version": 1],
                                  ["format": "content-manager-catalog"]] {
        let data = try json(object)
        #expect(throws: ArchiveError.notAnArchive) { try CatalogArchive.decode(from: data) }
    }
    #expect(throws: ArchiveError.notAnArchive) { try CatalogArchive.decode(from: Data("[1]".utf8)) }
}

@Test func reportsDamagedCatalogsAsUnreadable() throws {
    let truncated = try json(catalogObject(items: [item()])).dropLast(10)
    #expect(throws: ArchiveError.unreadable) { try CatalogArchive.decode(from: Data(truncated)) }
    let badYear = try json(catalogObject(items: [item(["year": "soon"])]))
    #expect(throws: ArchiveError.unreadable) { try CatalogArchive.decode(from: badYear) }
}

@Test func archiveErrorsHaveTheirMessages() {
    #expect(ArchiveError.notAnArchive.errorDescription == "This isn't a Content Manager export.")
    #expect(ArchiveError.newerVersion.errorDescription
        == "This file was made by a newer version of Content Manager.")
    #expect(ArchiveError.unreadable.errorDescription == "Couldn't read this file.")
}

@Test func encodingKeepsEveryValue() throws {
    let show: [String: Any] = ["status": "Running", "runtime": 50, "network": "Example Network",
                               "tvmazeUpdated": 1_700_000_000]
    let episodes: [[String: Any]] = [
        ["tvmazeID": 11, "season": 1, "number": 1, "title": "Pilot", "airDate": "2026-01-05", "watched": true],
        ["season": 1, "number": 2, "title": "Second", "watched": false],
    ]
    let full = item([
        "section": "videogames", "year": "TBA", "status": "upcoming", "notes": "N",
        "cover": "covers/\(firstID).jpg", "authors": ["A"], "series": "S", "volume": "2",
        "language": "L", "directors": ["D"], "actors": ["C"], "platform": "P", "region": "japan",
        "externalIDs": ["tmdb": 1, "imdb": "tt2", "tvmaze": 3, "igdb": 4, "isbn": "5"],
        "tv": ["nextEpisode": "S01E18", "allAiredWatched": true],
        "releaseDate": "2027-12-18",
        "show": show, "episodes": episodes,
    ])
    var object = catalogObject(items: [full, item(["id": secondID])])
    object["version"] = 2
    object["issues"] = [["kind": "unmatched", "title": "T", "detail": "D", "itemID": firstID]]
    let original = try CatalogArchive.decode(from: json(object))

    let data = try original.encoded()

    #expect(try CatalogArchive.decode(from: data) == original)
    let written = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(written["exportedAt"] as? String == "2026-12-25T10:00:00Z")
    let items = try #require(written["items"] as? [[String: Any]])
    #expect(items[0]["year"] as? String == "TBA")
    #expect(items[1]["year"] is NSNull)
    #expect(items[1]["cover"] is NSNull)
    #expect(items[1]["region"] is NSNull)
    #expect(items[0]["releaseDate"] as? String == "2027-12-18")
    #expect((items[0]["episodes"] as? [Any])?.count == 2)
    #expect(original.items[0].show == ArchivedShow(status: "Running", runtime: 50, network: "Example Network",
                                                   tvmazeUpdated: 1_700_000_000))
    #expect(original.items[0].episodes == [
        ArchivedEpisode(tvmazeID: 11, season: 1, number: 1, title: "Pilot", airDate: "2026-01-05", watched: true),
        ArchivedEpisode(season: 1, number: 2, title: "Second", watched: false),
    ])
    #expect(original.issues.first?.itemID == UUID(uuidString: firstID))
}

// MARK: - Import plan

@Test func carriesEveryFieldIntoThePlan() throws {
    let planned = try #require(try plan([item([
        "section": "videogames", "year": 2001, "status": "played", "notes": "Note",
        "cover": "covers/\(firstID).png", "authors": ["A"], "series": "S", "volume": "2",
        "language": "L", "directors": ["D"], "actors": ["C"], "platform": "P", "region": "pal",
        "externalIDs": ["tmdb": 1, "imdb": "tt2", "tvmaze": 3, "igdb": 4, "isbn": "5"],
        "tv": ["nextEpisode": "S01E18", "allAiredWatched": true],
    ])]).items.first)

    #expect(planned.id == UUID(uuidString: firstID))
    #expect(planned.section == .videogames)
    #expect(planned.title == "Title")
    #expect(planned.year == .year(2001))
    #expect(planned.status == .played)
    #expect(planned.notes == "Note")
    #expect(planned.dateAdded == Date(timeIntervalSince1970: 1_798_192_800))
    #expect(planned.coverPath == "covers/\(firstID).png")
    #expect(planned.authors == ["A"])
    #expect(planned.series == "S")
    #expect(planned.volume == "2")
    #expect(planned.language == "L")
    #expect(planned.directors == ["D"])
    #expect(planned.actors == ["C"])
    #expect(planned.platform == "P")
    #expect(planned.region == .pal)
    #expect(planned.tmdbID == 1)
    #expect(planned.imdbID == "tt2")
    #expect(planned.tvmazeID == 3)
    #expect(planned.igdbID == 4)
    #expect(planned.isbn == "5")
    #expect(planned.tvNextEpisode == "S01E18")
    #expect(planned.tvAllAiredWatched)
}

@Test func normalizesTextAsTheEditorDoes() throws {
    let result = try plan([item([
        "title": "  A \n  Title ", "notes": "\n two  spaces \n", "series": " S  s ", "volume": " 1 ",
        "language": "  ", "platform": " P ", "authors": [" A  B ", "  "], "directors": [""],
        "actors": [" C "], "externalIDs": ["imdb": " ", "isbn": " 9 "], "tv": ["nextEpisode": ""],
    ])])
    let planned = try #require(result.items.first)

    #expect(planned.title == "A Title")
    #expect(planned.notes == "two  spaces")
    #expect(planned.series == "S s")
    #expect(planned.volume == "1")
    #expect(planned.language == "")
    #expect(planned.platform == "P")
    #expect(planned.authors == ["A B"])
    #expect(planned.directors == [])
    #expect(planned.actors == ["C"])
    #expect(planned.imdbID == nil)
    #expect(planned.isbn == "9")
    #expect(planned.tvNextEpisode == nil)
    #expect(planned.tvAllAiredWatched == false)
    #expect(result.issues.isEmpty)
}

@Test func skipsAnItemWithNoTitle() throws {
    let result = try plan([item(["title": " \n "])])

    #expect(result.items.isEmpty)
    #expect(details(result) == ["Skipped an item with no title"])
    #expect(result.issues.first?.kind == "import")
}

@Test func skipsAnUnknownSection() throws {
    let result = try plan([item(["section": "music"])])

    #expect(result.items.isEmpty)
    #expect(details(result) == ["Skipped 'Title': unknown section 'music'."])
    #expect(result.issues.first?.title == "Title")
}

@Test func replacesAnUnknownStatusWithTheSectionDefault() throws {
    let result = try plan([
        item(["status": "lost"]),
        item(["id": secondID, "section": "videogames", "year": 9999, "status": "watched"]),
    ])

    #expect(result.items.map(\.status) == [.unread, .upcoming])
    #expect(details(result) == [
        "Unknown status 'lost' for 'Title' — set to Unread.",
        "Unknown status 'watched' for 'Title' — set to Upcoming.",
    ])
}

@Test func ignoresARegionOutsideVideogames() throws {
    let result = try plan([item(["region": "pal"])])

    #expect(result.items.first?.region == nil)
    #expect(result.issues.isEmpty)
}

@Test func reportsAnUnknownRegion() throws {
    let result = try plan([item(["section": "videogames", "status": "backlog", "region": "moon"])])

    #expect(result.items.first?.region == nil)
    #expect(details(result) == ["Unknown region 'moon' for 'Title' — left empty."])
}

@Test func reportsAYearThatIsNotFourDigits() throws {
    let result = try plan([item(["year": 99])])

    #expect(result.items.first?.year == ItemYear.none)
    #expect(details(result) == ["Invalid year for 'Title' — left empty."])
}

@Test func skipsALaterDuplicateID() throws {
    let result = try plan([item(), item(["title": "Again"])])

    #expect(result.items.map(\.title) == ["Title"])
    #expect(details(result) == ["Skipped 'Again': another item in the file has the same id."])
}

@Test func keepsOnlyACoverThatBelongsToTheItem() throws {
    for path in ["covers/\(secondID).jpg", "../covers/\(firstID).jpg", "/covers/\(firstID).jpg",
                 "covers/../\(firstID).jpg", "covers/\(firstID)", "covers/\(firstID).jpg/x",
                 "covers/\(firstID).jpg\n", ""] {
        let result = try plan([item(["cover": path])])

        #expect(result.items.count == 1, "\(path)")
        #expect(result.items.first?.coverPath == nil, "\(path)")
        #expect(details(result) == ["Couldn't use the cover of 'Title'."], "\(path)")
    }
    let lowercased = "covers/\(firstID.lowercased()).webp"
    #expect(try plan([item(["cover": lowercased])]).items.first?.coverPath == lowercased)
}

@Test func keepsTheIssuesOfTheFileBeforeItsOwn() throws {
    var object = catalogObject(items: [item(["title": ""])])
    object["issues"] = [["kind": "unmatched", "title": "Show", "detail": "No match"]]
    let result = ImportPlan.make(from: try CatalogArchive.decode(from: json(object)))

    #expect(details(result) == ["No match", "Skipped an item with no title"])
    #expect(result.issues.first?.kind == "unmatched")
}

@Test func carriesReleaseDayShowAndEpisodesIntoThePlan() throws {
    func episode(_ number: Int, _ title: String, _ airDate: String) -> [String: Any] {
        ["season": 1, "number": number, "title": title, "airDate": airDate, "watched": true]
    }
    let result = try plan([
        item([
            "section": "tvShows", "status": "watching", "releaseDate": "2027-12-18",
            "show": ["status": "Ended"],
            "episodes": [episode(1, "First", "2026-01-05"), episode(2, "Undated", "soon"),
                         episode(1, "Again", "2026-02-02")],
        ]),
        item(["id": secondID, "episodes": [episode(1, "Not a show", "2026-01-05")]]),
    ])
    try #require(result.items.count == 2)

    #expect(result.items[0].releaseDay == ReleaseDay(year: 2027, month: 12, day: 18))
    #expect(result.items[0].show == ArchivedShow(status: "Ended"))
    #expect(result.items[0].episodes == [
        ImportPlan.PlannedEpisode(season: 1, number: 1, title: "First",
                                  airDate: ReleaseDay(year: 2026, month: 1, day: 5), watched: true),
        ImportPlan.PlannedEpisode(season: 1, number: 2, title: "Undated", airDate: nil, watched: true),
    ])
    #expect(result.items[1].releaseDay == nil)
    #expect(result.items[1].episodes.isEmpty)
    #expect(result.issues.isEmpty)
}

@Test func reportsAnInvalidReleaseDate() throws {
    let result = try plan([item(["releaseDate": "2027-02-30"])])

    #expect(result.items.count == 1)
    #expect(result.items.first?.releaseDay == nil)
    #expect(details(result) == ["Invalid release date for 'Title' — left empty."])
}

@Test func planIssuesNameTheirItem() throws {
    let kept = try plan([item([
        "section": "videogames", "year": 99, "status": "lost", "region": "moon",
        "cover": "elsewhere.jpg", "releaseDate": "soon",
    ])])
    #expect(kept.issues.count == 5)
    #expect(kept.issues.allSatisfy { $0.itemID == UUID(uuidString: firstID) })

    // An item that is not kept cannot be named.
    let skipped = try plan([item(), item(["title": "Again"]), item(["id": secondID, "section": "music"])])
    #expect(skipped.issues.count == 2)
    #expect(skipped.issues.allSatisfy { $0.itemID == nil })
}
