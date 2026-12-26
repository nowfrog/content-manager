#if DEBUG
import Foundation
import UIKit
import ZIPFoundation

/// A made-up export for UI tests, which cannot drive the system file picker: three items,
/// one of them with a cover. With `-uiTestingImportFixtureCount <n>` it is n video games
/// instead, each with a cover, so that the import lasts long enough to be interrupted.
enum ImportFixture {
    private static var requestedCount: Int? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-uiTestingImportFixtureCount"),
              arguments.indices.contains(flag + 1) else { return nil }
        return Int(arguments[flag + 1])
    }

    static func write() throws -> URL {
        let bookID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        func path(_ id: UUID) -> String { "covers/\(id.uuidString).png" }
        func item(_ id: UUID, _ section: CatalogSection, _ title: String, _ status: ItemStatus,
                  cover: String? = nil) -> ArchivedItem {
            ArchivedItem(id: id, section: section.rawValue, title: title, year: .year(2001),
                         status: status.rawValue, notes: "", dateAdded: Date(timeIntervalSince1970: 1_700_000_000),
                         cover: cover, authors: [], series: "", volume: "", language: "", directors: [],
                         actors: [], platform: "", externalIDs: ArchivedItem.ExternalIDs())
        }
        var items = [
            item(bookID, .books, "Fixture Book", .read, cover: path(bookID)),
            item(UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                 .movies, "Fixture Movie", .watched),
            item(UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                 .videogames, "Fixture Game", .backlog),
        ]
        var size = CGSize(width: 200, height: 300)
        if let count = requestedCount {
            items = (1...count).map { number in
                let id = UUID()
                return item(id, .videogames, "Fixture Game \(number)", .backlog, cover: path(id))
            }
            size = CGSize(width: 400, height: 600)
        }
        let catalog = CatalogArchive(
            format: CatalogArchive.formatName, version: CatalogArchive.currentVersion, exportedAt: .now,
            items: items, issues: [])
        let cover = UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ImportFixture.zip")
        // Usually there is nothing to remove.
        try? FileManager.default.removeItem(at: url)
        let archive = try Archive(url: url, accessMode: .create)
        let entries = [("catalog.json", try catalog.encoded())]
            + items.compactMap { item in item.cover.map { ($0, cover) } }
        for (path, data) in entries {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return url
    }
}
#endif
