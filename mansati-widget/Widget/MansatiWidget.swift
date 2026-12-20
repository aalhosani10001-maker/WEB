import WidgetKit
import SwiftUI
import AppIntents
import Security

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

// التبادل مع التطبيق: بعد التوقيع الخارجي قد تتغير معرّفات المجموعة،
// فنقرأ المسموح من ملف التوقيع ونستعمل كل القنوات: مجلدات المجموعات + سلسلة المفاتيح المشتركة
// قراءة متسامحة للّقطة (لا تفشل لو اختلف نوع حقل)
enum Diag { static var last = "" }
func str(_ v: Any?) -> String? { if let s = v as? String { return s }; if let n = v as? NSNumber { return n.stringValue }; return nil }
func parseItem(_ d: [String: Any]) -> Item? {
    guard let id = str(d["id"]) else { return nil }
    let eps = (d["unseen"] as? [[String: Any]])?.compactMap { e -> Ep? in
        guard let i = str(e["id"]) else { return nil }
        return Ep(id: i, code: str(e["code"]) ?? "")
    }
    return Item(id: id, title: str(d["title"]) ?? "", poster: str(d["poster"]), badge: str(d["badge"]), note: str(d["note"]),
                soon: (d["soon"] as? NSNumber)?.boolValue, unseen: eps)
}
func parseSnap(_ data: Data) -> Snap? {
    guard let o = try? JSONSerialization.jsonObject(with: data) else { Diag.last = "نص غير مقروء \(data.count)"; return nil }
    guard let d = o as? [String: Any] else { Diag.last = "شكل غير متوقع"; return nil }
    let mine = (d["mine"] as? [[String: Any]] ?? []).compactMap(parseItem)
    let soon = (d["soon"] as? [[String: Any]] ?? []).compactMap(parseItem)
    Diag.last = "مسلسلات \(mine.count) · قريباً \(soon.count)"
    return Snap(updated: (d["updated"] as? NSNumber)?.doubleValue ?? 0, mine: mine, soon: soon)
}

enum Shared {
    static let entitlements: [String: Any] = {
        var dirs = [Bundle.main.bundleURL]
        if Bundle.main.bundleURL.pathExtension == "appex" { dirs.append(Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()) }
        for d in dirs {
            guard let raw = try? Data(contentsOf: d.appendingPathComponent("embedded.mobileprovision")),
                  let a = raw.range(of: Data("<?xml".utf8)),
                  let b = raw.range(of: Data("</plist>".utf8), in: a.lowerBound..<raw.endIndex),
                  let p = try? PropertyListSerialization.propertyList(from: raw.subdata(in: a.lowerBound..<b.upperBound), format: nil) as? [String: Any],
                  let e = p["Entitlements"] as? [String: Any] else { continue }
            return e
        }
        return [:]
    }()
    static let folders: [URL] = {
        let groups = (entitlements["com.apple.security.application-groups"] as? [String]) ?? []
        return Array(Set(groups + [groupID])).sorted().compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }()
    static let keyGroups: [String] = {
        let list = (entitlements["keychain-access-groups"] as? [String]) ?? []
        return list.filter { $0 != "com.apple.token" }.flatMap { $0.hasSuffix("*") ? [String($0.dropLast()) + "mansati"] : [$0] }
    }()
    static var channels: Int { folders.count + keyGroups.count }

    static func readAll(_ name: String) -> [Data] {
        var out = folders.compactMap { try? Data(contentsOf: $0.appendingPathComponent("mansati-\(name).json")) }
        for g in keyGroups {
            var q = query(name, g); q[kSecReturnData] = true; q[kSecMatchLimit] = kSecMatchLimitOne
            var r: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data { out.append(d) }
        }
        return out
    }
    static func writeAll(_ name: String, _ data: Data) {
        for f in folders { try? data.write(to: f.appendingPathComponent("mansati-\(name).json"), options: [.atomic]) }
        for g in keyGroups {
            let q = query(name, g)
            if SecItemUpdate(q as CFDictionary, [kSecValueData: data] as CFDictionary) == errSecItemNotFound {
                var add = q; add[kSecValueData] = data; add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
                SecItemAdd(add as CFDictionary, nil)
            }
        }
    }
    static func query(_ name: String, _ g: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "mansati", kSecAttrAccount: name, kSecAttrAccessGroup: g]
    }

    static func load() -> Snap? {
        readAll("widget").compactMap { parseSnap($0) }.max { $0.updated < $1.updated }
    }
    static func save(_ s: Snap) { if let d = try? JSONEncoder().encode(s) { writeAll("widget", d) } }
    static func addPending(ep: String, show: String) {
        let lists = readAll("pending").compactMap { (try? JSONSerialization.jsonObject(with: $0)) as? [[String: String]] }
        var arr = lists.max { $0.count < $1.count } ?? []
        arr.append(["ep": ep, "show": show])
        if let d = try? JSONSerialization.data(withJSONObject: arr) { writeAll("pending", d) }
    }
    static func posterFile(_ id: String) -> URL? {
        guard let base = folders.first ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = base.appendingPathComponent("posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(id.replacingOccurrences(of: ":", with: "_") + ".jpg")
    }
}

