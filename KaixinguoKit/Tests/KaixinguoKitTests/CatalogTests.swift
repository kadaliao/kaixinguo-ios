import Foundation
@testable import Openhongguo
import Synchronization
import Testing

@testable import KaixinguoKit

@Test func chineseNumbers() {
    let cases = ["一": 1, "三": 3, "十": 10, "十一": 11, "二十": 20, "二十三": 23, "两": 2, "12": 12, "一百零五": 105]
    for (s, want) in cases {
        #expect(chineseNumber(s) == want, "\(s)")
    }
}

/// Search lists the seasons of a series in their order, where the first of
/// them came, and leaves the rest alone; another series of the same name
/// without the colon keeps to itself.
@Test func ordersSeasonsInSearch() {
    let titles = ["持械入宋：第一季", "持械入宋：第十季", "一品布衣", "持械入宋：第二季", "持械入宋第五季", "持械入宋：第十一季", "持械入宋第三季"]
    let cards = titles.enumerated().map { Card(id: "\($0.offset)", title: $0.element) }
    let got = orderSeasons(cards).map(\.title).joined(separator: ",")
    #expect(got == "持械入宋：第一季,持械入宋：第二季,持械入宋：第十季,持械入宋：第十一季,一品布衣,持械入宋第三季,持械入宋第五季")
}

/// Seasons the server sends without numbers take them from their titles,
/// the first season being the one title without a number; seasons with no
/// telling keep their order.
@Test(arguments: [
    ([Season(title: "b", index: 2), Season(title: "a", index: 1)], "1:a,2:b"),
    ([Season(title: "持械入宋：第十一季"), Season(title: "持械入宋：第一季"), Season(title: "持械入宋：第二季")],
     "1:持械入宋：第一季,2:持械入宋：第二季,11:持械入宋：第十一季"),
    ([Season(title: "浅浅归聿第三季"), Season(title: "浅浅归聿"), Season(title: "浅浅归聿第二季")],
     "1:浅浅归聿,2:浅浅归聿第二季,3:浅浅归聿第三季"),
    ([Season(title: "甲"), Season(title: "乙"), Season(title: "丙")], "1:甲,2:乙,3:丙"),
])
func numbersSeasons(input: [Season], want: String) {
    #expect(numberSeasons(input).map { "\($0.index):\($0.title)" }.joined(separator: ",") == want)
}

@Test func labels() {
    #expect(heat(41_658_011) == "4165万")
    #expect(heat(120_000_000) == "1.2亿")
    #expect(heat(100_000_000) == "1亿")
    #expect(heat(9_999) == "9999")
    #expect(episodeCount(0) == "")
    #expect(episodeCount(80) == "80 集")
    #expect(dayLabel("20261105", today: "20261105") == "今天")
    #expect(dayLabel("20261106", today: "20261105") == "明天")
    #expect(dayLabel("20261104", today: "20261105") == "昨天")
    #expect(dayLabel("20261201", today: "20261105") == "12月1日")
    let s = Series(id: "1", title: "浅浅归聿", episodeCount: 130, status: .end, heat: 41_658_011)
    #expect(metaLine(s) == "全 130 集  ·  热度 4165万")
    #expect(episodesLabel(Series(episodeCount: 12, status: .updating)) == "更新至 12 集")
}

/// The best stream plays, unless the viewer picked a lower definition:
/// then the best up to it, or the lowest there is.
@Test func picksStream() {
    let streams = [
        Openhongguo.Stream(definition: "720p", height: 720, bitrate: 900, url: "a"),
        Openhongguo.Stream(definition: "1080p", height: 1080, bitrate: 1200, url: "b"),
        Openhongguo.Stream(definition: "1080p", height: 1080, bitrate: 2400, url: ""), // no URL
        Openhongguo.Stream(definition: "540p", bitrate: 500, url: "c"),
    ]
    #expect(pickStream(streams)?.url == "b")
    #expect(pickStream([]) == nil)
    #expect(pickStream(streams, near: 720)?.url == "a")
    #expect(pickStream(streams, near: 600)?.url == "c")
    #expect(pickStream(streams, near: 360)?.url == "c")
    #expect(pickStream(streams, near: 2160)?.url == "b")

    // A picture on its end counts by its short side.
    let upright = [
        Openhongguo.Stream(width: 720, height: 1280, url: "d"),
        Openhongguo.Stream(width: 1080, height: 1920, url: "e"),
    ]
    #expect(upright.map(lines) == [720, 1080])
    #expect(pickStream(upright, near: 720)?.url == "d")
}

