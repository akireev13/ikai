import Foundation

func text(_ bytes: Int64?) -> String {
    bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .binary) } ?? "?"
}

@main
@MainActor
struct Main {
    static let size: Int64 = 4_404_019
    static let hub = CommandLine.arguments[1]
    static var failures = 0

    static func check(_ ok: Bool, _ title: String) {
        if !ok { failures += 1 }
        print((ok ? "PASS " : "FAIL ") + title)
    }

    static func sent(_ id: String) async -> Int64 {
        guard let url = URL(string: hub + "/sent?id=" + id), let (data, _) = try? await URLSession.shared.data(from: url) else { return -1 }
        return Int64(String(decoding: data, as: UTF8.self)) ?? -1
    }

    static func watch(_ transfer: FileTransfer, id: String, limit: Double = 20) async -> [(Int64, Int64?, Double?, Int64)] {
        var rows: [(Int64, Int64?, Double?, Int64)] = []
        let start = Date()
        while transfer.isLoading, Date().timeIntervalSince(start) < limit {
            let real = await sent(id)
            guard transfer.isLoading else { break }
            rows.append((transfer.received, transfer.expected, transfer.fraction, real))
            try? await Task.sleep(for: .milliseconds(450))
        }
        for row in rows {
            print("   shown \(text(row.0)) of \(text(row.1)), bar \(row.2.map { String(Int($0 * 100)) + "%" } ?? "spinner"), really sent \(text(row.3))")
        }
        return rows
    }

    static func main() async {
        for (kind, known) in [("plain", size), ("chunked", size), ("chunked", nil), ("gzip", size), ("gzipchunked", size), ("chunked", 1_000_000)] as [(String, Int64?)] {
            let id = UUID().uuidString
            let file = ChatAttachment(name: "probe.html", size: known, url: URL(string: "\(hub)/\(kind)?seconds=5&id=\(id)"))
            print("== \(kind), size from the chat: \(text(known))")
            let transfer = FileTransfer()
            transfer.load(file)
            let rows = await watch(transfer, id: id)
            let counts = rows.map(\.0)
            check(transfer.localURL != nil, "\(kind) \(text(known)): downloaded")
            if let local = transfer.localURL {
                let saved = (try? FileManager.default.attributesOfItem(atPath: local.path)[.size] as? Int64) ?? nil
                check(saved == size, "\(kind) \(text(known)): saved whole, \(saved ?? -1)")
            }
            check(Set(counts).count >= 6 && zip(counts, counts.dropFirst()).allSatisfy { $0 <= $1 }, "\(kind) \(text(known)): the number grows step by step, \(Set(counts).count) values")
            check(rows.allSatisfy { $0.1 == nil || $0.0 <= $0.1! }, "\(kind) \(text(known)): never more than the whole")
            if !kind.hasPrefix("gzip") {
                check(rows.allSatisfy { abs($0.0 - $0.3) < 700_000 }, "\(kind) \(text(known)): matches what the server really sent")
            }
            if known == size {
                check(rows.allSatisfy { ($0.1 ?? 0) > 1_000_000 }, "\(kind): the whole size is a real size")
            }
        }
        let id = UUID().uuidString
        let file = ChatAttachment(name: "probe.html", size: size, url: URL(string: "\(hub)/plain?seconds=5&id=\(id)"))
        let transfer = FileTransfer()
        transfer.load(file)
        try? await Task.sleep(for: .seconds(3))
        transfer.cancel()
        check(transfer.phase == .idle, "cancel stops the download")
        transfer.load(file)
        check(transfer.received == 0 && transfer.expected == size, "a new start begins from zero")
        print("== cancelled and started again")
        _ = await watch(transfer, id: id)
        check(transfer.localURL != nil, "the second start finishes")
        print("FAILURES \(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
