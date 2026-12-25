import argparse
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
from mac_probe import COMMAND, SHIFT, Probe, press, typing

LEFT = 123
RIGHT = 124
KEYPAD_ENTER = 76
KEY_Z = 6
ARROW = 0xA00000
OPTION = 0x80000
CHAT = "ses_scroll_b"


class Newline:
    def __init__(self, args):
        self.args = args
        self.probe = Probe(args)
        self.out = self.probe.out
        self.results = []

    def record(self, ok, title, detail="", counted=True):
        self.results.append({"ok": bool(ok), "title": title, "detail": detail, "counted": counted})
        print((("PASS" if ok else "FAIL") if counted else "INFO") + f" {title} — {detail}", flush=True)

    def value(self):
        time.sleep(0.9)
        return self.probe.field_value()[1]

    def fresh(self, text, back=0):
        self.probe.clear_field()
        time.sleep(0.3)
        typing(text, 0.02)
        time.sleep(0.3)
        for _ in range(back):
            press(LEFT, ARROW)
            time.sleep(0.03)
        time.sleep(0.3)

    def expect(self, title, want, counted=True, shot=None):
        got = self.value()
        if shot:
            self.probe.shot(shot)
        self.record(got == want, title, f"{got!r}, wanted {want!r}", counted)

    def asked(self):
        state = self.probe.http("GET", "/fake/state")
        return len(state.get("runs", []))

    def dock(self, name):
        time.sleep(3)
        script = 'tell application "System Events" to tell process "Dock" to get {name, position, size} of every UI element of list 1'
        said = subprocess.run(["osascript", "-ss", "-e", script], capture_output=True, text=True, timeout=40)
        full = os.path.join(self.out, f"screen-{name}.png")
        subprocess.run(["screencapture", "-x", full], timeout=30)
        try:
            from PIL import Image
            import re
            rows = re.findall(r"\{([^{}]*)\}", said.stdout)
            names = [item.strip().strip('"') for item in rows[0].split(",")]
            places = [tuple(float(x) for x in item.split(",")) for item in rows[1:]]
            half = len(names)
            index = next(i for i, item in enumerate(names) if item in ("Neron", "Нерон"))
            x, y = places[index]
            w, h = places[half + index]
            image = Image.open(full).convert("RGB")
            scale = image.width / cg.display()["points"][0]
            crop = image.crop((int(x * scale), int(y * scale), int((x + w) * scale), int((y + h) * scale)))
            crop.save(os.path.join(self.out, f"dock-{name}.png"))
            gold = sum(1 for r, g, b in crop.getdata() if r > 190 and 140 < g < 215 and b < 140 and r - b > 80)
            return gold
        except Exception as error:
            print("dock crop failed", type(error).__name__, error, said.stdout[:600], said.stderr[:300], flush=True)
            return None

    def keys(self):
        probe = self.probe
        view, field = probe.composer_field(45)
        if not field:
            return self.record(False, "The composer is in the accessibility tree")
        probe.settle(6)
        cg.click(field.x + field.w - 12, field.y + field.h - 6)
        time.sleep(0.6)
        start = self.asked()

        self.fresh("Первая вторая", 6)
        press(cg.KEY_RETURN, SHIFT)
        self.expect("Shift-Return in the middle breaks the line at the caret", "Первая \nвторая", shot="middle")
        typing("новая ", 0.02)
        self.expect("The caret stays right after the new line", "Первая \nновая вторая")

        self.fresh("Абзац один.Абзац два.", 10)
        press(cg.KEY_RETURN, SHIFT)
        press(cg.KEY_RETURN, SHIFT)
        self.expect("Shift-Return twice leaves an empty line between paragraphs", "Абзац один.\n\nАбзац два.", shot="paragraphs")

        self.fresh("Начало", 6)
        press(cg.KEY_RETURN, SHIFT)
        self.expect("Shift-Return at the very start", "\nНачало")

        self.fresh("Конец")
        press(cg.KEY_RETURN, SHIFT)
        typing("дальше", 0.02)
        self.expect("Shift-Return at the end", "Конец\nдальше")

        self.fresh("Убрать это слово", 0)
        for _ in range(5):
            press(LEFT, ARROW | SHIFT)
            time.sleep(0.03)
        press(cg.KEY_RETURN, SHIFT)
        self.expect("Shift-Return replaces the selected text", "Убрать это \n")

        self.fresh("Первая вторая", 6)
        press(KEYPAD_ENTER, SHIFT)
        self.expect("Shift-Enter on the number pad", "Первая \nвторая")

        self.fresh("Первая вторая", 6)
        press(cg.KEY_RETURN, SHIFT)
        time.sleep(0.4)
        press(KEY_Z, COMMAND)
        self.expect("Command-Z after Shift-Return", "Первая вторая", counted=False)

        self.fresh("Первая вторая", 6)
        press(cg.KEY_RETURN, OPTION)
        self.expect("Option-Return in the middle", "Первая \nвторая", counted=False)

        long = "\n".join(f"Строка {index}" for index in range(1, 17))
        subprocess.run(["pbcopy"], input=long.encode(), timeout=10, env={**os.environ, "LANG": "en_US.UTF-8"})
        self.probe.clear_field()
        press(9, COMMAND)
        time.sleep(0.8)
        for _ in range(9 * 3):
            press(LEFT, ARROW)
            time.sleep(0.03)
        before = self.value()
        press(cg.KEY_RETURN, SHIFT)
        got = self.value()
        at = len(long) - 27
        self.record(got == long[:at] + "\n" + long[at:], "Shift-Return inside a long scrolled text", f"{before == long}, {got[-60:]!r}")
        probe.shot("long")

        self.record(self.asked() == start, "Nothing was sent while breaking lines", f"{start} → {self.asked()}")

        self.fresh("Первая вторая", 6)
        press(cg.KEY_RETURN, SHIFT)
        time.sleep(0.4)
        press(cg.KEY_RETURN)
        got = self.value()
        time.sleep(1)
        self.record(self.asked() == start + 1 and got == "", "Return alone still sends the message", f"runs {start} → {self.asked()}, field {got!r}")
        probe.shot("sent")

    def docks(self):
        probe = self.probe
        for _ in range(40):
            if not any(run.get("status") in ("queued", "running", "waiting_for_approval") for run in probe.http("GET", "/fake/state").get("runs", [])):
                break
            time.sleep(2)
        time.sleep(4)
        calm = self.dock("before")
        probe.http("POST", "/fake/background", {"session_id": CHAT, "description": "Долгая сборка"})
        working = self.dock("background")
        probe.http("POST", f"/api/sessions/{CHAT}/background/stop", {})
        after = self.dock("after")
        detail = f"gold pixels {calm} → {working} → {after}"
        known = None not in (calm, working, after)
        self.record(known and working > calm + 40, "The Dock icon gets the frame when background work starts", detail)
        self.record(known and after < working - 40, "The frame goes away when background work stops", detail)

    def demo(self):
        binary = os.path.join(self.args.app, "Contents", "MacOS", "Neron")
        for style in ("Light", "Dark"):
            process = subprocess.Popen([binary, "-AkaiDemo", "dock", "-AkaiSnapshot", "dockdemo", "-AkaiWindow", "fit", "-AppleInterfaceStyle", style, "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"])
            time.sleep(9)
            subprocess.run(["screencapture", "-x", os.path.join(self.out, f"demo-{style.lower()}.png")], timeout=30)
            process.terminate()
            time.sleep(2)

    def finish(self):
        counted = [result for result in self.results if result["counted"]]
        failed = [result for result in counted if not result["ok"]]
        lines = [f"## Mac new line probe: {len(counted) - len(failed)}/{len(counted)} passed", ""]
        for result in self.results:
            mark = "✅" if result["ok"] else "❌"
            lines.append(f"- {mark}{'' if result['counted'] else ' (info)'} {result['title']} — {result['detail']}")
        with open(os.path.join(self.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")
        with open(os.path.join(self.out, "results.json"), "w") as handle:
            json.dump(self.results, handle, ensure_ascii=False, indent=1)
        return 1 if failed or not counted else 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    check = Newline(parser.parse_args())
    try:
        check.probe.launch("Light", "-newline")
        for part in (check.keys, check.docks):
            try:
                part()
            except Exception as error:
                check.record(False, f"{part.__name__} crashed", f"{type(error).__name__}: {error}")
    finally:
        check.probe.quit()
    try:
        check.demo()
    except Exception as error:
        print("demo failed", error, flush=True)
    sys.exit(check.finish())


if __name__ == "__main__":
    main()