/// A stream in bytevc2, which the system can't decode, is never picked nor
/// offered as a definition, however good; one whose codec isn't said is.
@Test func picksDecodableStream() {
    let streams = [
        Openhongguo.Stream(definition: "1080p", codec: "bytevc2", bitrate: 2400, url: "a"),
        Openhongguo.Stream(definition: "720p", codec: "bytevc1", bitrate: 900, url: "b"),
        Openhongguo.Stream(definition: "540p", codec: "h264", bitrate: 700, url: "c"),
        Openhongguo.Stream(definition: "360p", bitrate: 500, url: "d"),
    ]
    #expect(pickStream(streams)?.url == "b")
    #expect(pickStream(streams, near: 1080)?.url == "b")
    #expect(playable(streams).map(\.url) == ["b", "c", "d"])
    #expect(pickStream([streams[0]]) == nil)
}

/// An episode that comes in bytevc2 alone says so, rather than playing its
/// sound under a black screen; trying again asks the server again, which may
/// answer in another codec.
@MainActor @Test func undecodableEpisodeFails() async {
    let catalog = FakeCatalog()
    let codec = Mutex("bytevc2")
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "剧", episodeCount: 1, platform: .outer)
        $0.episodes["1"] = episodes("1", 1)
        $0.playback = { id in
            let c = codec.withLock { $0 }
            return PlaybackResult(playback: Playback(episodeId: id, streams: [
                Openhongguo.Stream(definition: "720p", codec: c, url: "https://fixture.test/none.mp4"),
            ]), contentKey: nil, contentKeyError: nil)
        }
    }
    let (model, _) = testModel(catalog)
    let p = model.player
    p.play("1", 1)
    await until { p.state != .resolving }
    #expect(p.state == .failed("服务器这次只给了系统放不了的视频格式，请重试"))
    #expect(p.av.currentItem == nil)

    codec.withLock { $0 = "bytevc1" }
    p.retry()
    await until { p.av.currentItem != nil }
    #expect(p.av.currentItem != nil)
    #expect(catalog.calls.filter { $0 == "resolve:1e1" }.count == 2)
    p.leave()
}

/// A next episode that fails to resolve ahead of its time is asked for once,
/// not at every tick of the one playing, and again as it plays.
@MainActor @Test func failedPrefetchWaitsForPlay() async {
    let catalog = FakeCatalog()
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "剧", episodeCount: 2, platform: .outer)
        $0.episodes["1"] = episodes("1", 2)
        $0.playback = { id in
            PlaybackResult(playback: Playback(episodeId: id, streams: [
                Openhongguo.Stream(definition: "720p", codec: id == "1e2" ? "bytevc2" : "bytevc1",
                                   url: "https://fixture.test/none.mp4"),
            ]), contentKey: nil, contentKeyError: nil)
        }
    }
    let (model, _) = testModel(catalog)
    let p = model.player
    let asked = { catalog.calls.filter { $0 == "resolve:1e2" }.count }
    p.play("1", 1)
    await until { p.av.currentItem != nil }
    for _ in 0..<5 {
        p.preloadNext()
        await until { p.futures["1e2"]?.outcome != nil }
    }
    #expect(asked() == 1)
    #expect(p.preloaded == nil)

    p.play("1", 2)
    await until { p.state != .resolving }
    #expect(asked() == 2)
    p.leave()
}

/// A search page with nothing new ends the feed, rather than the grid
/// asking for the same page forever.
@MainActor @Test func repeatedPageEndsFeed() {
    let f = Feed(fetch: nil)
    f.add(FeedPage(cards: [Card(id: "a", title: "A"), Card(id: "b", title: "B")], cursor: "20", more: true))
    f.add(FeedPage(cards: [Card(id: "b", title: "B"), Card(id: "a", title: "A")], cursor: "40", more: true))
    #expect(!f.more)
    #expect(f.cards.count == 2)
}

