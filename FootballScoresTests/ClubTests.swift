import Testing
@testable import FootballScores

@MainActor
struct ClubTests {
    @Test func whiteTextIsReadableOnEveryClub() {
        #expect(Club.colors.count > 80)
        for id in Club.colors.keys { #expect(Club.contrastWithWhite(Club.rgb(for: id)) >= 4.5, "Team \(id)") }
    }

    @Test func unlistedClubsStillGetAReadableColour() {
        #expect(Club.contrastWithWhite(Club.rgb(for: "not a club")) >= 4.5)
    }

    @Test func whiteShirtsUseTheirSecondColour() {
        let fulham = Club.rgb(for: "370")
        #expect(fulham.red > fulham.green * 3)
    }

    @Test func skyBlueShirtsStayBlue() {
        let city = Club.rgb(for: "382")
        #expect(city.blue > 0.5 && city.blue > city.red * 2.5)
    }
}
