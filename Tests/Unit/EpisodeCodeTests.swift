import Testing
@testable import ContentManager

@Test func episodeCodeParses() {
    #expect(EpisodeCode("S01E18") == EpisodeCode(season: 1, number: 18))
    #expect(EpisodeCode("s1e2") == EpisodeCode(season: 1, number: 2))
    for bad in ["E18", "", "S01", "S01E", "SxxE01", "01E18"] {
        #expect(EpisodeCode(bad) == nil)
    }
}

@Test func episodeCodeText() {
    #expect(EpisodeCode(season: 1, number: 5).text == "S01E05")
    #expect(EpisodeCode(season: 1, number: 100).text == "S01E100")
    #expect(EpisodeCode(season: 12, number: 3).text == "S12E03")
}

@Test func episodeCodeOrdersBySeasonThenNumber() {
    let codes = [EpisodeCode(season: 2, number: 1), EpisodeCode(season: 1, number: 10), EpisodeCode(season: 1, number: 2)]
    #expect(codes.sorted() == [EpisodeCode(season: 1, number: 2), EpisodeCode(season: 1, number: 10),
                               EpisodeCode(season: 2, number: 1)])
}