/// Cached recommendations show at once, and the first fresh page goes
/// before them, so the grid never shrinks.
@MainActor @Test func freshPageJoinsCache() async {
    let (model, catalog) = testModel()
    model.saveHomeCache([Card(id: "old1", title: "旧一"), Card(id: "x", title: "旧版 X")])
    try? await Task.sleep(for: .milliseconds(100))
    catalog.update {
        $0.discoverPages[""] = Page(items: [SeriesSummary(id: "x", title: "X", episodeCount: 30),
                                            SeriesSummary(id: "new", title: "新")], cursor: "c1", hasMore: true)
    }
    let again = AppModel(catalog: catalog, dataDir: FileManager.default.temporaryDirectory,
                         cacheDir: model.cacheDir)
    #expect(again.home.cards.map(\.id) == ["old1", "x"])
    #expect(again.home.stale)
    again.home.loadMore()
    await until { !again.home.stale && !again.home.loading }
    #expect(again.home.cards.map(\.id) == ["x", "new", "old1"])
    #expect(again.home.cards[0].sub == "30 集")
}

/// The recommendations skip server pages that bring nothing.
@MainActor @Test func discoverSkipsEmptyPages() async {
    let (model, catalog) = testModel()
    catalog.update {
        $0.discoverPages[""] = Page(items: [], cursor: "1", hasMore: true)
        $0.discoverPages["1"] = Page(items: [SeriesSummary(id: "a", title: "A")], cursor: "2", hasMore: true)
    }
    model.home.loadMore()
    await until { model.home.started && !model.home.loading }
    #expect(model.home.cards.map(\.id) == ["a"])
    #expect(catalog.calls == ["discover:", "discover:1"])
}

/// A feed that fails tries again by itself while it has nothing to show.
@MainActor @Test func feedRetriesByItself() async {
    let attempts = Mutex(0)
    let f = Feed { _ in
        let n = attempts.withLock { $0 += 1; return $0 }
        if n == 1 { throw URLError(.timedOut) }
        return FeedPage(cards: [Card(id: "a", title: "A")])
    }
    f.loadMore()
    await until { f.error != nil }
    #expect(f.retrying)
    #expect(friendly(f.error) == "网络连接不稳定，请稍后重试")
    await until { !f.cards.isEmpty } // the first retry waits two seconds
    for _ in 0..<60 where f.cards.isEmpty {
        try? await Task.sleep(for: .milliseconds(50))
    }
    #expect(f.cards.map(\.id) == ["a"])
    #expect(f.error == nil)
}

/// Search reads the 剧集 tab, falls back to 综合, and fills in the covers
/// the results come without.
@MainActor @Test func searchFallsBackAndFillsCovers() async throws {
    let catalog = FakeCatalog()
    catalog.update {
        $0.search = { _, o in
            if o.tab == "剧集" { throw OpenhongguoError(code: .paramInvalid, message: "bad tab") }
            return Page(items: [SeriesSummary(id: "1", title: "持械入宋：第二季"), SeriesSummary(id: "2", title: "持械入宋：第一季")],
                        cursor: "20", hasMore: true)
        }
        $0.batch = ["1": Series(id: "1", coverUrl: "https://c/1.heic", episodeCount: 80, status: .end)]
    }
    let page = try await AppModel.search(catalog, "持械入宋", cursor: "")
    #expect(page.cards.map(\.id) == ["1", "2"])
    #expect(page.cards[0].cover == "https://c/1.heic")
    #expect(page.cards[0].sub == "全 80 集")
    #expect(catalog.calls == ["search:持械入宋:剧集", "search:持械入宋:"])

    // The feed puts the seasons in order.
    let (model, _) = testModel(catalog)
    let f = model.searchFeed(" 持械入宋 ")
    f.loadMore()
    await until { !f.cards.isEmpty }
    #expect(f.cards.map(\.id) == ["2", "1"])
}

/// What anonymous search can't find is an empty result, not an error.
@MainActor @Test func searchFindsNothing() async throws {
    let catalog = FakeCatalog()
    catalog.update { $0.search = { _, _ in throw OpenhongguoError(code: .anonymousLimited, message: "") } }
    let page = try await AppModel.search(catalog, "无", cursor: "")
    #expect(page.cards.isEmpty)
    #expect(!page.more)
    #expect(catalog.calls == ["search:无:剧集", "search:无:"])
}