// قناة السحابة: مستند باسم معرّف الجهاز للمطوّر — نفسه للتطبيق والودجت، ولا يحتاج صلاحيات توقيع
enum Cloud {
    static var key: String? { Bundle.main.object(forInfoDictionaryKey: "MNFirebaseKey") as? String }
    static var project: String? { Bundle.main.object(forInfoDictionaryKey: "MNFirebaseProject") as? String }
    static var lastStatus = 0
    static func url(_ suffix: String) -> URL? {
        guard let k = key, let p = project, let v = UIDevice.current.identifierForVendor?.uuidString.lowercased() else { return nil }
        return URL(string: "https://firestore.googleapis.com/v1/projects/\(p)/databases/(default)/documents/widgets/w-\(v)\(suffix)?key=\(k)")
    }
    static func get(_ suffix: String) async -> String? {
        guard let u = url(suffix) else { lastStatus = -2; return nil }
        guard let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 8)) else { lastStatus = -1; return nil }
        lastStatus = (r as? HTTPURLResponse)?.statusCode ?? 0
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let f = j["fields"] as? [String: Any], let js = f["json"] as? [String: Any] else { return nil }
        return js["stringValue"] as? String
    }
    static func put(_ suffix: String, _ json: String) async {
        guard let u = url(suffix) else { return }
        var r = URLRequest(url: u, timeoutInterval: 8); r.httpMethod = "PATCH"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": ["json": ["stringValue": json], "t": ["doubleValue": Date().timeIntervalSince1970]]])
        _ = try? await URLSession.shared.data(for: r)
    }
    static func loadSnap() async -> Snap? {
        guard let s = await get("") else { Diag.last = "لا لقطة في السحابة"; return nil }
        return parseSnap(Data(s.utf8))
    }
}

// آخر لقطة يحفظها الودجت عنده (مجلد الودجت نفسه)
enum Own {
    static var file: URL? { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("mansati-last.json") }
    static func load() -> Snap? { guard let f = file, let d = try? Data(contentsOf: f) else { return nil }; return parseSnap(d) }
    static func save(_ s: Snap) { if let f = file, let d = try? JSONEncoder().encode(s) { try? d.write(to: f, options: .atomic) } }
}

// الأحدث من كل القنوات
func newest(_ list: [Snap?]) -> Snap? { list.compactMap { $0 }.max { $0.updated < $1.updated } }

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
        var loaded = newest([Own.load(), Shared.load()])
        if loaded == nil { loaded = await Cloud.loadSnap() }
        guard var s = loaded, let i = s.mine.firstIndex(where: { $0.id == show }) else { return .result() }
        var it = s.mine[i]
        guard var u = it.unseen, !u.isEmpty else { return .result() }
        let ep = u.removeFirst()
        Shared.addPending(ep: ep.id, show: show)
        it.unseen = u
        if let n = u.first { it.note = "التالية: " + n.code; it.badge = newCount(u.count); it.soon = false }
        else { it.note = "شاهدت كل الحلقات المتوفرة"; it.badge = nil }
        s.mine.remove(at: i); s.mine.insert(it, at: 0)
        s.updated = Date().timeIntervalSince1970
        Own.save(s); Shared.save(s)
        // السحابة: العلامة للتطبيق، واللقطة الجديدة
        var marks: [[String: String]] = []
        if let p = await Cloud.get("-p"), let d = p.data(using: .utf8), let a = try? JSONSerialization.jsonObject(with: d) as? [[String: String]] { marks = a }
        marks.append(["ep": ep.id, "show": show])
        if let d = try? JSONSerialization.data(withJSONObject: marks), let js = String(data: d, encoding: .utf8) { await Cloud.put("-p", js) }
        if let d = try? JSONEncoder().encode(s), let js = String(data: d, encoding: .utf8) { await Cloud.put("", js) }
        return .result()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let snap: Snap?
    let images: [String: UIImage]
    var step: Int = 0
}

