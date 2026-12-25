import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum CoverError: LocalizedError {
    case notAnImage
    case writeFailed
    case invalidFileName

    var errorDescription: String? {
        switch self {
        case .notAnImage: "Couldn't use this image."
        case .writeFailed: "The cover couldn't be saved."
        case .invalidFileName: "The cover file has an invalid name."
        }
    }
}

/// Cover images on disk: for each cover a resized JPEG `<uuid>.jpg` and its thumbnail `<uuid>_thumb.jpg`.
struct CoverStore: Sendable {
    static let maxPixelSize = 1000
    static let thumbnailPixelSize = 360
    private static let jpegQuality = 0.85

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
            try main.write(to: url(for: fileName, thumbnail: false), options: .atomic)
            try thumbnail.write(to: url(for: fileName, thumbnail: true), options: .atomic)
        } catch {
            // Do not leave half a cover behind; the write failure is what gets reported.
            try? delete(fileName: fileName)
            throw CoverError.writeFailed
        }
        return fileName
    }

    func url(for fileName: String, thumbnail: Bool) -> URL {
        guard thumbnail else { return directory.appendingPathComponent(fileName) }
        let name = fileName as NSString
        return directory.appendingPathComponent("\(name.deletingPathExtension)_thumb.\(name.pathExtension)")
    }

    /// Removes the cover and its thumbnail. Files that are already gone are not an error.
    func delete(fileName: String) throws {
        // "" or "." would resolve to the covers directory itself, ".." or "/" could leave it.
        guard !fileName.isEmpty, fileName != ".", !fileName.contains(".."), !fileName.contains("/") else {
            throw CoverError.invalidFileName
        }
        for thumbnail in [false, true] {
            do {
                try FileManager.default.removeItem(at: url(for: fileName, thumbnail: thumbnail))
            } catch CocoaError.fileNoSuchFile {
                continue
            }
        }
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
