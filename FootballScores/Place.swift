import Foundation

/// Where a team stands against the teams around it.
extension Standing {
    static func points(_ number: Int) -> String { number == 1 ? "1 point" : "\(number) points" }

    /// The two teams above and the two below, or the nearest five at either end of the table.
    func neighbours(in table: [Standing]) -> [Standing] {
        guard let index = table.firstIndex(where: { $0.id == id }) else { return [self] }
        let first = max(0, min(index - 2, table.count - 5))
        return Array(table[first..<min(first + 5, table.count)])
    }

    /// "1 point above the relegation places" in the lower half, or the gap to the top in the upper half.
    func place(in table: [Standing], lastSafeRank: Int?) -> String {
        guard table.count > 1 else { return Self.points(points) }
        if rank == 1 {
            let lead = points - table[1].points
            return lead > 0 ? "\(Self.points(lead)) clear at the top" : "Top, level on points with \(table[1].team.shortName)"
        }
        if let safe = lastSafeRank, table.count > safe {
            if rank > safe {
                let gap = table[safe - 1].points - points
                return gap > 0 ? "In the relegation places, \(Self.points(gap)) from safety" : "In the relegation places, level on points with safety"
            }
            if rank > table.count / 2 {
                let gap = points - table[safe].points
                return gap > 0 ? "\(Self.points(gap)) above the relegation places" : "Outside the relegation places, but level on points"
            }
        }
        let gap = table[0].points - points
        return gap > 0 ? "\(Self.points(gap)) behind \(table[0].team.shortName) at the top" : "Level on points with \(table[0].team.shortName) at the top"
    }
}
