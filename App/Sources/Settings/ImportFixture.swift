#if DEBUG
import Foundation
import UIKit
import ZIPFoundation

/// A made-up export for UI tests, which cannot drive the system file picker: three items,
/// one of them with a cover.
enum ImportFixture {
    static func write() throws -> URL {
        let bookID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let coverPath = "covers/\(bookID.uuidString).png"
        func item(_ id: UUID, _ section: CatalogSection, _ title: String, _ status: ItemStatus,
                  cover: String? = nil) -> ArchivedItem {
            ArchivedItem(id: id, section: section.rawValue, title: title, year: .year(2001),
                         status: status.rawValue, notes: "", dateAdded: Date(timeIntervalSince1970: 1_700_000_000),
                         cover: cover, authors: [], series: "", volume: "", language: "", directors: [],
                         actors: [], platform: "", externalIDs: ArchivedItem.ExternalIDs())
        }
        let catalog = CatalogArchive(
            format: CatalogArchive.formatName, version: CatalogArchive.currentVersion, exportedAt: .now,
            items: [
                item(bookID, .books, "Fixture Book", .read, cover: coverPath),
                item(UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                     .movies, "Fixture Movie", .watched),
                item(UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                     .videogames, "Fixture Game", .backlog),
            ],
            issues: [])
        let size = CGSize(width: 200, height: 300)
        let cover = UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ImportFixture.zip")
        // Usually there is nothing to remove.
        try? FileManager.default.removeItem(at: url)
        let archive = try Archive(url: url, accessMode: .create)
        for (path, data) in [("catalog.json", try catalog.encoded()), (coverPath, cover)] {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return url
    }
}
#endif
