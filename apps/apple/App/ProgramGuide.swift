import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Only locally defined stations can produce remote commands. XML supplies listings only.
enum TokyoStation: Int, Codable, CaseIterable, Sendable {
    case nhk = 1, education = 2, ntv = 4, asahi, tbs, tokyo, fuji, mx

    var source: (id: String, name: String) {
        switch self {
        case .nhk: ("10758", "NHK東京 総合")
        case .education: ("10810", "NHK東京 教育")
        case .ntv: ("10752", "日本テレビ")
        case .asahi: ("10805", "テレビ朝日")
        case .tbs: ("10693", "TBS")
        case .tokyo: ("10736", "テレビ東京")
        case .fuji: ("10816", "フジテレビ")
        case .mx: ("10769", "TOKYO MX")
        }
    }
}

struct Listing: Equatable, Codable, Sendable, Identifiable {
    struct Details: Equatable, Codable, Sendable {
        var subtitle: String?
        var summary: String?
        var categories: [String] = []
        var cast: [String] = []
    }

    var id: String { reminderID }
    var reminderID: String { "guide.\(station.rawValue).\(Int(start.timeIntervalSince1970))" }

    func alerts(at now: Date) -> [(id: String, date: Date)] {
        [300, 0].compactMap { seconds in
            let date = start.addingTimeInterval(-Double(seconds))
            return date > now ? ("\(reminderID).\(seconds)", date) : nil
        }
    }

    let station: TokyoStation
    let title: String
    let start: Date
    let end: Date
    var details: Details? = nil // Older reminders contain only the schedule.

    // Some schedules extend the last slot to the end of the feed (~20 hours).
    // This is a display heuristic only. Keep the original dates for scheduling.
    var hasUsableEnd: Bool {
        let seconds = end.timeIntervalSince(start)
        return seconds > 0 && seconds < 18 * 3600
    }

    var durationLabel: String? {
        guard hasUsableEnd else { return nil }
        return "\(Int(ceil(end.timeIntervalSince(start) / 60)))分"
    }

    func remainingLabel(at now: Date) -> String? {
        guard live(at: now) else { return nil }
        guard hasUsableEnd else { return "終了時刻不明" }
        return "残り約\(Int(ceil(end.timeIntervalSince(now) / 60)))分"
    }

    func timingLabel(at now: Date) -> String? {
        guard end > start else { return nil }
        if now < start {
            let seconds = start.timeIntervalSince(now)
            guard seconds <= 86400 else { return nil }
            if seconds < 60 { return "まもなく開始" }
            let minutes = Int(ceil(seconds / 60))
            let hours = minutes / 60
            let time = (hours > 0 ? "\(hours)時間" : "") + (minutes % 60 > 0 ? "\(minutes % 60)分" : "")
            return "開始まで約\(time)"
        }
        guard hasUsableEnd, let remaining = remainingLabel(at: now) else { return nil }
        let elapsed = Int(now.timeIntervalSince(start) / 60)
        return elapsed == 0 ? "放送開始直後 ・ \(remaining)" : "\(elapsed)分経過 ・ \(remaining)"
    }

    // Explain explicit guide symbols only. Never infer credits or genre from prose.
    var symbolLabels: [String] {
        let symbols = [
            ("字", "字幕"), ("解", "解説放送"), ("手", "手話"), ("二", "二か国語"),
            ("多", "音声多重"), ("吹", "吹き替え"), ("デ", "データ放送"),
            ("新", "新番組"), ("終", "最終回"), ("再", "再放送"), ("生", "生放送")
        ]
        return symbols.compactMap { mark, label in
            title.contains("[\(mark)]") || title.contains("［\(mark)］") ? label : nil
        }
    }

    var broadcastTime: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = GuideTime.tokyo
        let day = start.formatted(Date.VerbatimFormatStyle(
            format: "\(month: .twoDigits)/\(day: .twoDigits)", timeZone: GuideTime.tokyo, calendar: calendar))
        guard hasUsableEnd else { return "\(day) \(GuideTime.display(start))開始（日本時間）・終了時刻不明" }
        let next = calendar.isDate(start, inSameDayAs: end) ? "" : "翌"
        return "\(day) \(GuideTime.display(start))〜\(next)\(GuideTime.display(end))（日本時間）"
    }

    func live(at date: Date) -> Bool { start <= date && date < end }
}

struct StationSchedule {
    let live: Listing?
    let upcoming: [Listing]

    static func needsRefresh(_ listings: [Listing], updated: Date?, at now: Date) -> Bool {
        guard let updated, updated <= now, now.timeIntervalSince(updated) < 3 * 3600 else { return true }
        return !listings.contains { $0.live(at: now) }
    }

    static func hasData(_ listings: [Listing], at now: Date) -> Bool {
        let cutoff = now.addingTimeInterval(24 * 3600)
        return listings.contains { $0.end > now && $0.start < cutoff }
    }