/// A series the 剧集 tab never lists, as some motion comics are, is
/// found in 综合, and the next page reads 综合 too.
@MainActor @Test func searchFindsWhatSeasonsTabMisses() async throws {
    let catalog = FakeCatalog()
    let cursors = Mutex<[String]>([])
    catalog.update {
        $0.search = { _, o in
            cursors.withLock { $0.append(o.cursor ?? "") }
            if o.tab == "剧集" { throw OpenhongguoError(code: .anonymousLimited, message: "") }
            if o.cursor == "6" {
                return Page(items: [SeriesSummary(id: "2", title: "灵葫仙缘：凡夫问道")])
            }
            return Page(items: [SeriesSummary(id: "1", title: "皓首问道之百岁登仙路")], cursor: "6", hasMore: true)
        }
    }
    let page = try await AppModel.search(catalog, "皓首问道之百岁登仙路", cursor: "")
    #expect(page.cards.map(\.id) == ["1"])
    #expect(page.more)
    #expect(page.cursor == "综合:6")
    let next = try await AppModel.search(catalog, "皓首问道之百岁登仙路", cursor: page.cursor)
    #expect(next.cards.map(\.id) == ["2"])
    #expect(!next.more)
    #expect(catalog.calls == ["search:皓首问道之百岁登仙路:剧集", "search:皓首问道之百岁登仙路:",
                              "search:皓首问道之百岁登仙路:"])
    #expect(cursors.withLock { $0 } == ["", "", "6"])
}

/// A search that 剧集 found goes on in 剧集, and ends where its pages do.
@MainActor @Test func searchGoesOnInSeasonsTab() async throws {
    let catalog = FakeCatalog()
    catalog.update {
        $0.search = { _, o in
            #expect(o.tab == "剧集")
            if o.cursor == "20" { throw OpenhongguoError(code: .anonymousLimited, message: "") }
            return Page(items: [SeriesSummary(id: "1", title: "急诊摸鱼王")], cursor: "20", hasMore: true)
        }
    }
    let page = try await AppModel.search(catalog, "急诊摸鱼王", cursor: "")
    #expect(page.cursor == "20")
    #expect(page.more)
    let next = try await AppModel.search(catalog, "急诊摸鱼王", cursor: page.cursor)
    #expect(next.cards.isEmpty)
    #expect(!next.more)
    #expect(catalog.calls == ["search:急诊摸鱼王:剧集", "search:急诊摸鱼王:剧集"])
}

/// Searching again for what found nothing asks the server again, since it
/// may only have been out of sorts; what found series is kept.
@MainActor @Test func searchAgainAfterNothing() async {
    let catalog = FakeCatalog()
    let found = Mutex(false)
    catalog.update {
        $0.search = { _, _ in
            guard found.withLock({ $0 }) else { throw OpenhongguoError(code: .anonymousLimited, message: "") }
            return Page(items: [SeriesSummary(id: "1", title: "急诊摸鱼王", coverUrl: "https://c/1.heic")])
        }
    }
    let (model, _) = testModel(catalog)
    model.searchAgain("急诊摸鱼王") // nothing kept yet: nothing to do
    #expect(catalog.calls.isEmpty)
    let f = model.searchFeed("急诊摸鱼王")
    f.loadMore()
    await until { !f.loading }
    #expect(f.cards.isEmpty)
    #expect(!f.wantsMore)
    #expect(f.error == nil)

    found.withLock { $0 = true }
    model.searchAgain(" 急诊摸鱼王 ")
    await until { !f.cards.isEmpty }
    #expect(f.cards.map(\.id) == ["1"])
    #expect(catalog.calls.count == 3) // 剧集 and 综合, then 剧集

    model.searchAgain("急诊摸鱼王")
    await until { !f.loading }
    #expect(catalog.calls.count == 3)
}

/// Searching again after a search failed and gave up retrying asks the
/// server again, now; while a retry is on its way, it waits for that.
@MainActor @Test func searchAgainAfterFailure() async {
    let catalog = FakeCatalog()
    let down = Mutex(true)
    catalog.update {
        $0.search = { _, _ in
            if down.withLock({ $0 }) { throw URLError(.timedOut) }
            return Page(items: [SeriesSummary(id: "1", title: "急诊摸鱼王", coverUrl: "https://c/1.heic")])
        }
    }
    let (model, _) = testModel(catalog)
    let f = model.searchFeed("急诊摸鱼王")
    f.loadMore()
    await until { f.retrying }
    let calls = catalog.calls.count
    model.searchAgain("急诊摸鱼王") // a retry is on its way by itself
    #expect(!f.loading)
    #expect(catalog.calls.count == calls)

    // As if the retries had given up: the one on its way, after two
    // seconds, is the last.
    f.tries = 4
    for _ in 0..<80 where f.retrying || f.loading || f.error == nil {
        try? await Task.sleep(for: .milliseconds(50))
    }
    #expect(!f.retrying)
    #expect(f.error != nil)
    #expect(catalog.calls.count == calls + 2) // 剧集 and 综合

    down.withLock { $0 = false }
    model.searchAgain("急诊摸鱼王")
    await until { !f.cards.isEmpty }
    #expect(f.cards.map(\.id) == ["1"])
    #expect(f.error == nil)
}

