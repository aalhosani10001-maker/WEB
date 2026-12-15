import WidgetKit
import SwiftUI
import AppIntents

// ودجت «منصّاتي»: يقرأ لقطة «مسلسلاتي» التي يكتبها التطبيق في المجلد المشترك
let groupID = "group.com.abdelaziz.mansati"

struct Ep: Codable, Hashable { let id: String; let code: String }
struct Item: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var poster: String?
    var badge: String?
    var note: String?
    var soon: Bool?
    var unseen: [Ep]?
}
struct Snap: Codable { var updated: Double; var mine: [Item]; var soon: [Item] }

enum Shared {
    static var dir: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) }
    static func load() -> Snap? {
        guard let d = dir, let data = try? Data(contentsOf: d.appendingPathComponent("widget.json")) else { return nil }
        return try? JSONDecoder().decode(Snap.self, from: data)
    }
    static func save(_ s: Snap) {
        guard let d = dir, let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: d.appendingPathComponent("widget.json"), options: .atomic)
    }
    static func addPending(ep: String, show: String) {
        guard let d = dir else { return }
        let f = d.appendingPathComponent("pending.json")
        var arr = (try? JSONSerialization.jsonObject(with: Data(contentsOf: f))) as? [[String: String]] ?? []
        arr.append(["ep": ep, "show": show])
        if let data = try? JSONSerialization.data(withJSONObject: arr) { try? data.write(to: f, options: .atomic) }
    }
    static func posterFile(_ id: String) -> URL? {
        guard let d = dir else { return nil }
        let folder = d.appendingPathComponent("posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(id.replacingOccurrences(of: ":", with: "_") + ".jpg")
    }
}

func newCount(_ n: Int) -> String {
    switch n {
    case 1: return "حلقة جديدة"
    case 2: return "حلقتان جديدتان"
    case 3...10: return "\(n) حلقات جديدة"
    default: return "\(n) حلقة جديدة"
    }
}

// زر «شاهدت»: يعلّم الحلقة التالية، وينقل المسلسل لأول القائمة
struct MarkSeen: AppIntent {
    static var title: LocalizedStringResource = "شاهدت الحلقة"
    @Parameter(title: "المسلسل") var show: String
    init() {}
    init(show: String) { self.show = show }
    func perform() async throws -> some IntentResult {
        guard var s = Shared.load(), let i = s.mine.firstIndex(where: { $0.id == show }) else { return .result() }
        var it = s.mine[i]
        guard var u = it.unseen, !u.isEmpty else { return .result() }
        let ep = u.removeFirst()
        Shared.addPending(ep: ep.id, show: show)
        it.unseen = u
        if let n = u.first { it.note = "التالية: " + n.code; it.badge = newCount(u.count); it.soon = false }
        else { it.note = "شاهدت كل الحلقات المتوفرة"; it.badge = nil }
        s.mine.remove(at: i); s.mine.insert(it, at: 0)
        Shared.save(s)
        return .result()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let snap: Snap?
    let images: [String: UIImage]
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snap: nil, images: [:]) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let s = Shared.load()
        completion(Entry(date: .now, snap: s, images: cachedImages(s, limit: 8)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let s = Shared.load()
            await fetchPosters(s, limit: 8)
            let e = Entry(date: .now, snap: s, images: cachedImages(s, limit: 8))
            completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
    func wanted(_ s: Snap?, limit: Int) -> [Item] { Array(((s?.mine ?? []) + (s?.soon ?? [])).prefix(limit + 6)) }
    func fetchPosters(_ s: Snap?, limit: Int) async {
        for it in wanted(s, limit: limit) {
            guard let p = it.poster, let url = URL(string: p), let f = Shared.posterFile(it.id), !FileManager.default.fileExists(atPath: f.path) else { continue }
            if let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data),
               let small = img.preparingThumbnail(of: CGSize(width: 160, height: 240)), let jpg = small.jpegData(compressionQuality: 0.8) {
                try? jpg.write(to: f, options: .atomic)
            }
        }
    }
    func cachedImages(_ s: Snap?, limit: Int) -> [String: UIImage] {
        var out: [String: UIImage] = [:]
        for it in wanted(s, limit: limit) {
            if let f = Shared.posterFile(it.id), let img = UIImage(contentsOfFile: f.path) { out[it.id] = img }
        }
        return out
    }
}

// الألوان من ثيم «ليل هادئ»
extension Color {
    static let mnBg = Color(red: 0x12/255, green: 0x15/255, blue: 0x1C/255)
    static let mnCard = Color(red: 0x25/255, green: 0x2B/255, blue: 0x36/255)
    static let mnAccent = Color(red: 0x5E/255, green: 0xC4/255, blue: 0xB6/255)
    static let mnOnAccent = Color(red: 0x0E/255, green: 0x2B/255, blue: 0x27/255)
    static let mnGold = Color(red: 0xF2/255, green: 0xC9/255, blue: 0x4C/255)
    static let mnText = Color(red: 0xE6/255, green: 0xE8/255, blue: 0xEB/255)
    static let mnDim = Color(red: 0x8A/255, green: 0x93/255, blue: 0xA3/255)
}

func link(_ id: String) -> URL { URL(string: "mansati://open?id=" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id))! }

