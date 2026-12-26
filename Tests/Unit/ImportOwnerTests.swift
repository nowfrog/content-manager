import Foundation
import SwiftData
import Testing
@testable import ContentManager

/// An owner, the three-item fixture and an empty catalog with its own covers directory.
@MainActor private struct Fixture {
    let owner = ImportOwner()
    let container: ModelContainer
    let directory: URL

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    func begin(_ mode: ImportMode) throws -> Bool {
        // Read at once: the fixture's file has a fixed name.
        let archive = try PickedArchive(url: ImportFixture.write())
        return owner.begin(archive, mode: mode, container: container,
                           coverStore: CoverStore(directory: directory))
    }

    /// Waits for the end of the run, which nothing here starts.
    func finish() async throws {
        let runner = try #require(owner.job).runner
        while runner.result == nil { try await Task.sleep(for: .milliseconds(10)) }
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor @Test(.timeLimit(.minutes(1))) func beginStartsTheImportWithoutAnyScreen() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }

    #expect(try fixture.begin(.merge))
    try await fixture.finish()

    #expect(fixture.owner.runsStarted == 1)
    #expect(try #require(fixture.owner.job?.runner.result).get().added == 3)
}

@MainActor @Test(.timeLimit(.minutes(1))) func refusesASecondImportUntilTheFirstIsDismissed() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }

    #expect(try fixture.begin(.merge))
    let first = try #require(fixture.owner.job).id
    #expect(try !fixture.begin(.merge))
    try await fixture.finish()
    #expect(try !fixture.begin(.merge))

    #expect(fixture.owner.job?.id == first)
    #expect(fixture.owner.runsStarted == 1)
    fixture.owner.job = nil
    #expect(try fixture.begin(.merge))
}

@MainActor @Test(.timeLimit(.minutes(1))) func aDismissedReplaceIsReportedOnce() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    #expect(try fixture.begin(.replace))
    try await fixture.finish()
    #expect(!fixture.owner.takeCatalogReplaced())

    fixture.owner.job = nil

    #expect(fixture.owner.takeCatalogReplaced())
    #expect(!fixture.owner.takeCatalogReplaced())
}

@MainActor @Test(.timeLimit(.minutes(1))) func aDismissedMergeReplacesNothing() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    #expect(try fixture.begin(.merge))
    try await fixture.finish()

    fixture.owner.job = nil

    #expect(!fixture.owner.takeCatalogReplaced())
}
