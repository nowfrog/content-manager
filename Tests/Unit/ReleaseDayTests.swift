import Testing
import Foundation
@testable import ContentManager

private func day(_ iso: String) throws -> ReleaseDay {
    try #require(ReleaseDay(iso: iso))
}

@Test func isoParsesAndRejects() throws {
    let day = try #require(ReleaseDay(iso: "2027-12-18"))
    #expect(day.year == 2027 && day.month == 12 && day.day == 18)
    #expect(day.iso == "2027-12-18")
    for bad in ["2027-02-30", "27-1-1", ""] {
        #expect(ReleaseDay(iso: bad) == nil)
    }
    #expect(ReleaseDay(year: 2028, month: 2, day: 29) != nil)
    #expect(ReleaseDay(year: 2027, month: 2, day: 29) == nil)
    #expect(ReleaseDay(year: 2027, month: 13, day: 1) == nil)
    #expect(ReleaseDay(year: 2027, month: 1, day: 0) == nil)
    #expect(ReleaseDay(year: 2027, month: 1, day: 5)?.iso == "2027-01-05")
}

@Test func daysAcrossTheYear() throws {
    let lastDay = try day("2026-12-31")
    #expect(try day("2027-12-18").days(from: lastDay) == 352)
    #expect(try day("2027-03-17").days(from: lastDay) == 76)
    #expect(lastDay.days(from: try day("2027-03-17")) == -76)
    #expect(lastDay.days(from: lastDay) == 0)
}

@Test func releaseDayDisplayText() throws {
    #expect(try day("2027-12-18").displayText == "18 Dec 2027")
}

@Test func countdown() throws {
    let today = try day("2026-12-31")
    #expect(today.countdown(from: today) == "today")
    #expect(try day("2027-01-01").countdown(from: today) == "in 1 day")
    #expect(try day("2027-12-18").countdown(from: today) == "in 352 days")
    #expect(try day("2026-12-30").countdown(from: today) == "")
}

@Test func releaseDayOrderAndCoding() throws {
    #expect(try day("2026-12-31") < day("2027-01-01"))
    #expect(try day("2027-01-31") < day("2027-02-01"))
    let data = try JSONEncoder().encode([try day("2027-12-18")])
    #expect(String(decoding: data, as: UTF8.self) == #"["2027-12-18"]"#)
    #expect(try JSONDecoder().decode([ReleaseDay].self, from: data) == [try day("2027-12-18")])
    #expect(throws: (any Error).self) { try JSONDecoder().decode([ReleaseDay].self, from: Data(#"["2027-02-30"]"#.utf8)) }
}

@Test func todayIsTheLocalDay() throws {
    let now = try #require(ISO8601DateFormatter().date(from: "2027-01-01T11:30:00Z"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
    #expect(ReleaseDay.today(now: now, calendar: calendar) == (try day("2027-01-02")))
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    #expect(ReleaseDay.today(now: now, calendar: calendar) == (try day("2027-01-01")))
}
