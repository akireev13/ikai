import json
import os
import statistics
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "e2e"))
import scroll_frames
from sample import seconds

APP = "dev.kireyeu.ikai"
CHAT = "ses_scroll_d"
LISTS = {"new": (), "old": ("-AkaiNativeList", "NO")}


class Speed:
    def __init__(self, device, bundle, hub, out):
        self.device, self.bundle, self.hub, self.out = device, bundle, hub, out
        self.results = []

    def simctl(self, *words, timeout=60):
        return subprocess.run(["xcrun", "simctl", *words], capture_output=True, text=True, timeout=timeout).stdout.strip()

    def http(self, path, body):
        request = urllib.request.Request(self.hub + path, data=json.dumps(body).encode(), method="POST",
                                         headers={"Authorization": "Bearer perf", "Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.loads(response.read() or b"{}")

    def install(self):
        self.simctl("uninstall", self.device, APP)
        self.simctl("install", self.device, self.bundle, timeout=120)
        self.docs = os.path.join(self.simctl("get_app_container", self.device, APP, "data"), "Documents")

    def launch(self, name, logged):
        self.simctl("terminate", self.device, APP)
        self.log = os.path.join(self.docs, "probe-scroll.txt")
        if os.path.exists(self.log):
            os.remove(self.log)
        before = time.time()
        reply = self.simctl("launch", self.device, APP, "-AkaiHubURL", self.hub, "-AkaiHubKey", "perf", "-pushNotifications", "<false/>",
                            "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU", "-AkaiOpenChat", CHAT, "-AkaiScrollLog", "YES" if logged else "NO", *LISTS[name])
        self.pid = reply.split()[-1]
        return before

    def cpu(self):
        text = subprocess.run(["ps", "-o", "time=", "-p", self.pid], capture_output=True, text=True).stdout.strip()
        return seconds(text) if text else None

    def busy(self, length):
        first, started = self.cpu(), time.time()
        time.sleep(length)
        last = self.cpu()
        if first is None or last is None:
            return None
        return round(100 * (last - first) / (time.time() - started), 1)

    def read(self):
        try:
            with open(self.log) as handle:
                return handle.read()
        except OSError:
            return ""

    def shown(self, text):
        for frame in scroll_frames.parse(text):
            top, bottom = frame[1]["t"], frame[1]["b"]
            seen = [row for row in frame[2] if row[3] > top and row[2] < bottom]
            if len(seen) > 1 and scroll_frames.blank(frame) <= scroll_frames.BLANK:
                return frame[0]
        return None

    def opening(self, name, kind, index):
        before = self.launch(name, True)
        used = self.cpu()
        deadline, first = time.time() + 45, None
        while time.time() < deadline and first is None:
            time.sleep(0.5)
            first = self.shown(self.read())
        time.sleep(6)
        text = self.read()
        with open(os.path.join(self.out, f"{name}-{kind}-{index}.txt"), "w") as handle:
            handle.write(text)
        clock = next((float(line.split()[2]) - float(line.split()[0]) for line in text.splitlines() if line.split()[1:2] == ["clock"]), None)
        stalls = [int(line.split()[2]) for line in text.splitlines() if line.split()[1:2] == ["stall"]]
        frames, empty, moved, line = scroll_frames.report(text)
        done = self.cpu()
        result = {"list": name, "kind": kind, "index": index, "first": None if first is None or clock is None else round(clock + first - before, 2),
                  "stall": max(stalls, default=0), "stalled": sum(stalls), "spent": None if used is None or done is None else round(done - used, 1), "frames": line[:300]}
        if first is None:
            self.sample(f"{name}-{kind}-{index}")
        self.keep(result)

    def sample(self, name):
        subprocess.run(["sample", self.pid, "3", "-mayDie", "-file", os.path.join(self.out, f"{name}-sample.txt")], capture_output=True, timeout=90)

    def answering(self, name, index):
        self.launch(name, False)
        time.sleep(20)
        for kind in ("silent command", "silent command later"):
            cpu = self.busy(15)
            self.keep({"list": name, "kind": kind, "index": index, "cpu": cpu})
            if (cpu or 0) > 25:
                self.sample(f"{name}-silent-{index}")
        self.http("/fake/release", {"session_id": CHAT})
        time.sleep(5)
        self.http("/fake/send", {"session_id": CHAT, "text": "Расскажи подробно"})
        time.sleep(5)
        self.keep({"list": name, "kind": "text streaming", "index": index, "cpu": self.busy(20)})
        self.simctl("io", self.device, "screenshot", os.path.join(self.out, f"{name}-streaming-{index}.png"))
        self.simctl("terminate", self.device, APP)

    def keep(self, result):
        self.results.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
        with open(os.path.join(self.out, "speed.json"), "w") as handle:
            json.dump(self.results, handle, ensure_ascii=False, indent=1)
        self.write()

    def middle(self, name, kind, key):
        values = [row[key] for row in self.results if row["list"] == name and row["kind"] == kind and row.get(key) is not None]
        return f"{statistics.median(values)} ({min(values)}–{max(values)}, {len(values)})" if values else "—"

    def write(self):
        rows = [(f"{kind} start: {title}", kind, key) for kind in ("cold", "cached")
                for title, key in (("launch to first drawn message, s", "first"), ("longest main thread stall, ms", "stall"), ("all stalls over 100 ms, ms", "stalled"), ("CPU time spent, s", "spent"))]
        rows += [(f"{kind}: app CPU, %", kind, "cpu") for kind in ("silent command", "silent command later", "text streaming")]
        lines = ["## Chat list: new against old", "", "median (min–max, runs)", "", "| | New | Old |", "|---|---|---|"]
        lines += [f"| {title} | {self.middle('new', kind, key)} | {self.middle('old', kind, key)} |" for title, kind, key in rows]
        with open(os.path.join(self.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")

    def run(self, rounds, limit):
        end = time.time() + limit
        for index in range(1, rounds + 1):
            for name in (("new", "old") if index % 2 else ("old", "new")):
                if time.time() > end:
                    print("out of time", flush=True)
                    return
                self.http("/fake/reset", {"scenario": "live"})
                self.install()
                self.opening(name, "cold", index)
                self.opening(name, "cached", index)
                self.answering(name, index)


if __name__ == "__main__":
    Speed(*sys.argv[1:5]).run(int(os.environ.get("SPEED_ROUNDS") or 3), int(os.environ.get("SPEED_LIMIT") or 1000))
