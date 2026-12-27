// From apps/apple: xcrun swiftc -swift-version 6 App/ProgramGuide.swift Tests/GuideTimeTests.swift -o /tmp/GuideTimeTests
import Foundation

@main
enum GuideTimeTests {
    // Synthetic schedules for the same broadcast instants in different XMLTV encodings.
    private static func feed(offset: String, news: String, evening: String, late: String) -> Data {
        Data("""
        <tv>
          <channel id="10758"><display-name>NHK東京　総合</display-name></channel>
          <channel id="10810"><display-name>NHK東京　教育</display-name></channel>
          <channel id="10693"><display-name>TBS</display-name></channel>
          <programme channel="10758" start="20261216\(news)0000 \(offset)" stop="20261216\(news)3000 \(offset)">
            <title>ＮＨＫニュース７[字]</title>
          </programme>
          <programme channel="10810" start="20261216\(evening)5500 \(offset)" stop="\(late) \(offset)">
            <title>Ｅテレ２３５５ 水曜日</title>
          </programme>
          <programme channel="10693" start="20261216\(evening)0000 \(offset)" stop="\(late) \(offset)">
            <title>夜のテスト番組</title>
          </programme>
        </tv>
        """.utf8)
    }

    static func main() throws {
        let startTime = Date(timeIntervalSince1970: 1_800_000_000)
        let show = Listing(station: .tbs, title: "テスト", start: startTime, end: startTime.addingTimeInterval(600))
        let alerts = show.alerts(at: startTime.addingTimeInterval(-301))
        precondition(alerts.map { $0.date } == [startTime.addingTimeInterval(-300), startTime])
        precondition(alerts[0].id != alerts[1].id)
        precondition(show.alerts(at: startTime.addingTimeInterval(-300)).map { $0.id } == [alerts[1].id])
        precondition(show.alerts(at: startTime).isEmpty)
        let restored = try JSONDecoder().decode(Listing.self, from: JSONEncoder().encode(show))
        precondition(restored == show && restored.reminderID == show.reminderID)
        let other = Listing(station: .nhk, title: show.title, start: show.start, end: show.end)
        precondition(other.reminderID != show.reminderID)

        let shifted = feed(offset: "+0000", news: "18", evening: "22", late: "20261216230000")
        let utc = feed(offset: "+0000", news: "10", evening: "14", late: "20261216150000")
        let jst = feed(offset: "+0900", news: "19", evening: "23", late: "20261217000000")
        let corrected = try GuideXML.parseEPGPW(shifted)
        let normal = try GuideXML.parseEPGPW(utc)
        let local = try GuideXML.parseEPGPW(jst)
        precondition(corrected == normal && normal == local && corrected.count == 3)
        let live = corrected[1]
        let start = try Date("2026-12-16T14:00:00Z", strategy: .iso8601)
        precondition(live.station == .tbs && live.start == start && live.end == start + 3600)
        precondition(GuideTime.display(start) == "23:00" && GuideTime.display(live.end) == "00:00")
        precondition(!live.live(at: start - 1) && live.live(at: start))
        precondition(live.live(at: start + 3599) && !live.live(at: start + 3600))
        let midnight = Listing(station: .tbs, title: "次", start: live.end, end: live.end + 1800)
        let later = Listing(station: .tbs, title: "次の次", start: midnight.end, end: midnight.end + 1800)
        let cutoff = start.addingTimeInterval(86400)
        let last = Listing(station: .tbs, title: "枠内", start: cutoff - 60, end: cutoff + 60)
        let outside = Listing(station: .tbs, title: "枠外", start: cutoff, end: cutoff + 3600)
        let schedule = StationSchedule(corrected + [midnight, later, last, outside], station: .tbs, at: start)
        precondition(schedule.live == live && schedule.upcoming == [midnight, later, last])
        precondition(GuideTime.dayLabel(midnight.start - 1, relativeTo: start) == "今日")
        precondition(GuideTime.dayLabel(midnight.start, relativeTo: start) == "明日")
        let gap = StationSchedule([later], station: .tbs, at: midnight.start)
        precondition(gap.live == nil && gap.upcoming == [later])
        precondition(StationSchedule.hasData([later], at: start))
        precondition(!StationSchedule.hasData([outside], at: start))
        precondition(!StationSchedule.hasData([live], at: live.end))
        // Resuming with a fresh cache, expired coverage, or a stale download.
        precondition(StationSchedule.needsRefresh([], updated: nil, at: start))
        precondition(!StationSchedule.needsRefresh([live], updated: start, at: start + 60))
        precondition(StationSchedule.needsRefresh([live], updated: start, at: live.end))
        precondition(!StationSchedule.needsRefresh([live, midnight], updated: start, at: live.end))
        precondition(StationSchedule.needsRefresh([later], updated: start, at: live.end))
        precondition(StationSchedule.needsRefresh([live], updated: start - 3 * 3600, at: start))
        precondition(StationSchedule.needsRefresh([live], updated: start + 60, at: start))
        let rollover = StationSchedule([live, midnight, later], station: .tbs, at: live.end)
        precondition(rollover.live == midnight && rollover.upcoming == [later])

        let mixed = feed(offset: "+0000", news: "10", evening: "22", late: "20261216230000")
        for input in [mixed, feed(offset: "+0000", news: "11", evening: "22", late: "20261216230000")] {
            do {
                _ = try GuideXML.parseEPGPW(input)
                preconditionFailure("Ambiguous schedule accepted")
            } catch GuideError.inconsistentClock {}
        }
        print("PASS \(TimeZone.current.identifier) — shifted, UTC, JST, midnight, 24-hour schedules, ambiguous timestamps")
    }
}