/// Searches the title of each recommended series through the real SDK,
/// when KX_ONLINE is set, and finds the series on the first page.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["KX_ONLINE"] != nil))
func searchFindsRecommendedOnline() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kxg-online-\(UUID().uuidString)")
    let client = try OpenhongguoClient.create(profile: dir.appendingPathComponent("anonymous.json"),
                                              options: ClientOptions(retryAttempts: 3, deviceResets: 3))
    let home = try await client.discover(DiscoverOptions())
    #expect(!home.items.isEmpty)
    for s in home.items.prefix(20) {
        let page = try await AppModel.search(client, s.title, cursor: "")
        #expect(page.cards.contains { $0.id == s.id }, "\(s.title) (\(s.id)): \(page.cards.map(\.title))")
    }
}

/// Loads the hot-search boards through the real SDK, when KX_ONLINE is set:
/// the banners the page carries must not keep them from showing.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["KX_ONLINE"] != nil))
func hotSearchLoadsOnline() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kxg-online-\(UUID().uuidString)")
    let client = try OpenhongguoClient.create(profile: dir.appendingPathComponent("anonymous.json"),
                                              options: ClientOptions(retryAttempts: 3, deviceResets: 3))
    let hot = try await client.hotSearch()
    #expect(hot.boards.contains { !$0.items.isEmpty }, "\(hot.boards.map(\.name))")
}

/// Suggestions show their text, not the series ID a suggestion that leads
/// straight to a series carries as its keyword.
@MainActor @Test func suggestionsAreText() async {
    let (model, catalog) = testModel()
    catalog.update {
        $0.suggestions = [Suggestion(text: "持械入宋：第一季", keyword: "7671966197985856536", kind: 2),
                          Suggestion(text: "总裁系列", keyword: "总裁系列", kind: 1),
                          Suggestion(text: " 持械入宋：第一季 ", keyword: "1", kind: 2),
                          Suggestion(text: "", keyword: "7666404568275635224", kind: 2)]
    }
    #expect(await model.suggestions(" 持械 ") == ["持械入宋：第一季", "总裁系列"])
    #expect(await model.suggestions("  ").isEmpty)
}

/// A series' page loads its episodes, and its seasons, which every season's
/// page then shares.
@MainActor @Test func seriesAndSeasons() async {
    let (model, catalog) = testModel()
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "浅浅归聿", episodeCount: 130, platform: .outer, isMultiSeason: true)
        $0.episodes["1"] = episodes("1", 130, locked: [3])
        $0.albums["1"] = Album(seasons: [Season(seriesId: "s2", title: "浅浅归聿第二季", episodeCount: 80),
                                         Season(seriesId: "1", title: "浅浅归聿", episodeCount: 130),
                                         Season(seriesId: "s3", title: "浅浅归聿第三季")])
    }
    let sp = model.seriesPage("1")
    await until { sp.seasons != nil }
    #expect(sp.episodes.count == 130)
    #expect(sp.parts == ["1–100", "101–130"])
    #expect(sp.partEpisodes.count == 100)
    sp.part = 1
    #expect(sp.partEpisodes.first?.number == 101)
    #expect(sp.seasons?.map(\.seriesId) == ["1", "s2", "s3"])
    #expect(model.seriesEntry("s2").seasons?.count == 3)

    // After the last episode of a season comes the next season's first.
    #expect(model.following(sp, 5)! == ("1", 6))
    #expect(model.following(sp, 2) == nil) // the third needs a login
    #expect(model.following(sp, 130)! == ("s2", 1))

    // The series offers to go on where the viewer was.
    #expect(model.resumePoint(sp).label == "播放第 1 集")
    model.history.record(Watch(seriesID: "1", title: "浅浅归聿", episode: 7, position: 42))
    let r = model.resumePoint(sp)
    #expect(r.label == "继续看第 7 集")
    #expect(r.start == 39)
    model.history.record(Watch(seriesID: "1", episode: 130, finished: true))
    #expect(model.resumePoint(sp).label == "播放第 2 季")
    #expect(model.resumePoint(sp).seriesID == "s2")
}

/// A series that is gone says so.
@MainActor @Test func seriesGone() async {
    let (model, _) = testModel()
    let sp = model.seriesPage("missing")
    await until { !sp.loading }
    #expect(sp.series == nil)
    #expect(friendly(sp.error) == "内容已下架或不存在")
}