// 4.4: الصغير يتقلّب بين المسلسلات — كل ربع ساعة تلقائياً، وبزر «التالي»
enum Rot {
    static func get() -> Int { UserDefaults.standard.integer(forKey: "mn_rot") }
    static func bump() { UserDefaults.standard.set(get() + 1, forKey: "mn_rot") }
}
struct NextShow: AppIntent {
    static var title: LocalizedStringResource = "المسلسل التالي"
    init() {}
    func perform() async throws -> some IntentResult { Rot.bump(); return .result() }
}
func rotating(_ s: Snap?) -> [Item] {
    let m = s?.mine ?? []
    let aired = m.filter { !($0.unseen ?? []).isEmpty }
    return aired.isEmpty ? m : aired
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snap: nil, images: [:]) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        let s = newest([Own.load(), Shared.load()])
        completion(Entry(date: .now, snap: s, images: cachedImages(s, limit: 8)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let s = newest([Own.load(), Shared.load(), await Cloud.loadSnap()])
            if let s { Own.save(s) }
            await fetchPosters(s, limit: 8)
            let imgs = cachedImages(s, limit: 8)
            let n = max(1, min(rotating(s).count, 12))
            let entries = (0..<n).map { k in Entry(date: Date().addingTimeInterval(Double(k) * 15 * 60), snap: s, images: imgs, step: k) }
            completion(Timeline(entries: entries, policy: .atEnd))
        }
    }
    func wanted(_ s: Snap?, limit: Int) -> [Item] { Array(((s?.mine ?? []) + (s?.soon ?? [])).prefix(limit + 8)) }
    func fetchPosters(_ s: Snap?, limit: Int) async {
        for it in wanted(s, limit: limit) {
            guard let p = it.poster, let url = URL(string: p), let f = Shared.posterFile(it.id), !FileManager.default.fileExists(atPath: f.path) else { continue }
            if let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 6)), let img = UIImage(data: data),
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
    // 4.4: نهار وليل حسب الجوال (نفس ألوان التطبيق)
    static func dyn(_ night: UInt32, _ day: UInt32) -> Color {
        func c(_ v: UInt32) -> UIColor { UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        return Color(UIColor { $0.userInterfaceStyle == .light ? c(day) : c(night) })
    }
    static let mnBg = dyn(0x12151C, 0xF6F4EF)
    static let mnCard = dyn(0x252B36, 0xECE8E0)
    static let mnAccent = dyn(0x5EC4B6, 0x0F766E)
    static let mnOnAccent = dyn(0x0E2B27, 0xFFFFFF)
    static let mnGold = dyn(0xF2C94C, 0xC98A0B)
    static let mnText = dyn(0xE6E8EB, 0x1B1B1B)
    static let mnDim = dyn(0x8A93A3, 0x77736B)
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
        // 4.7: «نزلت اليوم · باقي 8» = جزء أصفر + جزء داكن
        let parts = text.components(separatedBy: " · ")
        if parts.count == 2, parts[0].hasPrefix("نزلت") {
            let today = parts[0] == "نزلت اليوم"
            HStack(spacing: 0) {
                Text(parts[0]).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(today ? Color(red: 0.96, green: 0.72, blue: 0) : Color(red: 0.95, green: 0.87, blue: 0.64))
                    .foregroundStyle(Color(red: 0.16, green: 0.11, blue: 0))
                Text(parts[1]).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Color.black.opacity(0.85)).foregroundStyle(Color.white)
            }
            .font(.system(size: 9, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            .clipShape(Capsule())
        } else {
            Text(text).font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(soon ? Color.mnGold : Color.mnAccent, in: Capsule())
                .foregroundStyle(soon ? Color.black : Color.mnOnAccent)
        }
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
            Text("رمز \(Shared.channels) · \(Cloud.key == nil ? "بلا سحابة" : "سحابة \(Cloud.lastStatus)") · \(Diag.last)").font(.system(size: 9)).foregroundStyle(Color.mnDim.opacity(0.7))
        }
    }
}

// الصغير: أول مسلسل في «مسلسلاتي» (آخر ما شاهدته)
struct SmallView: View {
    let e: Entry
    var body: some View {
        let list = rotating(e.snap)
        if !list.isEmpty {
            let i = (Rot.get() + e.step) % list.count
            let it = list[i]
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
            .overlay(alignment: .topLeading) {
                if list.count > 1 {
                    Button(intent: NextShow()) {
                        HStack(spacing: 2) {
                            Text("\(i + 1)/\(list.count)").font(.system(size: 9, weight: .bold))
                            Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(Color.mnAccent).padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.mnCard, in: Capsule())
                    }.buttonStyle(.plain).environment(\.layoutDirection, .leftToRight)
                }
            }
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
