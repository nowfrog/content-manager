import Foundation
import SwiftData
import Testing
@testable import ContentManager

/// A runner over the three-item fixture and an empty catalog with its own covers directory.
@MainActor private final class Fixture {
    let container: ModelContainer
    let directory: URL
    private(set) var importersMade = 0
    private(set) var runner: ImportRunner!

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let covers = CoverStore(directory: directory)
        // Read at once: the fixture's file has a fixed name.
        let reader = try ArchiveReader(url: ImportFixture.write())
        runner = ImportRunner(reader: reader, mode: .merge) { [unowned self] in
            importersMade += 1
            return CatalogImporter(context: ModelContext(container), coverStore: covers)
        }
    }

    func finish() async throws -> ImportSummary {
        while runner.result == nil { try await Task.sleep(for: .milliseconds(10)) }
        return try #require(runner.result).get()
    }

    func itemCount() throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<CatalogItem>())
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor @Test(.timeLimit(.minutes(1))) func startTwiceRunsOnce() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }

    fixture.runner.start()
    fixture.runner.start()
    let summary = try await fixture.finish()

    #expect(fixture.importersMade == 1)
    #expect(summary.added == 3)
    #expect(try fixture.itemCount() == 3)
    #expect(fixture.runner.fraction == 1)
}

@MainActor @Test(.timeLimit(.minutes(1))) func startAfterFinishDoesNothing() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    fixture.runner.start()
    _ = try await fixture.finish()

    fixture.runner.start()
    // Time enough for a second run of three items.
    try await Task.sleep(for: .seconds(1))
    let summary = try await fixture.finish()

    #expect(fixture.importersMade == 1)
    #expect(summary.added == 3)
    #expect(try fixture.itemCount() == 3)
}
