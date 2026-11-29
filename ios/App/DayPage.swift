import MapKit
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// 1日のページの部品（かけら帳1日のページ設計・段階1〜2）: きょうの一覧（かけら＋場所＋写真を時刻順）・入力欄。
// 見た目は 2026-11-28 の刷新「C 丸 時間の帳」: 一覧は時ごとの段（左に時、行の左に分）、入力は下の帯（丸い欄・朱の ＋・「…」）。
// 2026-11-29 下の帯をかけら専用に: 場所と写真は自動で入るので、手で足すのは「…」のメニューから。
// 気分のハンコは 2026-11-28 に画面から外した（D1 の day・/api/day はそのまま残す）。
// Web の src/lib/kakera/day-input.ts（場所の検査）・day-db.ts（Place の形）・
// src/pages/api/day/[date].ts・src/pages/api/place/ と対になる。並べ方と時刻の初期値は DayPage に置いて XCTest で確かめる。

/// 行の右の薄い ×（今までの「消す・外す」）
struct RowDeleteButton: View {
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9.5, weight: .regular))
                .frame(width: 32, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(LinkButtonStyle(color: Theme.muted.opacity(0.55)))
        .accessibilityLabel("消す")
        .accessibilityIdentifier("delete-\(id)")
    }
}

/// 段の中の一行（写真以外）: 分｜（地図の番号）札・内容／小さな字｜×。予定は丸い札、場所は朱の丸い札、かけらは札なし
struct DayItemRow: View {
    let item: TimelineItem
    let day: String
    let cards: LinkCards
    /// 地図のピンと同じ番号（座標のある行だけ）
    var number: Int? = nil
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            content.frame(maxWidth: .infinity, alignment: .leading)
            RowDeleteButton(id: item.id, action: onDelete).padding(.top, -2).padding(.bottom, -6)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var numberMark: some View {
        if let number { PinNumber(number: number, size: 15).accessibilityIdentifier("rowNumber-\(number)") }
    }

