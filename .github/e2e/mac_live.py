import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
import scroll_frames
from mac_probe import Probe

CHAT = "ses_scroll_d"


class Live:
    def __init__(self, args):
        self.probe = Probe(args)
        self.results = []
        self.seen = 0

    def log_text(self):
        for folder in (self.probe.docs, os.path.expanduser("~/Documents")):
            path = os.path.join(folder, "probe-scroll.txt")
            if os.path.exists(path):
                with open(path) as handle:
                    return handle.read()
        return ""

    def check(self, name, text):
        frames, empty, moved, line = scroll_frames.report(text, overscroll=600 if name.endswith("return") else 200)
        with open(os.path.join(self.probe.out, f"{name.replace(' ', '-')}.txt"), "w") as handle:
            handle.write(text)
        ok = bool(frames) and not empty and not moved
        self.results.append((ok, name, line))
        print(("PASS" if ok else "FAIL"), name, line, flush=True)

    def watch(self, name):
        probe = self.probe
        view, _ = probe.wait_for(lambda item: item.area is not None and len(item.snap) > 20, 40)
        time.sleep(4)
        probe.shot(f"{name}-rest")
        opened = self.log_text()
        self.check(f"{name} open", opened[self.seen:])
        view = probe.require()
        for index in range(4):
            probe.phased(view, 0.8)
            time.sleep(0.3)
            if index < 2:
                probe.shot(f"{name}-pull-{index + 1}")
        x, y = probe.scroll_point(view)
        for _ in range(12):
            probe.wheel(x, y, probe.up * 5)
        time.sleep(1.5)
        probe.shot(f"{name}-scrolled")
        scrolled = self.log_text()
        self.check(f"{name} scroll", scrolled[len(opened):])
        for _ in range(24):
            probe.wheel(x, y, -probe.up * 5)
        for _ in range(4):
            probe.phased(view, -0.8)
            time.sleep(0.3)
        time.sleep(1.5)
        probe.shot(f"{name}-returned")
        probe.phased(view, 0.5)
        time.sleep(1)
        probe.shot(f"{name}-again")
        probe.to_bottom_fallback(view)
        returned = self.log_text()
        self.check(f"{name} return", returned[len(scrolled):])
        self.seen = len(returned)

    def send(self, text):
        probe = self.probe
        probe.http("POST", "/fake/release", {"session_id": CHAT})
        time.sleep(4)
        view = probe.require()
        if view.field:
            cg.click(*view.field.center())
            time.sleep(0.4)
            cg.type_text(text)
            time.sleep(0.6)
            cg.key(cg.KEY_RETURN)
        else:
            probe.http("POST", "/fake/send", {"text": text, "session_id": CHAT})
        time.sleep(14)

    def aloud(self, native):
        probe = self.probe
        chat = "ses_scroll_a"
        probe.http("POST", "/fake/reset", {"scenario": "scroll"})
        probe.launch("Light", "-aloud-first", extra=native, chat=chat)
        view, found = probe.wait_for(lambda item: chat in item.rows, 30)
        if found and not view.paragraphs:
            cg.click(*view.rows[chat].center())
        view, warm = probe.wait_for(lambda item: len(item.paragraphs) > 0, 30)
        time.sleep(3)
        probe.quit()
        activate, probe.activate = probe.activate, lambda: None
        try:
            probe.launch("Light", "-aloud", extra=native, chat=chat)
        finally:
            probe.activate = activate
        time.sleep(12)
        shown = "native position" in self.log_text() and " frame " in self.log_text()
        view, found = probe.wait_for(lambda item: len(item.paragraphs) > 0, 20)
        probe.shot("aloud")
        line = f"{len(view.paragraphs)} paragraphs in the accessibility tree of a chat that was open before anything asked for it; the chat was drawn: {shown}, readable in the first launch: {warm}"
        self.results.append((found and shown, "read aloud", line))
        print("PASS" if found and shown else "FAIL", "read aloud", line, flush=True)
        probe.quit()

    def run(self):
        probe = self.probe
        native = () if "-lazy" not in os.environ.get("GITHUB_REF_NAME", "") else ("-AkaiNativeList", "NO")
        try:
            self.aloud(native)
            probe.http("POST", "/fake/reset", {"scenario": "live"})
            for name in ("cold", "cached"):
                probe.launch("Dark", f"-{name}", extra=native, chat=CHAT)
                self.seen = 0
                time.sleep(3)
                if not self.log_text():
                    view, found = probe.wait_for(lambda item: CHAT in item.rows, 30)
                    if found:
                        cg.click(*view.rows[CHAT].center())
                self.watch(name)
                if name == "cached":
                    for row in ("ses_one", CHAT):
                        view, found = probe.wait_for(lambda item: row in item.rows, 15)
                        if found:
                            cg.click(*view.rows[row].center())
                            time.sleep(1.5)
                    self.watch("sidebar")
                    self.send("silent")
                    self.watch("sent")
                probe.quit()
        finally:
            probe.quit()
        failed = [result for result in self.results if not result[0]]
        lines = [f"## Mac live chat probe: {len(self.results) - len(failed)}/{len(self.results)} passed", ""]
        lines += [f"- {'✅' if ok else '❌'} {name} — {line}" for ok, name, line in self.results]
        with open(os.path.join(probe.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")
        return 1 if failed or not self.results else 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    sys.exit(Live(parser.parse_args()).run())


if __name__ == "__main__":
    main()
