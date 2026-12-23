import argparse
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
from mac_probe import Probe

CHAT = "ses_scroll_a"
PLACEHOLDERS = ("Ваш ответ", "Your answer")
TYPED = "Таблица и график"


class Question:
    def __init__(self, args):
        self.probe = Probe(args)
        self.results = []
        self.extra = ()

    def field(self, view):
        for element in view.snap.elements:
            if element.role in ("AXTextField", "AXTextArea") and element.w > 0 and element.placeholder in PLACEHOLDERS:
                return element
        return None

    def value(self, view):
        field = self.field(view)
        return field.value if field is not None and isinstance(field.value, str) else None

    def away(self):
        path = os.path.join(self.probe.docs, "probe-scroll.txt")
        path = path if os.path.exists(path) else os.path.expanduser("~/Documents/probe-scroll.txt")
        with open(path) as handle:
            frames = re.findall(r" frame o=(-?[\d.]+) c=(-?[\d.]+) t=\S+ b=(-?[\d.]+)", handle.read())
        return max((float(content) - float(offset) - float(bottom) for offset, content, bottom in frames), default=0)

    def round(self, name, leave):
        probe = self.probe
        typed = back = None
        away = 0
        try:
            probe.http("POST", "/fake/reset", {"scenario": "scroll"})
            probe.http("POST", "/fake/send", {"session_id": CHAT, "text": "Подготовь сводку, но сначала задай вопрос про формат"})
            probe.launch("Light", f"-{name}", extra=self.extra, chat=CHAT)
            view, _ = probe.wait_for(lambda item: self.field(item) is not None or CHAT in item.rows, 40)
            if self.field(view) is None and CHAT in view.rows:
                cg.click(*view.rows[CHAT].center())
            probe.wait_for(lambda item: self.field(item) is not None, 40)
            time.sleep(4)
            view = probe.view()
            if self.field(view) is not None:
                cg.click(*self.field(view).center())
                time.sleep(0.5)
                cg.type_text(TYPED)
                time.sleep(1)
                view = probe.require()
                typed = self.value(view)
                if leave:
                    cg.click(*probe.find_composer(view).center())
                    time.sleep(0.5)
                probe.shot(f"{name}-typed")
                for _ in range(8):
                    probe.phased(view, 0.9)
                    time.sleep(0.3)
                time.sleep(1.5)
                probe.shot(f"{name}-away")
                away = self.away()
                probe.to_bottom_fallback(view)
                time.sleep(2)
                view, _ = probe.wait_for(lambda item: self.field(item) is not None, 15)
                back = self.value(view)
                probe.shot(f"{name}-back")
        finally:
            probe.quit()
        ok = typed == TYPED and back == TYPED and away > 1500
        line = f"{name}: typed «{typed}», scrolled up to {away:.0f} pt from the end, after coming back «{back}»"
        print("PASS" if ok else "FAIL", line, flush=True)
        self.results.append((ok, line))

    def run(self):
        for name, leave in (("focus-kept", False), ("focus-moved", True)):
            self.round(name, leave)
        failed = [line for ok, line in self.results if not ok]
        with open(os.path.join(self.probe.out, "summary.md"), "w") as handle:
            handle.write(f"## Mac question card: {len(self.results) - len(failed)}/{len(self.results)} passed\n\n" + "".join(f"- {'✅' if ok else '❌'} {line}\n" for ok, line in self.results))
        return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    sys.exit(Question(parser.parse_args()).run())


if __name__ == "__main__":
    main()
