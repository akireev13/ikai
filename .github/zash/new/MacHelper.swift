#if os(macOS)
import AppKit
import CryptoKit
import Foundation

enum MacHelper {
    enum State: Equatable {
        case missing
        case outdated
        case older
        case ready

        var works: Bool {
            self == .ready || self == .older
        }
    }

    enum InstallError: LocalizedError {
        case unavailable
        case wrongFolder

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return String(localized: "macOS did not give Neron a folder for the helper.")
            case .wrongFolder:
                return String(localized: "Choose the folder Neron opened, without moving to another one.")
            }
        }
    }

    static let fileName = "akai-run.zsh"

    static let script = """
    #!/bin/zsh
    stop() { kill -$2 -- -$1 2>/dev/null; local child; for child in $(/usr/bin/pgrep -P $1); do stop $child $2; done; kill -$2 $1 2>/dev/null }
    cd -- "$1" 2>/dev/null || { print -u2 -r -- "$3 126"; exit 0 }
    export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
    group=(/usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV')
    [[ -x $group[1] ]] || group=()
    "${group[@]}" /bin/zsh -l -c 'trap - INT QUIT; '"$2" </dev/null &
    pid=$!
    { cat >/dev/null; stop $pid INT; sleep 5; stop $pid TERM; sleep 5; stop $pid KILL } <&0 &
    watch=$!
    wait $pid
    code=$?
    stop $watch KILL
    sleep 0.2
    if kill -0 -- -$pid 2>/dev/null; then
      kill -TERM -- -$pid 2>/dev/null
      for turn in {1..20}; do
        kill -0 -- -$pid 2>/dev/null || break
        sleep 0.1
      done
      kill -KILL -- -$pid 2>/dev/null
      print -u2
      print -u2 -r -- "[Neron stopped the processes this command left in the background]"
    fi
    print -u2 -r -- "$3 $code"

    """

    private static let previous = "daebde27d5375293990fbe8fd82188b7375f56f492f44aca8704b7394c74fdf1"

    static var directory: URL? {
        try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    static var scriptURL: URL? {
        directory?.appendingPathComponent(fileName)
    }

    static func state() -> State {
        guard let url = scriptURL, let data = FileManager.default.contents(atPath: url.path) else { return .missing }
        if data == Data(script.utf8) {
            return .ready
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return digest == previous ? .older : .outdated
    }

    @MainActor
    static func install() throws -> Bool {
        guard let directory else { throw InstallError.unavailable }
        let panel = NSOpenPanel()
        panel.directoryURL = directory
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = false
        panel.prompt = String(localized: "Install")
        panel.message = String(localized: "Neron puts a small helper in this folder so Claude's commands run with your rights. Click Install to allow it.")
        guard panel.runModal() == .OK, let chosen = panel.url else { return false }
        let expected = directory.standardizedFileURL.resolvingSymlinksInPath().path
        guard chosen.standardizedFileURL.resolvingSymlinksInPath().path == expected else {
            throw InstallError.wrongFolder
        }
        let target = chosen.appendingPathComponent(fileName)
        try Data(script.utf8).write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        return state() == .ready
    }

    @MainActor
    static func reveal() {
        if let url = scriptURL, FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if let directory {
            NSWorkspace.shared.open(directory)
        }
    }
}
#endif
