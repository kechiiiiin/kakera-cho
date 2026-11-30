import Photos
import PhotosUI
import SwiftUI

/// 日ごとの画面（1日1ページの手帳・かけら帳1日のページ設計）: 日付を左右で移る（既定は今日）。
/// 見た目は 2026-11-28 の刷新「C 丸 時間の帳」（設計書の「見た目の刷新」）。並びは
/// 上の帯（かけら帳・‹ 日付 ›・☰）→ 見出し「きょう n件」→ 時ごとの段の一覧（港の材料も混ぜる）→ きょうの地図、
/// 下の帯（丸い入力欄・朱の ＋・「…」）はいつも出てキーボードの上に上がる。帯はかけら専用、場所と写真は「…」から（2026-11-29）。
/// API は Web と同じ（/api/kakera・/api/day/:date・/api/place）
struct DayView: View {
    @State private var day = JST.todayKey
    @State private var kakera: [Kakera] = []
    @State private var cards: LinkCards = [:]
    @State private var kakeraError: String?
    @State private var loadedKakera = false
    @State private var basho: [Basho] = []
    /// その日の移動の軌跡（GET /api/track・時刻順）。読めなければ空（地図は今のまま）
    @State private var kiseki: [TrackPoint] = []
    /// 場所が読めなかったとき（かけらは読めていることがある）
    @State private var dayError: String?
    /// 場所を読み終えた日（読み終える前は入力欄で足させない）
    @State private var loadedDay: String?
    @State private var entryAt = JST.now
    @State private var entryDay: String?
    /// 下の帯の時刻を手で変えた（変えるまでは、今日なら今の時刻に付いていく）
    @State private var entryTimeTouched = false
    /// 一覧から外した写真（D1 の timeline_hidden・kind=photo）。読めなければ空（全部出す）
    @State private var hiddenPhotos: Set<String> = []
    /// 別の日に撮って足した写真（端末の UserDefaults の印から引いたもの）
    @State private var addedAssets: [PHAsset] = []
    /// 全画面で見ている写真（同じ日の写真を左右で送る）
    @State private var viewer: ViewerStart?
    /// × で消すかけら（念押しのあと消す）
    @State private var pendingDelete: Kakera?
    @State private var photos = PhotoMaterials()
    @State private var calendar = CalendarMaterials()
    /// 一覧から外した予定の回（D1 の timeline_hidden・kind=event）
    @State private var hiddenEvents: Set<String> = []
    @State private var minato = MinatoMaterials()
    /// 一覧から外した港の材料（D1 の material_hidden・/api/timeline-hidden の kind=material）
    @State private var hiddenMaterials: Set<String> = []
    /// 材料に付けたコメント（かけらの id → 材料の鍵「出どころ|id」・D1 の kakera_material）。読めなければ空（ふつうのかけらとして出る）
    @State private var materialLinks: [String: String] = [:]
    @State private var draft: Draft?
    @State private var busy: String?
    @State private var alert: String?
    @State private var showSettings = false
    @State private var showMonth = false
    @State private var showSearch = false
    /// かたち・日記・ことば・かたちにする（ネイティブの画面・AppScreens.swift）を全画面で開いているとき
    @State private var web: AppStart?
    @State private var configVersion = 0
    @Environment(\.scenePhase) private var scenePhase

    private var isToday: Bool { day >= JST.todayKey }

    // body は段に分けて書く（1つの式のままだと型チェックに約10秒かかっていた・ビルド時間の計測 2026-11-29）。修飾の順は元のまま
    var body: some View {
        NavigationStack { dayPageWithDialogs }
    }