    @ViewBuilder
    private var content: some View {
        switch item {
        case .kakera(let k):
            VStack(alignment: .leading, spacing: 3) {
                RichTextView(k.body, cards: cards)
                if k.katachiId != nil {
                    Text("かたち").font(Theme.mono(9.5)).foregroundStyle(Theme.muted.opacity(0.8))
                }
            }
        case .basho(let b):
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 6) {
                    numberMark
                    Fuda(text: "場所", accent: true)
                    Text(b.name).font(Theme.gothic(15)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if b.source == "visit" {
                    Text("自動").font(Theme.gothic(11)).foregroundStyle(Theme.muted)
                } else if b.lat == nil {
                    Text("位置なし").font(Theme.gothic(11)).foregroundStyle(Theme.muted)
                }
            }
        case .yotei(let y):
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 6) {
                    numberMark
                    Fuda(text: "予定")
                    Text(y.yotei.title).font(Theme.gothic(15)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let sub = [y.yotei.untilLabel(on: day), y.yotei.locationName].compactMap { $0 }
                if !sub.isEmpty {
                    Text(sub.joined(separator: "・")).font(Theme.gothic(11)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("yotei-\(y.yotei.title)")
        case .photo:
            EmptyView() // 写真は PhotoGroupView（まとまりにして横に並べる）
        }
    }
}

/// 写真の「まとまり」（2026-11-29「写真をもっと大きく」）: 一覧の本文の列いっぱいに大きく出す。
///   1枚: 幅いっぱい・4:3（中央で切る）／2枚: 正方形を横に2枚／3枚: 左に大きい正方形＋右に正方形2枚を縦に／
///   4枚以上: 2×2（5枚目からは4枚目に「+n」を薄い墨の膜で重ねる）
/// 時刻（段の時・分）はまとまりの最初の1枚。押すとその写真から全画面（PhotoViewer・その日の写真を全部送れる）。
/// 右上の小さな × はその1枚だけ外す（まとまりの × ではない）。地図の番号はまとまりの左下に1つ。
/// 絵の読み込みは見えている分だけ・大きさに合った解像度で（AssetThumb が実寸の px で requestImage する）
struct PhotoGroupView: View {
    let photos: [TimelinePhoto]
    /// 地図の番号（まとまりに1つ。位置のある写真が無ければ無し）
    let number: Int?
    let onOpen: (TimelinePhoto) -> Void
    let onHide: (TimelinePhoto) -> Void

    private static let gap: CGFloat = 4

    var body: some View {
        GeometryReader { g in
            content(width: g.size.width)
                .frame(width: g.size.width, height: g.size.height, alignment: .top)
        }
        .frame(height: height(for: rowWidth))
        .overlay(alignment: .bottomLeading) {
            if let number {
                PinNumber(number: number, size: 15).padding(6).accessibilityIdentifier("rowNumber-\(number)")
            }
        }
    }

    /// 本文の列の幅（きょうの一覧の並び: 外の余白 20pt×2・時の列 38pt・分の列 22pt・中身の左の余白 8pt を引いたもの）。
    /// GeometryReader の二度測りだとレイジーな一覧の中で高さが 0 のまま固まることがあったので、決まった幅から計算する
    private var rowWidth: CGFloat {
        max(0, UIScreen.main.bounds.width - 20 * 2 - 38 - 22 - 8)
    }

    @ViewBuilder
    private func content(width: CGFloat) -> some View {
        switch photos.count {
        case 0:
            EmptyView()
        case 1:
            tile(photos[0], w: width, h: width * 3 / 4)
        case 2:
            let t = side2(width)
            HStack(spacing: Self.gap) {
                tile(photos[0], w: t, h: t)
                tile(photos[1], w: t, h: t)
            }
        case 3:
            let big = side3Big(width), small = side3Small(width)
            HStack(spacing: Self.gap) {
                tile(photos[0], w: big, h: big)
                VStack(spacing: Self.gap) {
                    tile(photos[1], w: small, h: small)
                    tile(photos[2], w: small, h: small)
                }
            }
        default:
            let t = side2(width)
            VStack(spacing: Self.gap) {
                HStack(spacing: Self.gap) {
                    tile(photos[0], w: t, h: t)
                    tile(photos[1], w: t, h: t)
                }
                HStack(spacing: Self.gap) {
                    tile(photos[2], w: t, h: t)
                    tile(photos[3], w: t, h: t, extra: photos.count - 4)
                }
            }
        }
    }

    private func side2(_ width: CGFloat) -> CGFloat { max(0, (width - Self.gap) / 2) }
    /// 3枚: 左の正方形を x とすると右の小さな正方形は (x-gap)/2。全体の幅 W = x + gap + (x-gap)/2 を x について解く
    private func side3Big(_ width: CGFloat) -> CGFloat { max(0, (2 * width - Self.gap) / 3) }
    private func side3Small(_ width: CGFloat) -> CGFloat { max(0, (side3Big(width) - Self.gap) / 2) }

    private func height(for width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        switch photos.count {
        case 0: return 0
        case 1: return width * 3 / 4
        case 2: return side2(width)
        case 3: return side3Big(width)
        default: return side2(width) * 2 + Self.gap
        }
    }

    /// 一枚。extra > 0 なら薄い墨の膜に「+n」を重ねる（4枚目・5枚目以降がある日）
    private func tile(_ p: TimelinePhoto, w: CGFloat, h: CGFloat, extra: Int = 0) -> some View {
        AssetThumb(asset: p.asset, width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.line, lineWidth: Theme.hairline))
            .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .onTapGesture { onOpen(p) }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("写真 \(JST.time(p.shownAt))")
            .accessibilityIdentifier("photoThumb-\(p.ref)")
            .overlay(alignment: .topLeading) {
                // 別の日に撮って足した写真は、撮った日を小さく添える
                if p.added, let taken = p.takenAt {
                    Text(JST.shortDate(taken)).font(Theme.mono(9)).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 0.5)
                        .background(.black.opacity(0.5), in: Capsule())
                        .padding(4)
                }
            }
            .overlay(alignment: .topTrailing) {
                Button { onHide(p) } label: {
                    Image(systemName: "xmark").font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 17, height: 17)
                        .background(Theme.paper.opacity(0.85), in: Circle())
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("消す")
                .accessibilityIdentifier("delete-photo-\(p.ref)")
            }
            .overlay {
                if extra > 0 {
                    ZStack {
                        Theme.ink.opacity(0.45)
                        Text("+\(extra)").font(Theme.gothic(16, weight: .semibold)).foregroundStyle(.white)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .allowsHitTesting(false)
                }
            }
    }
}


/// 段の一行の組み立て: 左に時（段の最初の行だけ）・分、右に中身。段の頭に罫1本
struct HourRowFrame<Content: View>: View {
    let hour: String?
    let minute: String
    /// 「08:40」（読み上げ用・分の字に付ける）
    let time: String
    let first: Bool
    let last: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(hour ?? "").font(hour == "終日" ? Theme.gothic(10.5) : Theme.mono(11)).foregroundStyle(Theme.muted)
                .frame(width: 38, alignment: .leading)
                .padding(.top, 2)
            Text(minute).font(Theme.mono(10)).foregroundStyle(Theme.muted)
                .frame(width: 22, alignment: .leading)
                .padding(.top, 4)
                .accessibilityLabel(time)
            content().padding(.leading, 8)
        }
        .padding(.top, first ? 14 : 7)
        .padding(.bottom, last ? 12 : 7)
        .overlay(alignment: .top) { if first { Rule() } }
    }
}