struct Poster: View {
    let item: Item; let image: UIImage?
    var body: some View {
        ZStack {
            Color.mnCard
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "tv").foregroundStyle(Color.mnDim) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct Badge: View {
    let text: String; let soon: Bool
    var body: some View {
        Text(text).font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(soon ? Color.mnGold : Color.mnAccent, in: Capsule())
            .foregroundStyle(soon ? Color.black : Color.mnOnAccent)
    }
}

struct SeenButton: View {
    let item: Item; var big = false
    var body: some View {
        if let u = item.unseen, !u.isEmpty {
            Button(intent: MarkSeen(show: item.id)) {
                if big {
                    Label("شاهدت", systemImage: "checkmark").font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(Color.mnAccent, in: Capsule()).foregroundStyle(Color.mnOnAccent)
                } else {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy))
                        .frame(width: 24, height: 24).background(Color.mnAccent, in: Circle()).foregroundStyle(Color.mnOnAccent)
                }
            }.buttonStyle(.plain)
        }
    }
}

struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "tv").font(.title2).foregroundStyle(Color.mnAccent)
            Text("افتح «منصّاتي» مرة لتظهر مسلسلاتك هنا").font(.caption).multilineTextAlignment(.center).foregroundStyle(Color.mnDim)
        }
    }
}

// الصغير: أول مسلسل في «مسلسلاتي» (آخر ما شاهدته)
struct SmallView: View {
    let e: Entry
    var body: some View {
        if let it = e.snap?.mine.first {
            HStack(alignment: .top, spacing: 8) {
                Poster(item: it, image: e.images[it.id]).frame(width: 52, height: 78)
                VStack(alignment: .leading, spacing: 4) {
                    Text(it.title).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.mnText).lineLimit(2)
                    if let b = it.badge { Badge(text: b, soon: it.soon ?? false) }
                    if let n = it.note { Text(n).font(.system(size: 10)).foregroundStyle(Color.mnDim).lineLimit(2) }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) { SeenButton(item: it, big: true) }
            .widgetURL(link(it.id))
        } else { EmptyStateView() }
    }
}

struct Tile: View {
    let it: Item; let img: UIImage?
    var body: some View {
        Link(destination: link(it.id)) {
            VStack(spacing: 3) {
                Poster(item: it, image: img)
                    .overlay(alignment: .top) { if let b = it.badge { Badge(text: b, soon: it.soon ?? false).padding(3) } }
                    .overlay(alignment: .bottomLeading) { SeenButton(item: it).padding(3) }
                Text(it.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.mnText).lineLimit(1)
            }
        }
    }
}

struct MediumView: View {
    let e: Entry
    var body: some View {
        if let mine = e.snap?.mine, !mine.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("مسلسلاتي").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.mnText)
                HStack(spacing: 8) {
                    ForEach(Array(mine.prefix(4))) { Tile(it: $0, img: e.images[$0.id]) }
                    ForEach(0..<max(0, 4 - mine.count), id: \.self) { _ in Color.clear }
                }
            }
        } else { EmptyStateView() }
    }
}

struct LargeView: View {
    let e: Entry
    var body: some View {
        if let s = e.snap, !(s.mine.isEmpty && s.soon.isEmpty) {
            VStack(alignment: .leading, spacing: 8) {
                Text("مسلسلاتي").font(.system(size: 14, weight: .heavy)).foregroundStyle(Color.mnText)
                HStack(spacing: 8) {
                    ForEach(Array(s.mine.prefix(4))) { Tile(it: $0, img: e.images[$0.id]) }
                    ForEach(0..<max(0, 4 - s.mine.count), id: \.self) { _ in Color.clear }
                }.frame(height: 150)
                if !s.soon.isEmpty {
                    Text("قريباً").font(.system(size: 14, weight: .heavy)).foregroundStyle(Color.mnText).padding(.top, 2)
                    ForEach(Array(s.soon.prefix(4))) { it in
                        Link(destination: link(it.id)) {
                            HStack(spacing: 8) {
                                Poster(item: it, image: e.images[it.id]).frame(width: 26, height: 39)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(it.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.mnText).lineLimit(1)
                                    if let n = it.note { Text(n).font(.system(size: 10)).foregroundStyle(Color.mnDim).lineLimit(1) }
                                }
                                Spacer(minLength: 4)
                                if let b = it.badge { Badge(text: b, soon: true) }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        } else { EmptyStateView() }
    }
}

struct WidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    let e: Entry
    var body: some View {
        Group {
            switch family {
            case .systemSmall: SmallView(e: e)
            case .systemLarge: LargeView(e: e)
            default: MediumView(e: e)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(for: .widget) { Color.mnBg }
    }
}

@main
struct MansatiWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MansatiWidget", provider: Provider()) { WidgetEntryView(e: $0) }
            .configurationDisplayName("منصّاتي")
            .description("مسلسلاتي والحلقات القادمة، مع زر «شاهدت».")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