    private var dayScroll: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                timelineSection
                if API.shared.isConfigured(.kakera) {
                    ChizuSection(pins: pins, dots: dots, track: kiseki, steps: minato.daySummary)
                        .id("map")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        #if DEBUG
        // 検査（make snap・make shot）: 場面が頼んでいれば、読み終えたあとその節まで送る（App/Debug/Scenes.swift）
        .task { await Scenes.scrollIfAsked(proxy) }
        #endif
        }
    }

    private var dayPageChrome: some View {
        dayScroll
            .background(Theme.paper.ignoresSafeArea())
            // 引っ張って更新: 読み直しと一緒に、港の「今すぐ集める」も呼ぶ（地図の下の「思い出す材料」の節は 2026-11-30 になくした）
            .refreshable { await refresh() }
            .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
                guard abs(v.translation.width) > 90, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                move(v.translation.width > 0 ? -1 : 1)
            })
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { topbar }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { entryDock }
            .overlay {
                if let busy {
                    HStack(spacing: 10) { ProgressView(); Text(busy).font(Theme.gothic(13)).foregroundStyle(Theme.ink) }
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .background(Theme.paper, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.line, lineWidth: Theme.hairline))
                }
            }
    }

    private var dayPageWithLoading: some View {
        dayPageChrome
            .task(id: "\(day)#\(configVersion)") { await reload() }
            .onReceive(NotificationCenter.default.publisher(for: .kakeraPlacesChanged)) { _ in
                Task { await reloadBasho() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .kakeraTrackChanged)) { _ in
                Task { await reloadKiseki() }
            }
            .onChange(of: day) { _, _ in loadedDay = nil; kiseki = [] }
            .onChange(of: scenePhase) { _, p in
                if p == .active {
                    Task { await VisitRecorder.shared.flush() } // 溜まっている訪問と軌跡の点を送る
                    calendar.load(day)
                    photos.load(day)
                }
            }
            .onChange(of: photos.status) { _, _ in addedAssets = Self.fetchAdded(day) }
    }

    private var dayPageWithSheets: some View {
        dayPageWithLoading
            .fullScreenCover(item: $viewer) { v in PhotoViewer(photos: v.photos, index: v.index, onComment: { p in
                viewer = nil
                // 全画面を閉じ終えてから書く画面を出す（同時に出すと重ならず落ちる）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { makePhotoComment(p) }
            })
            }
            .sheet(item: $draft) { d in
                EditorView(draft: d, cards: cards) { Task { await reload() } }
            }
            .sheet(isPresented: $showSettings, onDismiss: { configVersion += 1 }) { SettingsView() }
            .sheet(isPresented: $showMonth) { TsukiSheet(current: day) { day = $0 } }
            .sheet(isPresented: $showSearch) { DaySearchSheet { day = $0 } }
            // 閉じたら、かたちの札が付いた・外れたかけらを読み直す
            .fullScreenCover(item: $web, onDismiss: { Task { await reload() } }) { start in
                AppScreens(start: start)
            }
    }

    private var dayPageWithDialogs: some View {
        dayPageWithSheets
            .toastOverlay()
            #if DEBUG
            // 検査: 場面の台帳（App/Debug/Scenes.swift）が頼んだ状態で始める（かたちなどの画面・書く画面を開く・予定を入れる）
            .onAppear { applySceneRequest() }
            #endif
            .confirmationDialog("このかけらを消しますか（元に戻せません）",
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible, presenting: pendingDelete) { k in
                Button("消す", role: .destructive) { removeKakera(k) }
            }
            .alert("うまくいきませんでした", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alert ?? "")
            }
    }

    // MARK: 上の帯（かけら帳・‹ 日付 ›・☰）

    private var configured: Bool { API.shared.isConfigured(.kakera) }

    private var topbar: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 8) {
                    Text("かけら帳").font(Theme.gothic(18, weight: .semibold)).tracking(18 * 0.02).foregroundStyle(Theme.ink)
                    Spacer()
                    menu
                }
                dateNav
            }
            .padding(.leading, 20).padding(.trailing, 8).padding(.top, 2).padding(.bottom, 4)
            Rule()
        }
        .background(Theme.paper.ignoresSafeArea(edges: .top))
    }

    /// ‹ 11/28 土 ›。日付を押すと月カレンダー。未来へは進めない（› は薄くなって押せない）
    private var dateNav: some View {
        HStack(spacing: 2) {
            Button { move(-1) } label: {
                Image(systemName: "chevron.left").font(.system(size: 14, weight: .light)).frame(width: 34, height: 36)
            }
            .buttonStyle(LinkButtonStyle(color: Theme.muted))
            .accessibilityLabel("前の日").accessibilityIdentifier("prevDay")
            Button { showMonth = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(JST.navDate(day)).font(Theme.mono(15, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(JST.weekday(day)).font(Theme.gothic(12)).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 4).frame(minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!configured)
            .accessibilityLabel(JST.title(day))
            .accessibilityHint("月のカレンダーを開く")
            .accessibilityIdentifier("dayTitle")
            Button { move(1) } label: {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .light)).frame(width: 34, height: 36)
            }
            .buttonStyle(LinkButtonStyle(color: Theme.muted))
            .disabled(isToday)
            .opacity(isToday ? 0.35 : 1)
            .accessibilityLabel("次の日").accessibilityIdentifier("nextDay")
        }
    }

    /// ☰: かたちにする・かたち・日記・ことば・さがす・設定（それぞれ今までの画面へ）
    private var menu: some View {
        Menu {
            Button("かたちにする") { web = .compose }.disabled(!configured).accessibilityIdentifier("open-compose")
            Divider()
            ForEach([(AppStart.katachi, "かたち"), (.nikki, "日記"), (.words, "ことば")], id: \.0) { start, label in
                Button(label) { web = start }.disabled(!configured).accessibilityIdentifier("open-\(start.rawValue)")
            }
            Button("さがす") { showSearch = true }.disabled(!configured).accessibilityIdentifier("openSearch")
            Divider()
            Button("設定") { showSettings = true }.accessibilityIdentifier("openSettings")
        } label: {
            Image(systemName: "line.3.horizontal").font(.system(size: 17, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("メニュー")
        .accessibilityIdentifier("openMenu")
    }

    /// 見出し「きょう n件」と、今日以外のときの朱の「今日へ」。歩数（港）は地図の下の一行に出ないときだけここに
    private func head(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(isToday ? "きょう" : "この日").font(Theme.gothic(13.5, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("\(count)件").font(Theme.gothic(12)).foregroundStyle(Theme.muted)
                .accessibilityIdentifier("dayCount")
            if let s = minato.daySummary, ChizuContent.summary(track: kiseki, steps: s) == nil {
                Text(s).font(Theme.mono(11)).foregroundStyle(Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityIdentifier("daySummary")
            }
            Spacer(minLength: 4)
            if !isToday {
                Button("今日へ") { day = JST.todayKey }
                    .buttonStyle(LinkButtonStyle(color: Theme.accent))
                    .accessibilityIdentifier("goToday")
            }
        }
        .frame(minHeight: 38)
        .padding(.top, 12).padding(.bottom, 4)
    }

    private func move(_ days: Int) {
        let next = JST.shift(day, days: days)
        if next > JST.todayKey { return }
        day = next
    }

    // MARK: きょうの一覧（かけら＋場所を時刻順）

    /// 地図のピン（一覧の上から番号）と、行 id → 番号
    private var pins: [ChizuPin] { Chizu.pins(timeline) }
    /// 一覧には出さない住所の形の自動記録を、地図にだけ小さな点で残す
    private var dots: [ChizuDot] { Chizu.dots(basho) }

    /// 軌跡の点を送り終えたら、軌跡だけ読み直す
    private func reloadKiseki() async {
        let target = day
        if let list = try? await API.shared.track(on: target), target == day { kiseki = list }
    }

    /// 自動で残した場所を送り終えたら、場所だけ読み直す
    private func reloadBasho() async {
        let target = day
        if let list = try? await API.shared.basho(on: target), target == day { basho = list }
    }

    private var timeline: [TimelineItem] {
        DayPage.merge(kakera: kakera, basho: basho, photos: timelinePhotos, yotei: timelineYotei,
                      materials: timelineMaterials, links: materialLinks)
    }

    /// 一覧に混ぜる港の材料（記事・筋トレは時刻の位置、天気・からだ・本は終日。Mac の作業は出さない。外した印を読み終えるまで出さない）
    private var timelineMaterials: [TimelineMaterial] {
        guard loadedDay == day, minato.loaded else { return [] }
        return MaterialTimeline.items(minato.groups, on: day, hidden: hiddenMaterials)
    }

    /// 一覧の予定（外した回を除く。外した印を読み終えるまで出さない）
    private var timelineYotei: [TimelineYotei] {
        guard calendar.day == day, loadedDay == day else { return [] }
        return DayPage.yotei(calendar.events, on: day, hidden: hiddenEvents)
    }

    /// 一覧の写真: その日に撮ったもの（外したものを除く）＋別の日から足したもの（この日の同じ時刻に置く）
    private var timelinePhotos: [TimelinePhoto] {
        guard photos.day == day, loadedDay == day else { return [] } // 外した印を読み終えるまで出さない（外した写真が一瞬出ない）
        let refs = DayPage.photoRefs(dayRefs: photos.assets.map(\.localIdentifier), hidden: hiddenPhotos,
                                     added: addedAssets.map(\.localIdentifier))
        let own = Set(refs.own), extra = Set(refs.added)
        #if DEBUG
        let fakes: [TimelinePhoto] = SceneRequest.shared.fakePhotos.map {
            TimelinePhoto(asset: FakePHAsset.make($0.ref, $0.at), shownAt: $0.at, added: false)
        }
        #else
        let fakes: [TimelinePhoto] = []
        #endif
        return fakes + photos.assets.filter { own.contains($0.localIdentifier) }.map {
            TimelinePhoto(asset: $0, shownAt: $0.creationDate ?? .distantPast, added: false)
        } + addedAssets.filter { extra.contains($0.localIdentifier) }.map {
            TimelinePhoto(asset: $0, shownAt: DayPage.shownAt(taken: $0.creationDate ?? .distantPast, on: day), added: true)
        }
    }

    /// 足した印（UserDefaults）から写真を引く。消えた写真・見えない写真（限定アクセスの外）は黙って飛ばす
    private static func fetchAdded(_ day: String) -> [PHAsset] {
        let refs = PhotoAdds.refs(on: day)
        let st = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard !refs.isEmpty, st == .authorized || st == .limited else { return [] }
        let r = PHAsset.fetchAssets(withLocalIdentifiers: refs, options: nil)
        var list: [PHAsset] = []
        r.enumerateObjects { a, _, _ in list.append(a) }
        return list
    }

    @ViewBuilder
    private var timelineSection: some View {
        let items = timeline
        let numbers = Dictionary(uniqueKeysWithValues: pins.map { ($0.itemID, $0.number) })
        head(count: items.count)
        if !configured {
            VStack(alignment: .leading, spacing: 8) {
                Text("かけら帳につなぐサービストークンが入っていません。").font(Theme.gothic(14)).foregroundStyle(Theme.ink)
                Button("設定を開く") { showSettings = true }.buttonStyle(LinkButtonStyle(color: Theme.accent))
            }
        } else if let kakeraError {
            Text(kakeraError).font(Theme.gothic(13)).foregroundStyle(Theme.accent)
        } else if loadedKakera && items.isEmpty {
            Text("この日の記録はまだありません").font(Theme.gothic(14)).foregroundStyle(Theme.muted)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rule() }
        }
        if let dayError {
            Text(dayError).font(Theme.gothic(12)).foregroundStyle(Theme.accent).padding(.vertical, 4)
        }
        if configured { minatoNotes }
        if configured {
            CalendarAccessNote(status: calendar.status) { Task { await calendar.requestAccess(); seedEventsIfAsked() } }
            PhotoAccessNote(status: photos.status) { Task { await photos.requestAccess() } }
        }
        // 時ごとの段。行は LazyVStack の直の子にする（写真の多い日も、見えている行の絵だけを読む）。段の頭に罫1本
        let photoList = items.compactMap { if case .photo(let q) = $0 { return q } else { return nil } }
        ForEach(DayPage.lines(DayPage.hours(items), day: day)) { line in
            HourRowFrame(hour: line.hour, minute: line.row.minuteLabel, time: line.row.timeLabel,
                         first: line.first, last: line.last) {
                hourRow(line.row, photoList: photoList, numbers: numbers)
            }
        }
    }

    @ViewBuilder
    private func hourRow(_ r: HourRow, photoList: [TimelinePhoto], numbers: [String: Int]) -> some View {
        switch r {
        case .photos(let ps):
            // 地図の番号はまとまりに1つ（行の id で引く。個々の写真の id では引かない）
            PhotoGroupView(photos: ps, number: numbers[r.id],
                           onOpen: { p in viewer = ViewerStart(photos: photoList, index: photoList.firstIndex(of: p) ?? 0) },
                           onHide: { hidePhoto($0) })
        case .item(let item):
            row(item, number: numbers[item.id])
        }
    }

    // かけらの行を押すと直す画面。⚠️ Button にすると中のリンク・リンクカードが押せないので、行は onTapGesture で開く
    @ViewBuilder
    private func row(_ item: TimelineItem, number: Int?) -> some View {
        switch item {
        case .kakera(let k):
            DayItemRow(item: item, day: day, cards: cards, number: number) { pendingDelete = k }
                .onTapGesture { draft = .edit(k) }
                .accessibilityAddTraits(.isButton)
        case .basho(let b):
            DayItemRow(item: item, day: day, cards: cards, number: number) { removeBasho(b) }
        case .yotei(let y):
            DayItemRow(item: item, day: day, cards: cards, number: number) { hideYotei(y) }
        case .material(let m):
            // 材料の行を押すと、その材料に紐づいたかけら（コメント）を書く
            DayItemRow(item: item, day: day, cards: cards, number: number) { hideMaterial(m) }
                .onTapGesture { makeComment(m) }
                .accessibilityAddTraits(.isButton)
        case .comment(let c):
            DayItemRow(item: item, day: day, cards: cards, number: number) { pendingDelete = c.kakera }
                .onTapGesture { draft = .edit(c.kakera) }
                .accessibilityAddTraits(.isButton)
        case .photoComment(let c):
            DayItemRow(item: item, day: day, cards: cards, number: number) { pendingDelete = c.kakera }
                .onTapGesture { draft = .edit(c.kakera) }
                .accessibilityAddTraits(.isButton)
        case .photo(let p):
            DayItemRow(item: item, day: day, cards: cards, number: number) { hidePhoto(p) } // 使わない（写真は段の並びで出す）
        }
    }

    // MARK: 写真（外す・戻す・別の日から足す）

    /// 写真の ×: その日に撮ったものは外した印（D1）、足したものは足した印（端末）を取る。ライブラリからは消さない
    private func hidePhoto(_ p: TimelinePhoto) {
        let target = day
        if p.added {
            PhotoAdds.remove(p.ref, on: target)
            addedAssets.removeAll { $0.localIdentifier == p.ref }
            return
        }
        hiddenPhotos.insert(p.ref)
        Task {
            do {
                try await API.shared.hide(kind: "photo", ref: p.ref, on: target)
            } catch {
                if target == day { hiddenPhotos.remove(p.ref) }
                alert = "写真を外せませんでした: \(error.localizedDescription)"
            }
        }
    }

    /// 予定の ×: その回だけを一覧から外す（繰り返しの他の回は残る）。カレンダー本体は消さない
    private func hideYotei(_ y: TimelineYotei) {
        let target = day
        hiddenEvents.insert(y.ref)
        Task {
            do {
                try await API.shared.hide(kind: "event", ref: y.ref, on: target)
            } catch {
                if target == day { hiddenEvents.remove(y.ref) }
                alert = "予定を外せませんでした: \(error.localizedDescription)"
            }
        }
    }

    /// 材料の ×: その日の一覧から外す（港の材料は消さない・紐づいたコメントはふつうのかけらとして自分の時刻に出る）
    private func hideMaterial(_ m: TimelineMaterial) {
        let target = day
        hiddenMaterials.insert(m.ref)
        Task {
            do {
                try await API.shared.hide(kind: "material", ref: m.ref, on: target)
            } catch {
                if target == day { hiddenMaterials.remove(m.ref) }
                alert = "材料を外せませんでした: \(error.localizedDescription)"
            }
        }
    }

    #if DEBUG
    /// 検査だけ: 場面が頼んだこと（App/Debug/Scenes.swift の SceneRequest）を、開いたときに1回だけ当てる
    private func applySceneRequest() {
        let r = SceneRequest.shared
        if r.resetPhotoAdds { PhotoAdds.removeAll() }
        seedEventsIfAsked()
        if let a = r.openApp { web = a }
        if r.openEditor { draft = .new(body: r.editorBody ?? "", at: effectiveEntryAt) }
    }
    #endif

    /// 検査だけ（DEBUG）: 場面が頼んだ日に、検証用のカレンダーへ予定を入れる（カレンダーを許可した直後にも呼ぶ）
    private func seedEventsIfAsked() {
        #if DEBUG
        if let d = SceneRequest.shared.seedEventsDay {
            calendar.seedForTesting(day: d)
            calendar.load(day)
        }
        #endif
    }

    // MARK: 追加・削除

    /// かけらの ×（念押しのあと）。直す画面の「消す」と同じ DELETE /api/kakera/:id
    private func removeKakera(_ k: Kakera) {
        Task {
            do {
                try await API.shared.deleteKakera(id: k.id)
                kakera.removeAll { $0.id == k.id }
            } catch {
                alert = "消せませんでした: \(error.localizedDescription)"
            }
        }
    }

    /// 場所の ×（念押しなしで消す）
    private func removeBasho(_ b: Basho) {
        Task {
            do {
                try await API.shared.deleteBasho(id: b.id)
                basho.removeAll { $0.id == b.id }
            } catch {
                alert = "消せませんでした: \(error.localizedDescription)"
            }
        }
    }

    /// 下の帯の時刻（今日で触っていなければ今。その日の範囲に収める）
    private var effectiveEntryAt: Date {
        let range = DayPage.entryRange(day: day)
        let at = isToday && !entryTimeTouched ? JST.now : entryAt
        return min(max(at, range.lowerBound), range.upperBound)
    }

    /// 下の帯（いつも出る）。欄を押すと書く画面を帯の時刻で開く（帯にはキーボードを出さない）
    private var entryDock: some View {
        EntryDock(at: $entryAt, followsNow: isToday && !entryTimeTouched,
                  range: DayPage.entryRange(day: day), configured: configured,
                  onTimeChanged: { entryTimeTouched = true },
                  onWrite: { draft = .new(at: effectiveEntryAt) })
    }

    // MARK: 港の材料（一覧に混ぜる。ここは「今すぐ集める」の結果と港の失敗の小さな字だけ）

    @ViewBuilder
    private var minatoNotes: some View {
        if API.shared.isConfigured(.minato) {
            if let e = minato.error {
                Text("港を読めませんでした（\(e)）").font(Theme.gothic(11)).foregroundStyle(Theme.accent).padding(.vertical, 2)
            }
            if minato.collecting {
                HStack(spacing: 4) { ProgressView().controlSize(.mini); Text("港から集めています") }
                    .font(Theme.gothic(11)).foregroundStyle(Theme.muted).padding(.vertical, 2)
            }
            ForEach(minato.collectNotes, id: \.self) { n in
                Text(n).font(Theme.gothic(11)).foregroundStyle(Theme.muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(minato.errors, id: \.source) { st in
                Text("\(st.label): 前の集めで失敗" + (st.reason.map { "（\($0)）" } ?? ""))
                    .font(Theme.gothic(11)).foregroundStyle(Theme.accent)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 読み込み

    private func reload() async {
        let target = day
        photos.load(target)
        async let k: Result<(kakera: [Kakera], cards: LinkCards), Error> = capture { try await API.shared.kakera(on: target) }
        async let b: Result<[Basho], Error> = capture { try await API.shared.basho(on: target) }
        calendar.load(target)
        async let h: Result<[String: Set<String>], Error> = capture { try await API.shared.hidden(on: target) }
        async let m: Void = minato.load(target)
        async let t: [TrackPoint]? = try? API.shared.track(on: target)
        async let l: [String: String]? = try? API.shared.materialLinks(on: target)
        let (kr, br, hr, _, tr, lr) = await (k, b, h, m, t, l)
        guard target == day else { return } // 読み込み中に日付が変わった
        kiseki = tr ?? []
        let hiddenAll = (try? hr.get()) ?? [:]
        hiddenPhotos = hiddenAll["photo"] ?? []
        hiddenEvents = hiddenAll["event"] ?? []
        hiddenMaterials = hiddenAll["material"] ?? []
        materialLinks = lr ?? [:]
        addedAssets = Self.fetchAdded(target)
        switch kr {
        case .success(let r): kakera = r.kakera; cards = r.cards; kakeraError = nil
        case .failure(let e): kakera = []; cards = [:]; kakeraError = API.shared.isConfigured(.kakera) ? e.localizedDescription : nil
        }
        loadedKakera = true
        let configured = API.shared.isConfigured(.kakera)
        switch br {
        case .success(let places):
            basho = places; dayError = nil
        case .failure(let e):
            basho = []
            dayError = configured && kakeraError == nil ? "場所を読めませんでした（\(e.localizedDescription)）" : nil
        }
        loadedDay = target
        // 入力欄の時刻は日を移ったときだけ初期値に戻す（引っぱって読み直しても、選んだ時刻は動かさない）
        if entryDay != target {
            entryDay = target
            entryTimeTouched = false
            entryAt = DayPage.defaultEntryDate(day: target, items: timeline)
        }
    }

    /// 引っ張って更新: 港の「今すぐ集める」（その日の分）と読み直しを一緒に
    private func refresh() async {
        if API.shared.isConfigured(.minato) {
            async let c: Void = minato.collectNow()
            await reload()
            await c
        } else {
            await reload()
        }
    }

    private func capture<T>(_ f: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await f()) } catch { return .failure(error) }
    }

    // MARK: 材料 → コメント（材料に紐づいたかけら）

    /// 材料の行を押したとき: その材料に紐づくかけらを書く。時刻は材料の時刻（天気・からだ・本は押した時刻をその日に置く）。
    /// 本文は空から（材料そのものは行に出ている）。保存すると POST /api/material-link で紐づき、一覧では材料のすぐ下に出る
    private func makeComment(_ m: TimelineMaterial) {
        let at = MaterialTimeline.commentAt(m, on: day)
        if let item = m.material.tayoriItemID {
            draft = .new(at: at, tayoriItemID: item, materialRef: m.ref)
        } else {
            draft = .new(at: at, materialKey: m.ref, materialRef: m.ref)
        }
    }
}

extension DayView {
    /// 大きく見る画面の「コメント」: その写真に紐づくかけらを書く。時刻は写真の時刻。保存すると material-link に photo|<写真の id> で紐づき、
    /// 一覧では写真のまとまりのすぐ下に出る
    fileprivate func makePhotoComment(_ p: TimelinePhoto) {
        draft = .new(at: PhotoComments.commentAt(p), materialRef: PhotoComments.key(p.ref))
    }
}

/// 全画面の写真の開き方（どの写真の並びの何枚目から）
struct ViewerStart: Identifiable {
    let id = UUID()
    let photos: [TimelinePhoto]
    let index: Int
}
