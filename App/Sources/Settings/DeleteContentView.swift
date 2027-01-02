import OSLog
import SwiftData
import SwiftUI

/// The words of the confirmation, which count the items.
enum DeleteContentText {
    static func title(_ count: Int) -> String {
        count == 1 ? "Delete 1 item?" : "Delete \(count) items?"
    }

    static func button(_ count: Int) -> String {
        count == 1 ? "Delete 1 Item" : "Delete \(count) Items"
    }
}

/// Deletes every item of the chosen sections, after asking.
struct DeleteContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.restartBrowsing) private var restartBrowsing
    @Query private var items: [CatalogItem]
    @State private var chosen: Set<CatalogSection> = []
    @State private var confirms = false
    @State private var failure: String?

    private var allChosen: Binding<Bool> {
        Binding(get: { chosen.count == CatalogSection.allCases.count },
                set: { chosen = $0 ? Set(CatalogSection.allCases) : [] })
    }

    var body: some View {
        let counts = items.reduce(into: [CatalogSection: Int]()) { $0[$1.section, default: 0] += 1 }
        let total = chosen.reduce(0) { $0 + counts[$1, default: 0] }
        List {
            Section {
                Toggle("All Sections", isOn: allChosen)
                    .accessibilityIdentifier("deletecontent.all")
            }
            Section {
                ForEach(CatalogSection.allCases) { section in
                    row(section, count: counts[section, default: 0])
                }
            }
            Section {
                Button("Delete", role: .destructive) { confirms = true }
                    .frame(maxWidth: .infinity)
                    .disabled(total == 0)
                    .accessibilityIdentifier("deletecontent.delete")
                    // On the button that asks, so the question opens from it.
                    .confirmationDialog(DeleteContentText.title(total), isPresented: $confirms,
                                        titleVisibility: .visible) {
                        Button(DeleteContentText.button(total), role: .destructive) { delete() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This can't be undone. Export your catalog first if you may want it back.")
                    }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Delete Content")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't Delete", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
               presenting: failure) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }

    private func row(_ section: CatalogSection, count: Int) -> some View {
        let isChosen = chosen.contains(section)
        return Button {
            chosen.formSymmetricDifference([section])
        } label: {
            HStack {
                Text(section.title).foregroundStyle(.primary)
                Spacer()
                Text(count, format: .number).foregroundStyle(.secondary)
                // Hidden rather than absent, so that the counts stay in line.
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(isChosen ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("deletecontent.section.\(section.rawValue)")
    }

    private func delete() {
        do {
            _ = try CatalogWiper.delete(sections: chosen, context: modelContext, coverStore: .shared)
            restartBrowsing()
            dismiss()
        } catch {
            Logger(subsystem: "com.nowfrog.contentmanager", category: "catalog")
                .error("Could not delete content: \(String(describing: error), privacy: .public)")
            failure = error.localizedDescription
        }
    }
}
