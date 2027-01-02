import Testing
@testable import ContentManager

@MainActor
struct ReleaseTextTests {
    private func text(status: ItemStatus, year: ItemYear, day: String? = nil) -> String {
        let item = CatalogItem(section: .movies, title: "Example Movie")
        item.status = status
        item.year = year
        item.releaseDay = day.flatMap(ReleaseDay.init(iso:))
        return ReleaseText.text(for: item, today: ReleaseDay(iso: "2026-12-31")!)
    }

    @Test func upcomingWithADayShowsItAndTheCountdown() {
        #expect(text(status: .upcoming, year: .year(2027), day: "2027-12-18") == "18 Dec 2027 · in 352 days")
    }

    @Test func aPastDayNotYetCheckedShowsOnlyTheDay() {
        #expect(text(status: .upcoming, year: .year(2026), day: "2026-12-30") == "30 Dec 2026")
    }

    @Test func upcomingWithoutADayShowsTheYearOrTBA() {
        #expect(text(status: .upcoming, year: .year(2027)) == "2027")
        #expect(text(status: .upcoming, year: .tba) == "TBA")
        #expect(text(status: .upcoming, year: ItemYear.none) == "TBA")
    }

    @Test func otherStatusesShowTheYear() {
        #expect(text(status: .watched, year: .year(2027), day: "2027-12-18") == "2027")
        #expect(text(status: .didntWatch, year: ItemYear.none) == "")
    }
}