    // GuideXML returns listings in start order. Include shows that begin
    // inside the window even if they end beyond it.
    init(_ listings: [Listing], station: TokyoStation, at now: Date) {
        let shows = listings.filter { $0.station == station }
        let current = shows.first { $0.live(at: now) }
        let cutoff = now.addingTimeInterval(24 * 3600)
        live = current
        upcoming = shows.filter { $0.start >= (current?.end ?? now) && $0.start < cutoff }
    }
}

struct GuideSearch: Hashable {
    enum Period: String, CaseIterable {
        case all = "24時間"
        case live = "放送中"
        case upcoming = "これから"
    }

    var query = ""
    var station: TokyoStation?
    var period: Period = .all

    var hasFilters: Bool { station != nil || period != .all }
    var isEmpty: Bool { query.allSatisfy(\.isWhitespace) && !hasFilters }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "ja_JP"))
            .filter { !$0.isWhitespace }
    }

    func results(in listings: [Listing], at now: Date) -> [Listing] {
        guard !isEmpty else { return [] }
        let terms = query.split(whereSeparator: \.isWhitespace).map { Self.normalized(String($0)) }
        let cutoff = now + 86400
        return listings.filter { show in
            guard show.end > now, show.start < cutoff, show.start < show.end,
                  station == nil || show.station == station else { return false }
            if period == .live && !show.live(at: now) { return false }
            if period == .upcoming && show.start <= now { return false }
            if terms.isEmpty { return true }

            let fields = [show.title, show.details?.subtitle, show.details?.summary].compactMap { $0 }
                + (show.details?.cast ?? []) + (show.details?.categories ?? [])
            let searchable = fields.map(Self.normalized)
            return terms.allSatisfy { term in searchable.contains { $0.contains(term) } }
        }.sorted {
            if $0.start == $1.start { return $0.station.rawValue < $1.station.rawValue }
            return $0.start < $1.start
        }
    }
}

// A shared time axis keeps simultaneous starts aligned across stations. Stretch
// dense intervals for short programs instead of drawing overlapping tap targets.
struct GuideGrid {
    struct Slot: Identifiable {
        let show: Listing
        let top: CGFloat
        let height: CGFloat
        var id: String { show.id }

        func labelOffset(hiddenHeight: CGFloat, labelHeight: CGFloat) -> CGFloat {
            max(0, min(hiddenHeight, height - labelHeight))
        }
    }

    let ticks: [Date]
    let positions: [Date: CGFloat]
    let columns: [[Slot]]
    let height: CGFloat

    init(_ listings: [Listing], at now: Date, minimumHeight: CGFloat = 56) {
        let cutoff = now + 86400
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = GuideTime.tokyo
        let hour = calendar.dateInterval(of: .hour, for: now)!.end
        let marks = [now] + (0..<24).map { hour + Double($0) * 3600 }.filter { $0 < cutoff }
        ticks = marks

        var boundaries = Set(marks + [cutoff])
        var constraints: [Date: [Date]] = [:]
        for (start, end) in zip(marks, marks.dropFirst() + [cutoff]) {
            constraints[end, default: []].append(start)
        }
        let stations = TokyoStation.allCases.map { station -> [Listing] in
            let schedule = StationSchedule(listings, station: station, at: now)
            var result: [Listing] = []
            for show in [schedule.live].compactMap({ $0 }) + schedule.upcoming {
                let start = max(now, show.start)
                let end = min(cutoff, show.end)
                guard end > start, start >= (result.last?.end ?? now) else { continue }
                boundaries.insert(start)
                boundaries.insert(end)
                constraints[end, default: []].append(start)
                result.append(show)
            }
            return result
        }

        var previous = now
        var y: CGFloat = 0
        var offsets: [Date: CGFloat] = [:]
        for date in boundaries.sorted() {
            y += CGFloat(date.timeIntervalSince(previous) / 3600) * minimumHeight * 3
            for start in constraints[date] ?? [] {
                y = max(y, offsets[start, default: 0] + minimumHeight)
            }
            offsets[date] = y
            previous = date
        }
        positions = offsets
        height = y
        columns = stations.map { shows in
            shows.map { show in
                let top = offsets[max(now, show.start)]!
                let bottom = offsets[min(cutoff, show.end)]!
                return Slot(show: show, top: top, height: show.hasUsableEnd ? bottom - top : minimumHeight)
            }
        }
    }
}

enum GuideError: Error {
    case inconsistentClock
}

enum GuideTime {
    static let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    static func dayLabel(_ date: Date, relativeTo now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        return calendar.isDate(date, inSameDayAs: now) ? "今日" : "明日"
    }

