import Foundation
import Security
import SwiftUI
import WidgetKit

let PROBE_RELOAD = false

struct NeronHomeEntry: TimelineEntry {
    let date: Date
    let snapshot: NeronWidgetSnapshot
    var step = 0
}

struct NeronHomeProvider: TimelineProvider {
    func placeholder(in context: Context) -> NeronHomeEntry {
        NeronHomeEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (NeronHomeEntry) -> Void) {
        if context.isPreview {
            completion(NeronHomeEntry(date: .now, snapshot: NeronWidgetFeed.cached() ?? .sample))
            return
        }
        Task {
            completion(NeronHomeEntry(date: .now, snapshot: await NeronWidgetFeed.load()))
        }
    }

    static let steps: [NeronWidgetChat.State] = [.thinking, .unread, .thinking, .waiting]

    static func scripted(_ index: Int) -> NeronWidgetSnapshot {
        let state = steps[index % steps.count]
        return NeronWidgetSnapshot(status: .ready, chats: [
            NeronWidgetChat(id: "c1", title: "План на неделю", state: state),
            NeronWidgetChat(id: "c2", title: "Письмо поставщику", state: .idle),
            NeronWidgetChat(id: "c3", title: "Идеи для отпуска", state: .idle),
        ], updatedAt: .now)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NeronHomeEntry>) -> Void) {
        let key = "probe.\(context.family)"
        let count = UserDefaults.standard.integer(forKey: key)
        if PROBE_RELOAD {
            UserDefaults.standard.set(count + 1, forKey: key)
            completion(Timeline(entries: [NeronHomeEntry(date: .now, snapshot: Self.scripted(count), step: count)], policy: .after(.now.addingTimeInterval(6))))
        } else {
            let entries = (0..<60).map { NeronHomeEntry(date: .now.addingTimeInterval(Double($0) * 6), snapshot: Self.scripted($0), step: $0) }
            completion(Timeline(entries: entries, policy: .atEnd))
        }
        if count >= 0 { return }
        Task {
            let snapshot = await NeronWidgetFeed.load()
            let minutes: Double
            switch snapshot.status {
            case .ready:
                minutes = snapshot.answering ? 3 : snapshot.busy ? 10 : 30
            case .offline:
                minutes = 10
            case .signedOut:
                minutes = 60
            }
            let entry = NeronHomeEntry(date: .now, snapshot: snapshot)
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(minutes * 60))))
        }
    }
}

enum NeronWidgetFeed {
    private struct Credentials: Decodable {
        let baseURL: URL
        let apiKey: String
    }

    private static let cacheKey = "widget.snapshot"

    static func load() async -> NeronWidgetSnapshot {
        guard let credentials = credentials() else {
            store(nil)
            return .signedOut
        }
        var components = URLComponents(url: credentials.baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        var base = components.path
        while base.hasSuffix("/") {
            base.removeLast()
        }
        components.percentEncodedPath = base + "/api/sessions"
        components.queryItems = [URLQueryItem(name: "limit", value: "200")]
        guard let url = components.url else { return fallback() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(credentials.apiKey)", forHTTPHeaderField: "Authorization")
        guard let result = try? await URLSession.shared.data(for: request),
              let http = result.1 as? HTTPURLResponse else { return fallback() }
        if http.statusCode == 401 {
            store(nil)
            return .signedOut
        }
        guard (200..<300).contains(http.statusCode), let snapshot = NeronWidgetSnapshot.parse(result.0) else { return fallback() }
        store(snapshot)
        return snapshot
    }

    static func cached() -> NeronWidgetSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(NeronWidgetSnapshot.self, from: data)
    }

    private static func fallback() -> NeronWidgetSnapshot {
        guard let cached = cached(), cached.updatedAt.timeIntervalSinceNow > -3600 else { return .offline }
        return cached
    }

    private static func store(_ snapshot: NeronWidgetSnapshot?) {
        if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        } else {
            UserDefaults.standard.removeObject(forKey: cacheKey)
        }
    }

    private static func credentials() -> Credentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "dev.kireyeu.ikai",
            kSecAttrAccount as String: "credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }
}

struct NeronHomeWidgetView: View {
    let entry: NeronHomeEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemMedium {
                LabView(step: entry.step)
            } else {
                NeronWidgetSmall(snapshot: entry.snapshot)
            }
        }
        .widgetURL(entry.snapshot.lead.flatMap { NeronActivityAttributes.link($0.id) })
        .containerBackground(for: .widget) {
            NeronWidgetBackground(state: family == .systemSmall ? entry.snapshot.lead?.state : nil)
        }
    }
}

struct NeronHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NeronHome", provider: NeronHomeProvider()) { entry in
            NeronHomeWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("Neron", tableName: "Activity"))
        .description(Text("Whether Neron is thinking and what is unread.", tableName: "Activity"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LabView: View {
    let step: Int
    private let slow = Animation.easeInOut(duration: 1.6)

    private var bar: some View {
        Color.red.frame(width: 40, height: 10)
    }

    private var up: Bool {
        step % 2 == 0
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                cell { bar.offset(y: up ? -25 : 25).animation(slow, value: step) }
                cell { ZStack { if up { bar.offset(y: 25).transition(.offset(y: -50)) } }.animation(slow, value: step) }
                cell { bar.offset(y: 25).id(step).transition(.offset(y: -50)).animation(slow, value: step) }
                cell { bar.offset(y: 25).id(step).transition(.move(edge: .top)).animation(slow, value: step) }
                cell { ZStack { bar.offset(y: 25).id(step).transition(.offset(y: -50)).animation(slow, value: step) }.frame(width: 40, height: 60).mask { Rectangle() } }
                cell { ZStack { bar.offset(y: 25).id(step).transition(.offset(y: -50)).animation(slow, value: step) }.frame(width: 40, height: 60).mask { Canvas { context, size in context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(.white)) } } }
            }
            HStack(spacing: 4) {
                cell { GeometryReader { _ in bar.offset(y: up ? 5 : 45).animation(slow, value: step) } }
                cell { LinearGradient(stops: [Gradient.Stop(color: .white, location: 0), Gradient.Stop(color: .red, location: up ? 0.1 : 0.9), Gradient.Stop(color: .white, location: 1)], startPoint: .top, endPoint: .bottom).animation(slow, value: step) }
                cell { Text(verbatim: up ? "A" : "B").font(.title).foregroundStyle(.black).animation(.easeOut(duration: 0.5).delay(0.95), value: step) }
                cell { bar.id(step).transition(.push(from: .top)).animation(slow, value: step) }
                cell { bar.offset(y: 25).id(step).transition(.asymmetric(insertion: .offset(y: -50), removal: .identity)).animation(slow, value: step) }
                cell { Color.red.mask { Rectangle().frame(width: 40, height: 10).offset(y: up ? -25 : 25).animation(slow, value: step) } }
            }
        }
    }

    private func cell(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack { content() }
            .frame(width: 46, height: 62)
            .background(Color.white)
            .clipped()
    }
}
