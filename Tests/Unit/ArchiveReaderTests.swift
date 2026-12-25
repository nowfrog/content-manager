import Foundation
import Testing
import ZIPFoundation
@testable import ContentManager

private let itemID = "11111111-1111-1111-1111-111111111111"
private let otherID = "22222222-2222-2222-2222-222222222222"

private func catalogJSON(cover: String?, version: Int = 1) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
        "format": "content-manager-catalog", "version": version,
        "exportedAt": "2026-12-25T10:00:00Z",
        "items": [[
            "id": itemID, "section": "books", "title": "Title", "status": "unread",
            "dateAdded": "2026-12-25T10:00:00Z", "cover": cover ?? NSNull(),
        ] as [String: Any]],
    ])
}

/// A zip with the given entries, in a temporary file.
private func makeZip(_ entries: [(path: String, data: Data)]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
    let archive = try Archive(url: url, accessMode: .create)
    for (path, data) in entries {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                             compressionMethod: .deflate) { position, size in
            data.subdata(in: Int(position)..<Int(position) + size)
        }
    }
    return url
}

private func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }

@Test func readsTheCatalogAndACover() throws {
    let path = "covers/\(itemID).jpg"
    let cover = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0) })
    let url = try makeZip([("catalog.json", catalogJSON(cover: path)), (path, cover)])
    defer { remove(url) }

    let reader = try ArchiveReader(url: url)

    #expect(try reader.catalog().items.map(\.title) == ["Title"])
    #expect(try reader.coverData(at: path) == cover)
}

@Test func rejectsCoverPathsThatAreNotTheItemsOwn() throws {
    for path in ["../covers/x.jpg", "/covers/x.jpg", "covers/\(otherID).jpg",
                 "../covers/\(itemID).jpg", "/covers/\(itemID).jpg"] {
        // Both the catalog and the zip have the path, so only the rule can refuse it.
        let url = try makeZip([("catalog.json", catalogJSON(cover: path)), (path, Data("x".utf8))])
        defer { remove(url) }
        let reader = try ArchiveReader(url: url)

        #expect(throws: ArchiveError.unreadable, "\(path)") { try reader.coverData(at: path) }
    }
}

@Test func rejectsAnEntryNoItemNames() throws {
    let path = "covers/\(itemID).jpg"
    let url = try makeZip([("catalog.json", catalogJSON(cover: nil)), (path, Data("x".utf8))])
    defer { remove(url) }
    let reader = try ArchiveReader(url: url)

    #expect(throws: ArchiveError.unreadable) { try reader.coverData(at: path) }
    #expect(throws: ArchiveError.unreadable) { try reader.coverData(at: "catalog.json") }
}

@Test func reportsAMissingCover() throws {
    let path = "covers/\(itemID).jpg"
    let url = try makeZip([("catalog.json", catalogJSON(cover: path))])
    defer { remove(url) }
    let reader = try ArchiveReader(url: url)

    #expect(throws: ArchiveError.unreadable) { try reader.coverData(at: path) }
}

@Test func refusesACoverOverTheSizeLimit() throws {
    let path = "covers/\(itemID).jpg"
    let url = try makeZip([("catalog.json", catalogJSON(cover: path)),
                           (path, Data(count: 30 * 1024 * 1024 + 1))])
    defer { remove(url) }
    let reader = try ArchiveReader(url: url)

    #expect(throws: ArchiveError.unreadable) { try reader.coverData(at: path) }
}

@Test func refusesACatalogOverTheSizeLimit() throws {
    var data = try catalogJSON(cover: nil)
    data.append(Data(repeating: UInt8(ascii: " "), count: 50 * 1024 * 1024))
    let url = try makeZip([("catalog.json", data)])
    defer { remove(url) }

    #expect(throws: ArchiveError.unreadable) { try ArchiveReader(url: url).catalog() }
}

@Test func aZipWithoutACatalogIsNotAnArchive() throws {
    let url = try makeZip([("readme.txt", Data("hello".utf8))])
    defer { remove(url) }

    #expect(throws: ArchiveError.notAnArchive) { try ArchiveReader(url: url).catalog() }
}

@Test func aNewerCatalogIsReported() throws {
    let url = try makeZip([("catalog.json", catalogJSON(cover: nil, version: 2))])
    defer { remove(url) }

    #expect(throws: ArchiveError.newerVersion) { try ArchiveReader(url: url).catalog() }
}

@Test func damagedFilesAreUnreadable() throws {
    let whole = try makeZip([("catalog.json", catalogJSON(cover: nil))])
    let damaged = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
    defer { remove(whole); remove(damaged) }

    for data in [try Data(contentsOf: whole).dropLast(30), Data("not a zip".utf8), Data()] {
        try Data(data).write(to: damaged)
        #expect(throws: ArchiveError.unreadable) { try ArchiveReader(url: damaged).catalog() }
    }
    remove(damaged)
    #expect(throws: ArchiveError.unreadable) { try ArchiveReader(url: damaged).catalog() }
}
