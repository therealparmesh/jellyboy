import Foundation

struct LiveTVProgramQueryResult: Decodable {
    let items: [LiveTVProgram]

    enum CodingKeys: String, CodingKey {
        case items = "Items"
    }
}

struct LiveTVProgram: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let overview: String?
    let startDate: String?
    let endDate: String?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case overview = "Overview"
        case startDate = "StartDate"
        case endDate = "EndDate"
    }

    var start: Date? { Self.date(from: startDate) }
    var end: Date? { Self.date(from: endDate) }

    func isAiring(at date: Date) -> Bool {
        guard let start, let end else { return false }
        return start <= date && date < end
    }

    func progress(at date: Date) -> Double {
        guard let start, let end, end > start else { return 0 }
        return min(max(date.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }

    private static func date(from value: String?) -> Date? {
        guard let value else { return nil }
        return (try? Date(value, strategy: .iso8601))
            ?? (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    static func samples(on date: Date) -> [LiveTVProgram] {
        let start = Calendar.current.startOfDay(for: date)
        let titles = ["Tiny News", "Moon Harbor", "Pixel Weather", "Night Signals"]
        return (0..<12).map { index in
            let begins = start.addingTimeInterval(Double(index) * 7_200)
            return LiveTVProgram(
                id: "demo-program-\(index)", name: titles[index % titles.count],
                overview: "Stories, places, and people from our fictional sample channel.",
                startDate: begins.ISO8601Format(), endDate: begins.addingTimeInterval(7_200).ISO8601Format()
            )
        }
    }
}