/// The player waits for the series, then tries the episode; a locked
/// episode, or one the server won't give, says why.
@MainActor @Test func playerStates() async {
    let (model, catalog) = testModel()
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "浅浅归聿", episodeCount: 3, platform: .outer)
        $0.episodes["1"] = episodes("1", 3, locked: [3])
    }
    model.player.play("1", 3)
    #expect(model.player.state == .resolving)
    #expect(model.player.isPresented)
    await until { model.player.state != .resolving }
    #expect(model.player.state == .failed("这一集需要登录才能观看"))

    model.player.play("1", 1)
    await until { model.player.state != .resolving }
    #expect(model.player.state == .failed("这一集暂时无法匿名播放，可以稍后再试"))
    #expect(model.history.get("1")?.episode == 1)
    #expect(model.player.hasNext)
    #expect(!model.player.hasPrevious)

    model.player.leave()
    #expect(!model.player.isPresented)
}

/// Holding the video plays it at double speed until the finger lifts; a
/// swipe down locks it on, and a later hold that swipes up goes back to the
/// speed the viewer chose.
@MainActor @Test func doubleSpeedWhileHeld() {
    let (model, _) = testModel()
    let p = model.player
    p.av.rate = 1 // as if playing
    p.setSpeed(1.5)
    #expect(p.av.rate == 1.5)
    #expect(p.av.defaultRate == 1.5) // what the next episode plays at

    p.beginHold()
    #expect(p.doubleSpeed == .held)
    #expect(p.av.rate == 2)
    #expect(p.speed == 1.5)
    p.endHold(swiped: false)
    #expect(p.doubleSpeed == .off)
    #expect(p.av.rate == 1.5)

    p.beginHold()
    p.endHold(swiped: true)
    #expect(p.doubleSpeed == .locked)
    #expect(p.speed == 2)
    #expect(p.av.rate == 2)
    #expect(p.av.defaultRate == 2)

    // Holding again only shows it; a swipe the wrong way changes nothing.
    p.beginHold()
    #expect(p.doubleSpeed == .locked)
    p.endHold(swiped: false)
    #expect(p.doubleSpeed == .locked)
    #expect(p.av.rate == 2)

    p.av.pause()
    p.beginHold()
    p.endHold(swiped: true)
    #expect(p.doubleSpeed == .off)
    #expect(p.speed == 1.5)
    #expect(p.av.defaultRate == 1.5)
    #expect(p.av.rate == 0) // still paused

    // 2× picked from the speed menu counts as locked.
    p.setSpeed(2)
    #expect(p.av.rate == 0)
    p.beginHold()
    #expect(p.doubleSpeed == .locked)
}

/// The sleep timer pauses the video when its minutes are up, or stops it
/// going on to the next episode.
@MainActor @Test func sleepTimer() async {
    let (model, catalog) = testModel()
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "浅浅归聿", episodeCount: 3, platform: .outer)
        $0.episodes["1"] = episodes("1", 3)
    }
    let p = model.player
    p.setSleep(.minutes(30))
    #expect(p.sleepAt != nil)
    p.setSleep(.off)
    #expect(p.sleepAt == nil)

    p.play("1", 1)
    await until { model.seriesPage("1").series != nil }
    p.setSleep(.endOfEpisode)
    p.ended()
    #expect(p.number == 1) // no next episode
    #expect(p.sleep == .off)
    #expect(model.history.get("1")?.finished == true)
    p.ended()
    #expect(p.number == 2) // the timer is spent
}

