import argparse
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
from ctypes import c_void_p
from mac_probe import COMMAND, Probe, press
from mac_probe_ax import AX, TRUE, Handle, cfstr, copy

CHAT = "ses_scroll_a"
KEY_N, KEY_W = 45, 13
NEW = ("Новый чат", "New Chat")


class Window:
    def __init__(self, args):
        self.args = args
        self.probe = Probe(args)
        self.results = []

    def record(self, ok, title, detail=""):
        self.results.append((bool(ok), title, detail))
        print("PASS" if ok else "FAIL", title, "—", detail, flush=True)
        return ok

    def wait(self, condition, timeout=10):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if condition():
                return True
            time.sleep(0.3)
        return bool(condition())

    def children(self, handle):
        value, _ = copy(handle.ref, "AXChildren")
        return [item for item in (value or []) if isinstance(item, Handle)]

    def title(self, handle):
        value, _ = copy(handle.ref, "AXTitle")
        return value if isinstance(value, str) else ""

    def file_menu(self):
        bar, _ = copy(self.probe.ax.ref, "AXMenuBar")
        for item in self.children(bar):
            if self.title(item) in ("Файл", "File"):
                return [entry for menu in self.children(item) for entry in self.children(menu)]
        return []

    def windows(self):
        return self.probe.ax.windows()

    def minimized(self, window):
        value, _ = copy(window.ref, "AXMinimized")
        return bool(value)

    def choose(self):
        items = self.file_menu()
        for entry in items:
            if self.title(entry) in NEW or "овое окно" in self.title(entry) or "New" in self.title(entry):
                AX.AXUIElementPerformAction(entry.ref, cfstr("AXPress"))
                time.sleep(2)
                return self.title(entry)
        return None

    def in_chat(self):
        return bool(self.probe.view().keys("А"))

    def back(self):
        view = self.probe.view()
        self.probe.open_chat(view, CHAT, "А")
        time.sleep(1)

    def run(self):
        probe = self.probe
        probe.http("POST", "/fake/reset", {"scenario": "scroll"})
        try:
            probe.launch("Light", "-window", chat=CHAT)
            probe.composer_field(45)
            probe.settle(6)
            for part in (self.menu, self.key, self.link, self.small, self.closed):
                try:
                    part()
                except Exception as error:
                    self.record(False, f"{part.__name__} сорвалась", f"{type(error).__name__}: {error}")
                    probe.shot(f"{part.__name__}-crash")
        finally:
            probe.quit()
        failed = [item for item in self.results if not item[0]]
        with open(os.path.join(probe.out, "summary.md"), "w") as handle:
            handle.write(f"## Окна на Маке: {len(self.results) - len(failed)}/{len(self.results)}\n\n"
                         + "".join(f"- {'✅' if ok else '❌'} {title} — {detail}\n" for ok, title, detail in self.results))
        return 1 if failed else 0

    def menu(self):
        titles = [self.title(entry) for entry in self.file_menu()]
        self.record(any(title in NEW for title in titles) and not any("овое окно" in title for title in titles), "В меню «Файл» — «Новый чат», «Нового окна» нет", str(titles))
        if not self.wait(self.in_chat, 6):
            self.back()
        self.record(self.wait(self.in_chat, 6) and len(self.windows()) == 1, "До проверки открыт чат, окно одно", str(len(self.windows())))
        chosen = self.choose()
        self.probe.shot("menu")
        self.record(len(self.windows()) == 1, "После пункта меню окно одно", f"{chosen!r}, окон {len(self.windows())}")
        self.record(not self.in_chat(), "Пункт меню открывает новый чат", f"{chosen!r}")
        while len(self.windows()) > 1:
            self.probe.activate()
            press(KEY_W, COMMAND)
            time.sleep(1)

    def key(self):
        self.probe.activate()
        press(KEY_N, COMMAND)
        time.sleep(1.5)
        self.record(len(self.windows()) == 1, "⌘N: окно одно", str(len(self.windows())))
        self.back()
        opened = self.in_chat()
        self.probe.activate()
        press(KEY_N, COMMAND)
        time.sleep(1.5)
        self.record(opened and not self.in_chat() and len(self.windows()) == 1, "⌘N открывает новый чат в том же окне", f"до этого чат открыт: {opened}")

    def link(self):
        subprocess.run(["open", "-a", self.args.app, "ikai://chat?id=ses_scroll_b"], capture_output=True, timeout=30)
        time.sleep(4)
        self.probe.shot("link")
        self.record(len(self.windows()) == 1, "Ссылка ikai:// не плодит окон", str(len(self.windows())))
        while len(self.windows()) > 1:
            self.probe.activate()
            press(KEY_W, COMMAND)
            time.sleep(1)

    def small(self):
        window = self.windows()[0]
        AX.AXUIElementSetAttributeValue(window.ref, cfstr("AXMinimized"), c_void_p(TRUE))
        self.record(self.wait(lambda: self.minimized(self.windows()[0])), "Окно свёрнуто в Док")
        chosen = self.choose()
        time.sleep(1.5)
        states = [self.minimized(item) for item in self.windows()]
        self.probe.shot("small")
        self.record(states == [False], "Свёрнутое окно разворачивается, второе не появляется", f"{chosen!r}, свёрнуто {states}")
        while len(self.windows()) > 1:
            self.probe.activate()
            press(KEY_W, COMMAND)
            time.sleep(1)

    def closed(self):
        self.probe.activate()
        press(KEY_W, COMMAND)
        self.record(self.wait(lambda: not self.windows()), "Окно закрыто по ⌘W", str(len(self.windows())))
        self.record(self.probe.process.poll() is None, "Нерон продолжает работать без окна")
        chosen = self.choose()
        self.record(self.wait(lambda: len(self.windows()) == 1), "Из меню окно открывается снова", f"{chosen!r}, окон {len(self.windows())}")
        time.sleep(2)
        self.record(self.probe.composer_field(20)[1] is not None, "В новом окне есть поле ввода")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    sys.exit(Window(parser.parse_args()).run())


if __name__ == "__main__":
    main()
