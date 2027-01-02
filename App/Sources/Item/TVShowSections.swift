import SwiftData
import SwiftUI

/// Under the title of a TV show: the info line and the next episode.
struct TVShowHeader: View {
    let show: CatalogItem

    var body: some View {
        let info = ShowHeader.infoLine(for: show)
        let next = ShowHeader.nextPill(for: show, today: AppDay.today())
        VStack(spacing: 10) {
            if !info.isEmpty {
                Text(info)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("detail.tv.info")
            }
            if let next {
                Text(next)
                    .font(.subheadline.weight(.semibold))
                    // White text does not read well on this green.
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.green, in: .capsule)
                    .accessibilityIdentifier("detail.tv.next")
            }
        }
        .multilineTextAlignment(.center)
    }
}

/// A TV show's seasons and episodes with their ticks, or, for a show not linked to TVmaze,
/// the way to link it.
struct TVShowSeasons: View {
    let show: CatalogItem
    /// Called when a tick cannot be saved.
    let onSaveFailure: () -> Void

    @State private var showsLink = false

    var body: some View {
        let today = AppDay.today()
        let seasons = ShowProgress(show: show, today: today).seasons
        VStack(spacing: 24) {
            if show.tvmazeID == nil {
                Button("Link to TVmaze…", systemImage: "link") { showsLink = true }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("detail.tv.link")
            }
            if !seasons.isEmpty {
                VStack(spacing: 0) {
                    ForEach(seasons) { season in
                        if season.id != seasons.first?.id { Divider() }
                        seasonGroup(season, today: today)
                    }
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
            }
        }
        // Here rather than on the button, which goes away once the show is linked.
        .sheet(isPresented: $showsLink) {
            LinkShowView(show: show)
        }
    }

    private func seasonGroup(_ season: SeasonProgress, today: ReleaseDay) -> some View {
        DisclosureGroup(season.title) {
            ForEach(season.episodes) { episode in
                Divider()
                episodeRow(episode, today: today)
            }
        }
        .disclosureGroupStyle(SeasonDisclosureStyle(number: season.number) {
            let done = season.aired > 0 && season.watched == season.aired
            checkButton(done, label: "Season \(season.number) watched",
                        identifier: "detail.season.\(season.number).check") {
                ShowTicks.setSeason(season.number, of: show, watched: !done, today: today)
                save()
            }
            // Nothing to tick before the first episode is out.
            .disabled(season.aired == 0)
        })
    }

    private func episodeRow(_ episode: TVEpisode, today: ReleaseDay) -> some View {
        let code = episode.code.text
        return HStack(spacing: 12) {
            Text(code)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(episode.title)
                Text(episode.airDay?.displayText ?? "TBA")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            checkButton(episode.watched, label: "\(code) watched",
                        identifier: "detail.episode.\(code).check") {
                ShowTicks.setWatched(episode, !episode.watched, today: today)
                save()
            }
        }
        .padding(.vertical, 6)
    }

    private func checkButton(_ checked: Bool, label: String, identifier: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: checked ? "checkmark.circle.fill" : "checkmark.circle")
                .font(.title2)
                .foregroundStyle(checked ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func save() {
        guard let context = show.modelContext else { return }
        do {
            try context.save()
        } catch {
            context.rollback()
            onSaveFailure()
        }
    }
}

/// A season's heading with its own tick beside it. The system style would put the tick inside
/// the button that opens the season.
private struct SeasonDisclosureStyle<Check: View>: DisclosureGroupStyle {
    let number: Int
    @ViewBuilder let check: () -> Check

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    withAnimation { configuration.isExpanded.toggle() }
                } label: {
                    HStack {
                        configuration.label
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("detail.season.\(number)")
                check()
            }
            .padding(.vertical, 6)
            if configuration.isExpanded { configuration.content }
        }
    }
}

extension View {
    /// Asked after a show is set to Didn't Watch while some of its episodes are ticked.
    /// Dismissing the question keeps them.
    func clearTicksQuestion(isPresented: Binding<Bool>, of show: CatalogItem?,
                            onSaveFailure: @escaping () -> Void) -> some View {
        confirmationDialog("Also unmark all episodes?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Unmark Episodes", role: .destructive) {
                guard let show, let context = show.modelContext else { return }
                ShowTicks.clearTicks(of: show)
                do {
                    try context.save()
                } catch {
                    context.rollback()
                    onSaveFailure()
                }
            }
            // Not a cancel button: a popover leaves those out.
            Button("Keep Episodes") {}
        }
    }
}
