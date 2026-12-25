import Testing
import Foundation
@testable import ContentManager

@Test func yearParsing() {
    #expect(ItemYear.parse("2027") == .year(2027))
    #expect(ItemYear.parse(" tba ") == .tba)
    #expect(ItemYear.parse("TBA") == .tba)
    #expect(ItemYear.parse("") == ItemYear.none)
    #expect(ItemYear.parse("   ") == ItemYear.none)
    for bad in ["20 25", "abc", "12345", "999", "0000", "2025.0"] {
        #expect(ItemYear.parse(bad) == nil)
    }
}

@Test func yearOrdering() {
    let sorted = [ItemYear.none, .tba, .year(2030), .year(1999)].sorted()
    #expect(sorted == [.year(1999), .year(2030), .tba, ItemYear.none])
}

@Test func yearDisplayText() {
    #expect(ItemYear.none.displayText == "")
    #expect(ItemYear.year(2027).displayText == "2027")
    #expect(ItemYear.tba.displayText == "TBA")
}
