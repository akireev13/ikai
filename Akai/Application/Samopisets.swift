import SwiftUI
import Darwin

enum Tally {
    static var counts: [String: Int] = [:]
    static var lines: [String] = []
    static var fat = 0
    static var seen = 0

    static func hit(_ name: String) {
        counts[name, default: 0] += 1
    }

    static func env(_ place: String, _ values: EnvironmentValues) {
        hit("env-" + place)
        guard (counts["env-" + place] ?? 0) % 60 == 1, lines.count < 4000 else { return }
        let text = "\(values)"
        var found: [String] = []
        for key in ["TextStyleKey", "ontWeight", "LegibilityWeight", "FontKey", "DefaultFont"] {
            var from = text.startIndex
            var times = 0
            while times < 2, let range = text.range(of: key, range: from..<text.endIndex) {
                found.append(String(text[range.lowerBound...].prefix(500)))
                from = range.upperBound
                times += 1
            }
        }
        lines.append("ENV \(place) length \(text.count) weights \(text.components(separatedBy: "FontWeight").count - 1) | " + found.joined(separator: " || ").replacingOccurrences(of: "\n", with: " "))
    }

    static func second(_ label: String) {
        lines.append("TICK \(label) " + counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
        counts.removeAll()
    }

    static func save(_ url: URL) {
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

final class StackSampler {
    private let thread: thread_act_t
    private var stacks: [[UInt]: Int] = [:]
    private var running = true
    private let done = DispatchSemaphore(value: 0)

    init(_ thread: thread_act_t) {
        self.thread = thread
    }

    func start() {
        Thread.detachNewThread { [self] in
            let frames = UnsafeMutablePointer<UInt>.allocate(capacity: 260)
            while running {
                let depth = grab(frames)
                if depth > 0 {
                    stacks[Array(UnsafeBufferPointer(start: frames, count: depth)), default: 0] += 1
                }
                usleep(10_000)
            }
            done.signal()
        }
    }

    private func grab(_ frames: UnsafeMutablePointer<UInt>) -> Int {
#if arch(arm64)
        guard thread_suspend(thread) == KERN_SUCCESS else { return 0 }
        defer { thread_resume(thread) }
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                thread_get_state(thread, 6, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        frames[0] = UInt(state.__pc)
        var depth = 1
        var frame = UInt(state.__fp)
        while depth < 258, frame != 0, frame % 8 == 0 {
            var pair: (UInt, UInt) = (0, 0)
            var size: vm_size_t = 0
            let read = withUnsafeMutablePointer(to: &pair) {
                vm_read_overwrite(mach_task_self_, vm_address_t(frame), 16, vm_address_t(UInt(bitPattern: $0)), &size)
            }
            guard read == KERN_SUCCESS, pair.1 != 0 else { break }
            frames[depth] = pair.1 & 0x0000_007F_FFFF_FFFF
            depth += 1
            guard pair.0 > frame else { break }
            frame = pair.0
        }
        return depth
#else
        return 0
#endif
    }

    func stop(_ url: URL) {
        running = false
        done.wait()
        var names: [UInt: Int] = [:]
        var table: [String] = []
        var known: [String: Int] = [:]
        func index(_ address: UInt) -> Int {
            if let ready = names[address] { return ready }
            var info = Dl_info()
            var name = "?"
            if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
                let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
                name = image + "`" + (info.dli_sname.map { String(cString: $0) } ?? String(format: "0x%lx", address - UInt(bitPattern: info.dli_fbase)))
            }
            let place = known[name] ?? table.count
            if place == table.count {
                table.append(name)
                known[name] = place
            }
            names[address] = place
            return place
        }
        var rows: [String] = []
        for (stack, count) in stacks {
            rows.append("\(count) " + stack.map { String(index($0)) }.joined(separator: " "))
        }
        let text = table.enumerated().map { "S \($0.offset) \($0.element)" }.joined(separator: "\n") + "\n" + rows.joined(separator: "\n")
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