    static func display(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: tokyo, calendar: Calendar(identifier: .gregorian)))
    }

    // EPG.pw has labelled UTC+8 wall times as +0000 in its Japan feed.
    // Never shift an already correct feed. Require independent reference shows
    // and refuse ambiguous data instead of guessing which channel is live.
    static func normalized(_ listings: [Listing]) throws -> [Listing] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        var correct = Set<String>()
        var shifted = Set<String>()
        for show in listings {
            let title = show.title.precomposedStringWithCompatibilityMapping
            let reference: String
            let expected: Int
            switch show.station {
            case .nhk where title.hasPrefix("NHKニュース7"):
                (reference, expected) = ("news7", 19 * 60)
            case .education where title.hasPrefix("Eテレ0655"):
                (reference, expected) = ("0655", 6 * 60 + 55)
            case .education where title.hasPrefix("Eテレ2355"):
                (reference, expected) = ("2355", 23 * 60 + 55)
            case .asahi where title.hasPrefix("徹子の部屋"):
                (reference, expected) = ("tetsuko", 13 * 60)
            case .tokyo where title.hasPrefix("おはスタ"):
                (reference, expected) = ("ohasuta", 7 * 60 + 5)
            default: continue
            }
            let minutes = calendar.component(.hour, from: show.start) * 60 + calendar.component(.minute, from: show.start)
            if minutes == expected { correct.insert(reference) }
            if minutes == (expected + 8 * 60) % 1440 { shifted.insert(reference) }
        }
        if correct.count >= 2, shifted.isEmpty { return listings }
        guard shifted.count >= 2, correct.isEmpty else { throw GuideError.inconsistentClock }
        let adjustment: TimeInterval = -8 * 3600
        return listings.map {
            Listing(station: $0.station, title: $0.title,
                    start: $0.start + adjustment, end: $0.end + adjustment, details: $0.details)
        }
    }
}

final class GuideXML: NSObject, XMLParserDelegate {
    private let stations = Dictionary(uniqueKeysWithValues: TokyoStation.allCases.map { ($0.source.id, $0) })
    private var verified = [String: TokyoStation]()
    private var channel: String?
    private var slot: (station: TokyoStation, start: Date, end: Date)?
    private var title: String?
    private var details = Listing.Details()
    private var field: String?
    private var text = ""
    private var inCredits = false
    private var listings = [Listing]()
    private let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = TimeZone(secondsFromGMT: 0)
        clock.dateFormat = "yyyyMMddHHmmss Z"
        return clock
    }()

    static func parseEPGPW(_ data: Data) throws -> [Listing] {
        try GuideTime.normalized(parse(data))
    }

    static func parse(_ data: Data) throws -> [Listing] {
        guard data.count <= 32_000_000, data.range(of: Data("<!DOCTYPE".utf8)) == nil else {
            throw URLError(.cannotParseResponse)
        }
        let reader = GuideXML()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), !reader.listings.isEmpty else { throw URLError(.cannotParseResponse) }
        return reader.listings.sorted { $0.start < $1.start }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "channel":
            channel = attributes["id"]
        case "display-name" where channel != nil:
            field = name
            text = ""
        case "programme":
            slot = nil
            title = nil
            details = Listing.Details()
            inCredits = false
            guard let station = verified[attributes["channel"] ?? ""],
                  let start = clock.date(from: attributes["start"] ?? ""),
                  let end = clock.date(from: attributes["stop"] ?? ""), end > start else { return }
            slot = (station, start, end)
        case "credits": inCredits = true
        default:
            guard slot != nil, field == nil else { return }
            switch name {
            case "title", "sub-title", "desc", "category": break
            case "actor", "presenter", "guest", "commentator": guard inCredits else { return }
            default: return
            }
            field = name
            text = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard let field else { return }
        let remaining = (field == "desc" ? 16384 : 1024) - text.utf8.count
        guard remaining > 0 else { return }
        if string.utf8.count <= remaining {
            text += string
        } else {
            var prefix = string.utf8.prefix(remaining)
            while String(bytes: prefix, encoding: .utf8) == nil { prefix = prefix.dropLast() }
            text += String(decoding: prefix, as: UTF8.self)
            text += "…"
        }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "channel": channel = nil
        case "credits": inCredits = false
        case "programme":
            if let slot, let title {
                listings.append(Listing(station: slot.station, title: title, start: slot.start, end: slot.end,
                                        details: details == Listing.Details() ? nil : details))
            }
            slot = nil
        default:
            guard name == field else { return }
            field = nil
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return }
            switch name {
            case "display-name":
                let normalized = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if let channel, let station = stations[channel], station.source.name == normalized {
                    verified[channel] = station
                }
            case "title": title = title ?? value
            case "sub-title": details.subtitle = details.subtitle ?? value
            case "desc": details.summary = details.summary ?? value
            case "category":
                if details.categories.count < 12, !details.categories.contains(value) { details.categories.append(value) }
            default:
                if details.cast.count < 64, !details.cast.contains(value) { details.cast.append(value) }
            }
        }
    }
}