/// What the viewer watched and saved survives a restart, in files the
/// macOS app's Go code reads and writes too.
@MainActor @Test func historyAndFavoritesPersist() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kxg-\(UUID().uuidString)")
    let h = History(dir: dir)
    h.record(Watch(seriesID: "1", title: "甲", episode: 3, position: 12.5))
    h.record(Watch(seriesID: "2", title: "乙", episode: 1))
    h.record(Watch(seriesID: "1", title: "甲", episode: 4))
    h.flush()
    let f = Favorites(dir: dir)
    #expect(f.toggle(Fav(Card(id: "9", title: "收藏的剧", episodes: 60))))
    #expect(f.has("9"))
    f.add(Fav(seriesID: "8", title: "另一部"))
    f.flush()

    let h2 = History(dir: dir)
    #expect(h2.list.map(\.seriesID) == ["1", "2"])
    #expect(h2.get("1")?.episode == 4)
    let f2 = Favorites(dir: dir)
    #expect(f2.list.map(\.seriesID) == ["8", "9"])
    #expect(f2.cards.last?.sub == "60 集")
    #expect(!f2.toggle(Fav(seriesID: "9", title: "")))
    #expect(!f2.has("9"))

    // A file the Go app wrote, with nanoseconds and an offset.
    let goFile = """
    [{"series_id":"7","title":"浅浅归聿","episode":7,"position":42.1,"updated":"2026-11-05T16:02:03.123456789+08:00"},
     {"series_id":"8","title":"无进度","episode":1,"updated":"2026-11-05T08:00:00Z"}]
    """
    let goDir = dir.appendingPathComponent("go")
    try FileManager.default.createDirectory(at: goDir, withIntermediateDirectories: true)
    try Data(goFile.utf8).write(to: goDir.appendingPathComponent("history.json"))
    let h3 = History(dir: goDir)
    #expect(h3.list.count == 2)
    #expect(h3.get("7")?.position == 42.1)
    #expect(h3.get("7")?.watched == [])
    let updated = try #require(h3.get("7")?.updated)
    #expect(abs(updated.timeIntervalSince1970 - 1_793_865_723.123) < 0.01)
}

/// On tvOS the history and favorites live in the user defaults, within a
/// budget: what doesn't fit is the oldest, at the end, which goes.
@MainActor @Test func historyInDefaultsKeepsToItsBudget() throws {
    let suite = "kxg-\(UUID().uuidString)"
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    let place = JSONStore<Watch>.Place.defaults(key: "history", suite: suite, budget: 2_000)
    let h = History(store: JSONStore(place))
    #expect(h.list.isEmpty)
    for i in 1...20 {
        h.record(Watch(seriesID: "\(i)", title: "第 \(i) 部", episode: 1, position: 3))
    }
    h.flush()

    let data = try #require(UserDefaults(suiteName: suite)?.data(forKey: "history"))
    #expect(data.count <= 2_000)
    let again = History(store: JSONStore(place))
    #expect(again.list.count > 5 && again.list.count < 20)
    #expect(again.list.map(\.seriesID) == h.list.prefix(again.list.count).map(\.seriesID))
    #expect(again.get("20")?.position == 3) // the latest stays

    let f = Favorites(store: JSONStore(.defaults(key: "favorites", suite: suite, budget: 2_000)))
    f.add(Fav(seriesID: "9", title: "收藏的剧"))
    f.flush()
    #expect(Favorites(store: JSONStore(.defaults(key: "favorites", suite: suite, budget: 2_000))).has("9"))
}

/// The episodes watched add up as the viewer goes on, and a later record
/// that doesn't mention them keeps them.
@MainActor @Test func historyKeepsWatchedEpisodes() {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kxg-\(UUID().uuidString)")
    let h = History(dir: dir)
    h.record(Watch(seriesID: "1", episode: 3, finished: true, watched: [3]))
    h.record(Watch(seriesID: "1", episode: 1, watched: [1]))
    h.record(Watch(seriesID: "1", episode: 2, position: 5))
    h.record(Watch(seriesID: "2", episode: 1))
    h.record(Watch(seriesID: "1", episode: 3, watched: [3]))
    #expect(h.get("1")?.watched == [1, 3])
    #expect(h.get("2")?.watched == [])
    h.flush()
    #expect(History(dir: dir).get("1")?.watched == [1, 3])

    #expect(watchedEnough(54, 60, finished: false))
    #expect(!watchedEnough(53, 60, finished: false))
    #expect(!watchedEnough(5, 0, finished: false)) // the length isn't known yet
    #expect(watchedEnough(0, 0, finished: true))
}

/// A player waiting for a series that fails to load says why, rather than
/// spinning forever.
@MainActor @Test func playerSaysWhySeriesFailed() async {
    let (model, _) = testModel()
    model.player.play("missing", 1)
    await until { model.player.state != .resolving }
    #expect(model.player.state == .failed("内容已下架或不存在"))
}

/// Leaving the player while an episode is on its way keeps it from
/// starting behind the viewer's back.
@MainActor @Test func leavingCancelsTheStart() async {
    let (model, catalog) = testModel()
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "甲", episodeCount: 2, platform: .outer)
        $0.episodes["1"] = episodes("1", 2)
    }
    let sp = model.seriesPage("1")
    await until { sp.series != nil }
    model.player.play("1", 1)
    model.player.leave()
    #expect(model.player.state == .idle)
    try? await Task.sleep(for: .milliseconds(100))
    #expect(model.player.state == .idle) // not failed: the resolve's answer went unheard
    #expect(model.player.av.currentItem == nil)
}

