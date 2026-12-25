import CoreGraphics
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

enum CoverError: LocalizedError {
    case notAnImage
    case writeFailed
    case invalidName

    var errorDescription: String? {
        switch self {
        case .notAnImage: "Couldn't use this image."
        case .writeFailed: "The cover couldn't be saved."
        case .invalidName: "The cover file has an invalid name."
        }
    }
}

/// Cover images on disk: for each cover a resized JPEG `<uuid>.jpg` and its thumbnail `<uuid>_thumb.jpg`.
struct CoverStore: Sendable {
    static let maxPixelSize = 1000
    static let thumbnailPixelSize = 360
    private static let jpegQuality = 0.85
    private static let logger = Logger(subsystem: "com.nowfrog.contentmanager", category: "covers")

    /// The app's covers, in Application Support/Covers.
    static let shared = CoverStore(directory: sharedDirectory)

    #if DEBUG
    /// Where covers go while the catalog is in memory, so that they never join the real ones.
    static let uiTestingDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("UITestingCovers", isDirectory: true)
    #endif

    private static var sharedDirectory: URL {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTestingInMemoryStore") { return uiTestingDirectory }
        #endif
        return URL.applicationSupportDirectory.appendingPathComponent("Covers", isDirectory: true)
    }

    private let directory: URL

    init(directory: URL) {
        self.directory = directory
    }

    /// Stores a resized copy of the image and its thumbnail, and returns the file name of the main one.
    func save(imageData: Data) throws -> String {
        let main = try Self.jpeg(from: imageData, maxPixelSize: Self.maxPixelSize)
        let thumbnail = try Self.jpeg(from: imageData, maxPixelSize: Self.thumbnailPixelSize)
        let fileName = "\(UUID().uuidString).jpg"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try main.write(to: path(for: fileName, thumbnail: false), options: .atomic)
            try thumbnail.write(to: path(for: fileName, thumbnail: true), options: .atomic)
        } catch {
            Self.logger.error("Could not write cover: \(error.localizedDescription, privacy: .public)")
            // Do not leave half a cover behind; the write failure is what gets reported.
            try? delete(fileName: fileName)
            throw CoverError.writeFailed
        }
        return fileName
    }

    /// Where a cover is stored; nil if the name is not one that `save` makes.
    func url(for fileName: String, thumbnail: Bool) -> URL? {
        Self.isValid(fileName) ? path(for: fileName, thumbnail: thumbnail) : nil
    }

    /// Removes the cover and its thumbnail. Files that are already gone are not an error.
    func delete(fileName: String) throws {
        // Anything else could name the covers directory itself or a file outside it.
        guard Self.isValid(fileName) else { throw CoverError.invalidName }
        var failure: (any Error)?
        for thumbnail in [false, true] {
            do {
                try FileManager.default.removeItem(at: path(for: fileName, thumbnail: thumbnail))
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
    }

    /// Deletes the covers, thumbnails included, whose names are not in `used`. Files that
    /// `save` does not make are left alone.
    func deleteAll(except used: Set<String>) throws {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch CocoaError.fileReadNoSuchFile {
            return
        }
        for name in names {
            let main = name.replacing("_thumb.jpg", with: ".jpg")
            guard Self.isValid(main), !used.contains(main) else { continue }
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private static func isValid(_ fileName: String) -> Bool {
        fileName.wholeMatch(of: /[A-F0-9-]{36}\.jpg/.ignoresCase()) != nil
    }

    private func path(for fileName: String, thumbnail: Bool) -> URL {
        guard thumbnail else { return directory.appendingPathComponent(fileName) }
        let name = fileName as NSString
        return directory.appendingPathComponent("\(name.deletingPathExtension)_thumb.\(name.pathExtension)")
    }

    /// Downsamples (never upscales), applies the EXIF orientation and flattens transparency onto white.
    private static func jpeg(from data: Data, maxPixelSize: Int) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw CoverError.notAnImage }

        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw CoverError.writeFailed }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)

        let output = NSMutableData()
        guard let flattened = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CoverError.writeFailed }
        let properties = [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary
        CGImageDestinationAddImage(destination, flattened, properties)
        guard CGImageDestinationFinalize(destination) else { throw CoverError.writeFailed }
        return output as Data
    }
}
