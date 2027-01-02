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
            <category>音楽</category>
            <title>夜のテスト番組</title><title>別表記</title>
            <sub-title> 特別編 </sub-title>
            <desc><![CDATA[夜の]]>演奏会 &amp; トーク</desc>
            <credits><presenter>司会</presenter><actor>歌手</actor><guest>歌手</guest><director>監督</director></credits>
            <category> 音楽 </category><category>特番</category>
          </programme>
          <programme channel="10693" start="20261216170000 +0900" stop="20261216180000 +0900">
            <title> </title><desc>タイトルなし</desc>
          </programme>
        </tv>
        """.utf8)
    }

    private static func checkDetailLabels(_ show: Listing) {
        let start = show.start
        precondition(show.durationLabel == "10分")
        precondition(show.timingLabel(at: start - 86401) == nil)
        precondition(show.timingLabel(at: start - 86400) == "開始まで約24時間")
        precondition(show.timingLabel(at: start - 3601) == "開始まで約1時間1分")
        precondition(show.timingLabel(at: start - 60) == "開始まで約1分")
        precondition(show.timingLabel(at: start - 59) == "まもなく開始")
        precondition(show.remainingLabel(at: start - 1) == nil)
        precondition(show.timingLabel(at: start) == "放送開始直後 ・ 残り約10分")
        precondition(show.timingLabel(at: start + 60) == "1分経過 ・ 残り約9分")
        precondition(show.timingLabel(at: show.end - 1) == "9分経過 ・ 残り約1分")
        precondition(show.timingLabel(at: show.end) == nil && show.remainingLabel(at: show.end) == nil)

        func slot(_ seconds: TimeInterval) -> Listing {
            Listing(station: .tbs, title: "番組[字]［再］[字][不明]", start: start, end: start + seconds)
        }
        precondition(slot(1).durationLabel == "1分")
        precondition(slot(18 * 3600 - 1).hasUsableEnd)
        for seconds: TimeInterval in [18 * 3600, 20 * 3600, 21 * 3600, 86400] {
            let long = slot(seconds)
            precondition(long.broadcastTime.contains("終了時刻不明") && long.durationLabel == nil)
            precondition(long.remainingLabel(at: start) == "終了時刻不明")
            precondition(long.timingLabel(at: start + 60) == nil)
            precondition(long.timingLabel(at: start - 1) == "まもなく開始")
            precondition(long.alerts(at: start - 301).map { $0.date } == [start - 300, start])
        }
        for invalid in [slot(0), slot(-1), slot(.infinity)] {
            precondition(invalid.durationLabel == nil && invalid.timingLabel(at: start) == nil)
            precondition(invalid.broadcastTime.contains("終了時刻不明"))
        }
        precondition(slot(60).symbolLabels == ["字幕", "再放送"])
        precondition(show.symbolLabels.isEmpty)
    }

    private static func checkGrid() throws {
        let now = try Date("2026-12-16T14:59:00Z", strategy: .iso8601)
        let cutoff = now + 86400
        func show(_ station: TokyoStation, _ start: Date, _ end: Date) -> Listing {
            Listing(station: station, title: "テスト", start: start, end: end)
        }
        let live = show(.nhk, now - 60, now + 60)
        let brief = show(.nhk, now + 60, now + 120)
        let other = show(.ntv, now + 60, now + 3600)
        let uncertain = show(.mx, now + 3600, now + 21 * 3600)
        let last = show(.nhk, cutoff - 1, cutoff + 600)
        let input = [show(.nhk, now - 120, now), live, brief, other,
                     show(.nhk, now + 61, now + 90), uncertain, last, show(.tbs, cutoff, cutoff + 60)]
        let grid = GuideGrid(input, at: now, minimumHeight: 60)
        precondition(grid.columns.count == 8 && grid.columns[1].isEmpty)
        precondition(grid.columns[0].map { $0.show } == [live, brief, last])
        precondition(grid.columns[0][0].top == 0)
        precondition(grid.columns[0][1].top == grid.columns[2][0].top)
        precondition(grid.columns[0][1].top == grid.columns[0][0].height)
        precondition(grid.columns[0][2].top + grid.columns[0][2].height == grid.height)
        precondition(grid.columns[7][0].height == 60 && grid.columns[4].isEmpty)
        precondition(grid.columns.joined().allSatisfy { $0.height >= 60 })
        let long = GuideGrid.Slot(show: other, top: 60, height: 300)
        precondition(long.labelOffset(hiddenHeight: -20, labelHeight: 80) == 0)
        precondition(long.labelOffset(hiddenHeight: 125, labelHeight: 80) == 125)
        precondition(long.labelOffset(hiddenHeight: 260, labelHeight: 80) == 220)
        precondition(long.labelOffset(hiddenHeight: 20, labelHeight: 305) == 0)

        let midnight = now + 60
        let hours = (0..<24).map { midnight.addingTimeInterval(Double($0) * 3600) }
        precondition(grid.ticks == [now] + hours)
        precondition(GuideTime.dayLabel(grid.ticks[1], relativeTo: now) == "明日")
        let next = GuideGrid(input, at: now + 60)
        precondition(next.ticks.count == 24 && next.columns[0].first?.show == brief)
        precondition(next.columns[4].count == 1)
        precondition(GuideGrid([], at: now).columns.allSatisfy { $0.isEmpty })
    }

    private static func checkSearch() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cutoff = now + 86400
        let live = Listing(station: .ntv, title: "音楽ＬＩＶＥ", start: now, end: now + 60,
                           details: .init(subtitle: "春の特集", summary: "東京のホールから中継",
                                          categories: ["コンサート"], cast: ["山田　太郎"]))
        let other = Listing(station: .nhk, title: "音楽", start: now, end: now + 60)
        let last = Listing(station: .mx, title: "音楽", start: cutoff - 1, end: cutoff + 3600)
        let expired = Listing(station: .nhk, title: "音楽", start: now - 60, end: now)
        let outside = Listing(station: .tbs, title: "音楽", start: cutoff, end: cutoff + 60)
        let listings = [last, expired, live, outside, other]
        var search = GuideSearch()
        func find(_ query: String) -> [Listing] {
            search.query = query
            return search.results(in: listings, at: now)
        }

        precondition(find("　 ").isEmpty && search.isEmpty)
        precondition(find("音楽") == [other, live, last])
        precondition(find(" live　春の特集 中継 ") == [live])
        precondition(find("山田太郎") == [live] && find("山田 太郎") == [live])
        precondition(find("ｺﾝｻｰﾄ") == [live])
        precondition(find("音楽 駅伝").isEmpty && find("LIVE春").isEmpty)
        search.period = .live
        precondition(find("") == [other, live])
        search.station = .ntv
        precondition(find("音楽") == [live])
        search.period = .upcoming
        precondition(find("音楽").isEmpty)
        search.station = nil
        precondition(find("") == [last])
        precondition(search.results(in: listings, at: now + 60) == [last, outside])
        precondition(search.results(in: [], at: now).isEmpty)
    }

    static func main() throws {
        let startTime = Date(timeIntervalSince1970: 1_800_000_000)
        let show = Listing(station: .tbs, title: "テスト", start: startTime, end: startTime.addingTimeInterval(600))
        checkSearch()
        try checkGrid()
        checkDetailLabels(show)
        let alerts = show.alerts(at: startTime.addingTimeInterval(-301))
        precondition(alerts.map { $0.date } == [startTime.addingTimeInterval(-300), startTime])
        precondition(alerts[0].id != alerts[1].id)
        precondition(show.alerts(at: startTime.addingTimeInterval(-300)).map { $0.id } == [alerts[1].id])
        precondition(show.alerts(at: startTime).isEmpty)
        let restored = try JSONDecoder().decode(Listing.self, from: JSONEncoder().encode(show))
        precondition(restored == show && restored.reminderID == show.reminderID)
        let legacy = Data(#"{"station":6,"title":"テスト","start":0,"end":600}"#.utf8)
        let saved = try JSONDecoder().decode(Listing.self, from: legacy)
        precondition(saved.details == nil && saved.title == "テスト")
        let other = Listing(station: .nhk, title: show.title, start: show.start, end: show.end)
        precondition(other.reminderID != show.reminderID)

        let longSummary = String(repeating: "あ", count: 6000)
        let detailed = try GuideXML.parse(Data("""
        <tv>
          <channel id="10693"><display-name>TBS</display-name></channel>
          <programme channel="10693" start="20261216170000 +0900" stop="20261216180000 +0900">
            <title>長文</title><desc><![CDATA[\(longSummary)]]></desc>
          </programme>
          <programme channel="10693" start="20261216180000 +0900" stop="20261216190000 +0900">
            <title>次の番組</title><desc> </desc><credits><actor> </actor></credits>
          </programme>
        </tv>
        """.utf8))
        precondition(detailed.count == 2 && detailed[1].details == nil)
        precondition(detailed[0].details?.summary == String(longSummary.prefix(16384 / 3)) + "…")

        let shifted = feed(offset: "+0000", news: "18", evening: "22", late: "20261216230000")
        let utc = feed(offset: "+0000", news: "10", evening: "14", late: "20261216150000")
        let jst = feed(offset: "+0900", news: "19", evening: "23", late: "20261217000000")
        let corrected = try GuideXML.parseEPGPW(shifted)
        let normal = try GuideXML.parseEPGPW(utc)
        let local = try GuideXML.parseEPGPW(jst)
        precondition(corrected == normal && normal == local && corrected.count == 3)
        let live = corrected[1]
        precondition(live.title == "夜のテスト番組")
        precondition(live.details == Listing.Details(subtitle: "特別編", summary: "夜の演奏会 & トーク",
                                                     categories: ["音楽", "特番"], cast: ["司会", "歌手"]))
        precondition(corrected[0].details == nil && corrected[2].details == nil)
        let restoredDetails = try JSONDecoder().decode(Listing.self, from: JSONEncoder().encode(live))
        precondition(restoredDetails == live)
        precondition(live.broadcastTime == "12/16 23:00〜翌00:00（日本時間）")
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
        print("PASS \(TimeZone.current.identifier) — shifted, UTC, JST, midnight, 24-hour schedules, grid, search, ambiguous timestamps, details, reminders")
    }
}
