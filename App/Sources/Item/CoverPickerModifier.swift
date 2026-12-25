import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Asks where the cover comes from and hands over the chosen image's data.
    /// `isLoading` is true while that data is being read.
    func coverPicker(isPresented: Binding<Bool>, isLoading: Binding<Bool> = .constant(false),
                     onPick: @escaping @MainActor (Data) async -> Void) -> some View {
        modifier(CoverPickerModifier(isPresented: isPresented, isLoading: isLoading, onPick: onPick))
    }
}

private struct CoverPickerModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var isLoading: Bool
    let onPick: @MainActor (Data) async -> Void

    @State private var showsPhotos = false
    @State private var showsFiles = false
    @State private var photo: PhotosPickerItem?
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Cover", isPresented: $isPresented) {
                Button("Choose from Photos") { showsPhotos = true }
                Button("Choose from Files") { showsFiles = true }
            }
            .photosPicker(isPresented: $showsPhotos, selection: $photo, matching: .images)
            .onChange(of: photo) { _, picked in
                guard let picked else { return }
                photo = nil
                load {
                    guard let data = try await picked.loadTransferable(type: Data.self) else {
                        throw CoverError.notAnImage
                    }
                    return data
                }
            }
            .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.image]) { result in
                load {
                    let url = try result.get()
                    return try await Self.contents(of: url)
                }
            }
            .alert("Couldn't Load Image", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {} message: {
                Text(errorMessage ?? "")
            }
    }

    private func load(_ read: @escaping @MainActor () async throws -> Data) {
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                await onPick(try await read())
            } catch {
                // File errors come with readable text; the photo library's transfer errors do not.
                errorMessage = error is CoverError || (error as NSError).domain == NSCocoaErrorDomain
                    ? error.localizedDescription : "The image couldn't be loaded."
            }
        }
    }

    /// Reads a file outside the app's sandbox, off the main actor.
    private static func contents(of url: URL) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try Data(contentsOf: url)
        }.value
    }
}
