import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import ContentManager

/// A store in its own temporary directory, not created in advance.
private func makeStore() -> (CoverStore, URL) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    return (CoverStore(directory: dir), dir)
}

@MainActor private func makePNG(width: Int, height: Int, transparent: Bool = false) -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = !transparent
    let size = CGSize(width: width, height: height)
    return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
        UIColor.red.setFill()
        // With transparency only the centre is painted, so the corners stay clear.
        let rect = CGRect(origin: .zero, size: size)
        context.fill(transparent ? rect.insetBy(dx: size.width / 4, dy: size.height / 4) : rect)
    }
}

private func inspect(_ url: URL) throws -> (type: String, width: Int, height: Int) {
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let type = try #require(CGImageSourceGetType(source)) as String
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    return (type, image.width, image.height)
}

@MainActor @Test func resizesLargeImage() throws {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let name = try store.save(imageData: makePNG(width: 6000, height: 4000))

    #expect(name.hasSuffix(".jpg"))
    #expect(UUID(uuidString: String(name.dropLast(4))) != nil)
    let main = try inspect(store.url(for: name, thumbnail: false))
    let thumb = try inspect(store.url(for: name, thumbnail: true))
    #expect(main.type == UTType.jpeg.identifier)
    #expect(thumb.type == UTType.jpeg.identifier)
    #expect(max(main.width, main.height) == 1000)
    #expect(max(thumb.width, thumb.height) == 360)
    #expect(main.width > main.height)
    #expect(store.url(for: name, thumbnail: true).lastPathComponent == name.dropLast(4) + "_thumb.jpg")
}

@MainActor @Test func keepsSmallImageSize() throws {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let name = try store.save(imageData: makePNG(width: 300, height: 450))

    let main = try inspect(store.url(for: name, thumbnail: false))
    #expect(main.width == 300 && main.height == 450)
}

@MainActor @Test func flattensTransparency() throws {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let name = try store.save(imageData: makePNG(width: 200, height: 300, transparent: true))

    let image = try #require(UIImage(contentsOfFile: store.url(for: name, thumbnail: false).path))
    let cgImage = try #require(image.cgImage)
    // The clear corner must have become white.
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = try #require(CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let corner = try #require(cgImage.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)))
    context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    #expect(pixel[0] > 240 && pixel[1] > 240 && pixel[2] > 240)
}

@Test func rejectsNonImageData() {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(throws: CoverError.notAnImage) {
        try store.save(imageData: Data("hello".utf8))
    }
}

@MainActor @Test func reportsWriteFailure() throws {
    // A regular file where the directory should be makes every write fail.
    let (store, dir) = makeStore()
    try Data().write(to: dir)
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(throws: CoverError.writeFailed) {
        try store.save(imageData: makePNG(width: 30, height: 45))
    }
}

@MainActor @Test func deleteRemovesBothFiles() throws {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let name = try store.save(imageData: makePNG(width: 300, height: 450))
    try store.delete(fileName: name)

    #expect(!FileManager.default.fileExists(atPath: store.url(for: name, thumbnail: false).path))
    #expect(!FileManager.default.fileExists(atPath: store.url(for: name, thumbnail: true).path))
}

@MainActor @Test func deleteRejectsEmptyName() throws {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let name = try store.save(imageData: makePNG(width: 30, height: 45))

    for invalid in ["", ".", "..", "../\(dir.lastPathComponent)", "sub/\(name)"] {
        #expect(throws: CoverError.invalidFileName) {
            try store.delete(fileName: invalid)
        }
    }
    #expect(FileManager.default.fileExists(atPath: store.url(for: name, thumbnail: false).path))
    #expect(FileManager.default.fileExists(atPath: store.url(for: name, thumbnail: true).path))
}

@Test func deleteMissingFileDoesNotThrow() throws {
    let (store, _) = makeStore()
    try store.delete(fileName: "\(UUID().uuidString).jpg")
}

@MainActor @Test func coverLoaderReadsSavedFileAndReturnsNilWhenMissing() throws {
    let (store, dir) = makeStore()
    defer { try? FileManager.default.removeItem(at: dir) }
    let name = try store.save(imageData: makePNG(width: 300, height: 450))

    let image = CoverLoader.load(store.url(for: name, thumbnail: true), maxPixelSize: 360)
    #expect(image?.cgImage?.height == 360)
    #expect(CoverLoader.load(dir.appendingPathComponent("missing.jpg"), maxPixelSize: 360) == nil)
}