// MARK: - 下の帯（いつも出る・キーボードの上に上がる）

/// 下の帯: 丸い入力欄（中に時刻。押すと変えられる）・朱の丸い ＋・小さな「…」。
/// 場所と写真は自動で入るので、帯はかけら専用（2026-11-29「下の帯をかけら専用に」）。
/// ＋ は、文字があれば一覧へかけらを追加、空のままなら書く画面（EditorView）。
/// 「…」は手で足すときだけのメニュー（場所を足す・写真を足す）。
/// **追加はボタンだけ**（onSubmit を付けない。日本語入力の確定の Enter で追加しない。欄の Enter は改行）
struct EntryDock: View {
    @Binding var at: Date
    @Binding var text: String
    /// 今日で、時刻をまだ触っていない（欄の時刻は今に付いていく）
    let followsNow: Bool
    let range: ClosedRange<Date>
    let adding: Bool
    /// その日を読み終えた（読み終える前は一覧へ足させない）
    let enabled: Bool
    /// かけら帳につながる（書く画面・写真・場所）
    let configured: Bool
    var focused: FocusState<Bool>.Binding
    @Binding var pickedPhotos: [PhotosPickerItem]
    let onTimeChanged: () -> Void
    let onAdd: () -> Void
    let onWrite: () -> Void
    let onAddPlace: () -> Void
    /// 「…」の「クリップボードの画像を貼る」（PasteButton・許可のダイアログを出さない）。画像が無ければ呼ばれない
    let onPasteImages: ([NSItemProvider]) -> Void

