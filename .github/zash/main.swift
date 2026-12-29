import AppKit
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
struct Job { let name: String; let command: String; var stop: Double = 0; var limit: Double = 60; var slow = false }
let kind = CommandLine.arguments[1]
let folder = CommandLine.arguments[2]
let helper: URL? = kind == "full" ? MacHelper.scriptURL : nil
print("STATE", MacHelper.state(), "HELPER", helper?.path ?? "-")
if let index = CommandLine.arguments.firstIndex(of: "--script") {
    FileManager.default.createFile(atPath: CommandLine.arguments[index + 1], contents: Data(MacHelper.script.utf8))
    print("WROTE"); exit(0)
}
let jobs = try! JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile()) as! [[String: Any]]
Task {
    for job in jobs {
        let name = job["name"] as! String
        let cancel = MacCancel()
        let pump = MacOutputPump()
        let slow = job["slow"] as? Bool ?? false
        let live = MacTailBuffer(limit: 4096)
        let flusher = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !slow { for (_, text) in pump.take(all: false) { live.append(Data(text.utf8)) } }
            }
        }
        if let stop = job["stop"] as? Double {
            DispatchQueue.global().asyncAfter(deadline: .now() + stop) { cancel.cancel() }
        }
        var line: [String: Any] = ["name": name]
        do {
            let r = try await MacRunner.run(command: job["command"] as! String, directory: folder, timeout: job["limit"] as? Double ?? 60, helper: helper, cancel: cancel, sink: { pump.add($0, $1) })
            line["exit"] = r.exit.map { Int($0) } ?? -1
            line["out"] = String(r.stdout.suffix(1500)); line["outsize"] = r.stdout.utf8.count
            line["err"] = String(r.stderr.suffix(1500))
            line["seconds"] = (r.duration * 100).rounded() / 100
            line["cancelled"] = r.cancelled; line["timedout"] = r.timedOut
        } catch let error as MacFailure {
            line["failure"] = error.code + ": " + error.message
        } catch { line["failure"] = "\(error)" }
        flusher.cancel()
        var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
        line["memory"] = usage.ru_maxrss / 1024 / 1024
        let left = pump.take(all: true)
        line["pump"] = left.map { "\($0.0):\($0.1.utf8.count):\($0.1.prefix(60))" }
        line["live"] = String(live.text.suffix(400))
        let data = try! JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes])
        print("JOB " + String(decoding: data, as: UTF8.self))
        fflush(stdout)
    }
    exit(0)
}
RunLoop.main.run()
