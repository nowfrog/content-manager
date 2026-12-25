import Foundation
import OSLog
import ZIPFoundation

/// Reads an export zip. Entries are read from disk when asked for, never the whole file at once,
/// and nothing is ever extracted to a path taken from the archive.
struct ArchiveReader {
    private static let maxCatalogSize = 50 * 1024 * 1024
    private static let maxCoverSize = 30 * 1024 * 1024
    private static let logger = Logger(subsystem: "com.nowfrog.contentmanager", category: "transfer")

    private let archive: Archive
    private let entries: [String: Entry]
    private let decodedCatalog: CatalogArchive
    /// The cover paths that belong to the item naming them.
    private let coverPaths: Set<String>

    /// Opens the zip and reads its catalog. Throws `ArchiveError`.
    init(url: URL) throws {
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            // The message shown says nothing of what is wrong with the file.
            Self.logger.error("Could not open the zip: \(String(describing: error), privacy: .public)")
            throw ArchiveError.unreadable
        }
        // Looking each path up in the archive itself would rescan it every time.
        entries = Dictionary(archive.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        guard let entry = entries["catalog.json"] else { throw ArchiveError.notAnArchive }
        decodedCatalog = try CatalogArchive.decode(
            from: Self.data(of: entry, in: archive, limit: Self.maxCatalogSize))
        coverPaths = Set(decodedCatalog.items.compactMap { item in
            item.cover.flatMap { ImportPlan.isCover($0, of: item.id) ? $0 : nil }
        })
    }

    func catalog() throws -> CatalogArchive {
        decodedCatalog
    }

    /// The bytes of an item's cover. Any other path is refused.
    func coverData(at path: String) throws -> Data {
        guard coverPaths.contains(path), let entry = entries[path] else {
            Self.logger.error("No cover entry in the zip: \(path, privacy: .public)")
            throw ArchiveError.unreadable
        }
        return try Self.data(of: entry, in: archive, limit: Self.maxCoverSize)
    }

    private static func data(of entry: Entry, in archive: Archive, limit: Int) throws -> Data {
        guard entry.type == .file, entry.uncompressedSize <= UInt64(limit) else {
            logger.error("Not a file, or too large: \(entry.path, privacy: .public)")
            throw ArchiveError.unreadable
        }
        var data = Data()
        do {
            let checksum = try archive.extract(entry) { chunk in
                // The declared size can be false.
                guard data.count + chunk.count <= limit else { throw ArchiveError.unreadable }
                data.append(chunk)
            }
            guard checksum == entry.checksum else {
                logger.error("Checksum mismatch: \(entry.path, privacy: .public)")
                throw ArchiveError.unreadable
            }
        } catch {
            logger.error("Could not extract \(entry.path, privacy: .public): \(String(describing: error), privacy: .public)")
            throw ArchiveError.unreadable
        }
        return data
    }
}