    @State private var showPhotoPicker = false

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var canPress: Bool {
        guard configured, !adding else { return false }
        return isEmpty || enabled
    }

    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(alignment: .center, spacing: 8) {
                moreButton
                field
                Button {
                    if isEmpty { onWrite() } else { onAdd() }
                } label: {
                    if adding { ProgressView().tint(Theme.paper).controlSize(.small) } else { Image(systemName: "plus") }
                }
                .buttonStyle(RoundAddButtonStyle())
                .disabled(!canPress)
                .accessibilityLabel(isEmpty ? "書く" : "追加")
                .accessibilityIdentifier("entryAdd")
            }
            .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 8)
        }
        .background(Theme.paper.ignoresSafeArea(edges: .bottom))
        // 写真ピッカー（「…」の「写真を足す」から）。外した写真なら一覧に戻し、別の日の写真ならこの日の一覧に足す（アップロードはしない）
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhotos, matching: .images, photoLibrary: .shared())
    }

    /// 手で足すときだけのメニュー（場所と写真は自動で入るので、ここにだけ置く）。小さな丸い灰の枠（Theme のトーン）
    private var moreButton: some View {
        Menu {
            Button("場所を足す", action: onAddPlace).disabled(!configured).accessibilityIdentifier("addPlace")
            Button("写真を足す") { showPhotoPicker = true }.disabled(!configured).accessibilityIdentifier("addPhotos")
            // 画像だけのクリップボードを書く画面へ（写真を追加と同じ扱い）。PasteButton は OS が許可を扱うので
            // 「このアプリにペーストを許可しますか」のダイアログは出ない（勝手に UIPasteboard を読まない）
            PasteButton(supportedContentTypes: [.image]) { providers in onPasteImages(providers) }
                .labelStyle(.titleOnly)
                .disabled(!configured)
                .accessibilityIdentifier("pasteImages")
        } label: {
            Text("…").font(Theme.gothic(15, weight: .medium)).foregroundStyle(Theme.muted)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .overlay(Circle().strokeBorder(Theme.line, lineWidth: Theme.hairline))
        .accessibilityLabel("もっと")
        .accessibilityIdentifier("entryMore")
    }

    private var field: some View {
        HStack(alignment: .center, spacing: 6) {
            TextField("かけらを書く", text: $text, axis: .vertical)
            .lineLimit(1...5)
            .focused(focused)
            .font(Theme.gothic(15))
            .foregroundStyle(Theme.ink)
            .accessibilityIdentifier("entryText")
            timeChip
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6)
        .frame(minHeight: 40)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.line, lineWidth: Theme.hairline))
    }

    /// 欄の中の時刻（等幅）。押すと時刻の選び方が開く（システムの DatePicker を透明にして重ねる）
    private var timeChip: some View {
        TimelineView(.everyMinute) { _ in
            let shown = followsNow ? JST.now : at
            Text(JST.time(shown))
                .font(Theme.mono(12)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 6).frame(minHeight: 28)
                .overlay {
                    DatePicker("時刻", selection: Binding(get: { followsNow ? JST.now : at }, set: { at = $0; onTimeChanged() }),
                               in: range, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .environment(\.timeZone, JST.timeZone)
                        .environment(\.locale, Locale(identifier: "ja_JP"))
                        .colorMultiply(.clear)
                }
                .clipped()
                .accessibilityElement(children: .combine)
                .accessibilityLabel("時刻 \(JST.time(shown))")
                .accessibilityIdentifier("entryTime")
        }
    }
}

/// 「…」→「場所を足す」で開く小さなシート（.sheet・medium）。時刻（初期値は帯と同じ考え方）と名前を入れる。
/// 追加の動きは今の場所の追加と同じ（ジオコーディング込み・DayView.addPlace が同じ API を呼ぶ）。
/// **追加はボタンだけ**（onSubmit を付けない。日本語入力の確定の Enter で追加しない）
struct AddPlaceSheet: View {
    @State private var name = ""
    @State var at: Date
    let range: ClosedRange<Date>
    let adding: Bool
    let onAdd: (String, Date) -> Void
    @Environment(\.dismiss) private var dismiss