/// Pulling the recommendations down puts the fresh ones first and goes on
/// from where the grid had got to.
@MainActor @Test func mergingRefreshKeepsItsPlace() async {
    let calls = Mutex(0)
    let f = Feed { cursor in
        let n = calls.withLock { $0 += 1; return $0 }
        switch cursor {
        case "": return FeedPage(cards: [Card(id: "r\(n)", title: "新\(n)")], cursor: "p2", more: true)
        case "p2": return FeedPage(cards: [Card(id: "b", title: "B")], cursor: "p3", more: true)
        default: return FeedPage(cards: [Card(id: "c", title: "C")], cursor: "p4", more: true)
        }
    }
    f.loadMore()
    await until { f.cards.count == 1 }
    f.loadMore()
    await until { f.cards.count == 2 }
    await f.refresh(merging: true)
    #expect(f.cards.map(\.id) == ["r3", "r1", "b"])
    f.loadMore()
    await until { f.cards.count == 4 }
    #expect(f.cards.last?.id == "c") // the third page, not the second again
    #expect(f.more)
}

/// Where the viewer was comes back on the next launch: the pages the app
/// adds, the chart and the day chosen, and the episode the player had open,
/// paused where the viewer got to.
@MainActor @Test func sessionComesBack() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kxg-\(UUID().uuidString)")
    let catalog = FakeCatalog()
    catalog.update {
        $0.series["1"] = Series(id: "1", title: "甲", episodeCount: 3, platform: .outer)
        $0.episodes["1"] = episodes("1", 3)
    }
    func launch() -> AppModel {
        AppModel(catalog: catalog, dataDir: dir.appendingPathComponent("data"),
                 cacheDir: dir.appendingPathComponent("cache"))
    }
    let first = launch()
    #expect(first.lastSession() == nil)
    first.rankBoard = "b2"
    first.newDate = todayKey(Date().addingTimeInterval(-86_400))
    first.player.play("1", 2)
    await until { first.player.state != .resolving }
    first.history.record(Watch(seriesID: "1", episode: 2, position: 42.5, duration: 90)) // as it pauses
    var s = first.session
    #expect(s.playing == Session.Playing(seriesID: "1", episode: 2))
    s.tab = "rank"
    s.pages = ["rank": ["1"]]
    s.searchQuery = "总裁"
    first.save(s)
    first.flush()

    let next = launch()
    let last = try #require(next.lastSession())
    #expect(last == s)
    next.restore(last)
    #expect(next.rankBoard == "b2")
    #expect(next.newDate == first.newDate)
    let p = next.player
    #expect(p.isPresented)
    #expect(p.seriesID == "1" && p.number == 2)
    #expect(p.start == 42.5)
    #expect(p.startPaused)
    await until { p.state != .resolving }
    #expect(next.history.get("1")?.duration == 90) // kept, though the video hasn't said it again
}

/// The session keeps the episode while the player shows it, on its screen
/// or in picture in picture, and lets it go once the viewer leaves.
@MainActor @Test func sessionFollowsThePlayer() {
    let (model, _) = testModel()
    #expect(model.session.playing == nil)
    model.player.play("1", 4)
    #expect(model.session.playing == Session.Playing(seriesID: "1", episode: 4))
    model.player.inPictureInPicture = true
    model.player.isPresented = false
    #expect(model.session.playing?.episode == 4)
    model.player.inPictureInPicture = false
    #expect(model.session.playing == nil)
}

/// A day the calendar no longer shows goes back to today, an episode
/// watched to its end opens from its start, and a file from before a field
/// was added still reads.
@MainActor @Test func sessionRestoresWhatStillHolds() throws {
    let (model, _) = testModel()
    model.history.record(Watch(seriesID: "1", episode: 5, finished: true))
    var s = Session()
    s.newDate = todayKey(Date().addingTimeInterval(-8 * 86_400))
    s.playing = Session.Playing(seriesID: "1", episode: 5)
    model.restore(s)
    #expect(model.newDate == "")
    #expect(model.player.number == 5)
    #expect(model.player.start == 0)

    let url = try #require(model.sessions.url)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(#"[{"tab":"mine"}]"#.utf8).write(to: url)
    #expect(model.lastSession()?.tab == "mine")
    #expect(model.lastSession()?.playing == nil)
}