    private var isEmpty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                DatePicker("時刻", selection: $at, in: range, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, JST.timeZone)
                    .environment(\.locale, Locale(identifier: "ja_JP"))
                    .font(Theme.gothic(15))
                    .accessibilityIdentifier("addPlaceTime")
                TextField("場所の名前", text: $name)
                    .font(Theme.gothic(15))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.line, lineWidth: Theme.hairline))
                    .accessibilityIdentifier("addPlaceName")
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("場所を足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if adding {
                        ProgressView()
                    } else {
                        Button("足す") { onAdd(name, at) }
                            .disabled(isEmpty)
                            .accessibilityIdentifier("addPlaceSubmit")
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - 写真

/// 別の日に撮った写真を、その日の一覧に足した印（写真は端末にしか無いので、印も端末の UserDefaults に置く）
enum PhotoAdds {
    private static let key = "kakera.timeline.addedPhotos"

    private static var all: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func refs(on day: String) -> [String] { all[day] ?? [] }

    static func add(_ ref: String, on day: String) {
        var a = all
        var list = a[day] ?? []
        if !list.contains(ref) { list.append(ref) }
        a[day] = list
        all = a
    }

    #if DEBUG
    static func removeAll() { UserDefaults.standard.removeObject(forKey: key) }
    #endif

    static func remove(_ ref: String, on day: String) {
        var a = all
        a[day]?.removeAll { $0 == ref }
        if a[day]?.isEmpty == true { a[day] = nil }
        all = a
    }
}

/// 一覧の写真を全画面で見る。左右で同じ日の写真を送る。閉じるボタン（下へ払っても閉じる）
struct PhotoViewer: View {
    let photos: [TimelinePhoto]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(photos.enumerated()), id: \.element.ref) { i, p in
                    FullAsset(asset: p.asset).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .accessibilityIdentifier("photoViewer")
            HStack {
                if photos.indices.contains(index) {
                    Text(JST.time(photos[index].shownAt)).font(Theme.mono(13)).foregroundStyle(.white.opacity(0.85))
                    Text("\(index + 1) / \(photos.count)").font(Theme.mono(11)).foregroundStyle(.white.opacity(0.6))
                        .accessibilityIdentifier("photoViewerIndex")
                }
                Spacer()
                Button("閉じる") { dismiss() }
                    .font(Theme.gothic(13, weight: .medium)).foregroundStyle(.white)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("closeViewer")
            }
            .padding(.horizontal, 18)
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.height > 120, abs(v.translation.width) < v.translation.height { dismiss() }
        })
    }
}

/// 全画面の一枚（画面の大きさで読む。iCloud にしか無い写真も取りに行く）
struct FullAsset: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .task(id: asset.localIdentifier) {
                let opts = PHImageRequestOptions()
                opts.deliveryMode = .opportunistic
                opts.isNetworkAccessAllowed = true
                let px = CGSize(width: g.size.width * displayScale, height: g.size.height * displayScale)
                PHImageManager.default().requestImage(for: asset, targetSize: px, contentMode: .aspectFit, options: opts) { img, _ in
                    if let img { Task { @MainActor in image = img } }
                }
            }
        }
    }
}

/// 一覧で写真を読む前の案内（理由を出してから求める）・拒否・限定のときの一行
struct PhotoAccessNote: View {
    let status: PHAuthorizationStatus
    let onRequest: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch status {
        case .notDetermined:
            VStack(alignment: .leading, spacing: 6) {
                Text("その日に撮った写真も、撮った時刻の位置に並べられます。写真は端末から読むだけで、どこにも上げません。")
                    .font(Theme.gothic(12)).foregroundStyle(Theme.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Button("写真を並べる") { onRequest() }
                    .buttonStyle(CTAButtonStyle())
                    .padding(.top, 4)
                    .accessibilityIdentifier("allowTimelinePhotos")
            }
            .noteBox()
            .padding(.vertical, 6)
        case .denied, .restricted:
            HStack(spacing: 8) {
                Text("写真へのアクセスが無いので、写真は並びません").font(Theme.gothic(11)).foregroundStyle(Theme.muted)
                Button("設定") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                    .buttonStyle(LinkButtonStyle(color: Theme.accent))
            }
        case .limited:
            Text("選んだ写真だけが並んでいます").font(Theme.gothic(11)).foregroundStyle(Theme.muted).padding(.vertical, 4)
        default:
            EmptyView()
        }
    }
}
