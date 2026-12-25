import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
from mac_probe import SHIFT, Probe, press, typing

CHAT = "ses_scroll_a"
LEFT = 123
ARROW = 0xA00000
KEYPAD_ENTER = 76
HOLDER = ("Ваш ответ", "Your answer")
LONG = "Починить потом, отдельной мелочью"


class Card:
    def __init__(self, args):
        self.probe = Probe(args)
        self.results = []

    def record(self, ok, title, detail=""):
        self.results.append((bool(ok), title, detail))
        print("PASS" if ok else "FAIL", title, "—", detail, flush=True)
        return ok

    def state(self):
        return self.probe.http("GET", "/fake/state")

    def answers(self):
        return self.state().get("answers", [])

    def runs(self):
        return [run for run in self.state().get("runs", []) if run["session_id"] == CHAT]

    def wait(self, condition, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if condition():
                return True
            time.sleep(0.4)
        return bool(condition())

    def idle(self, timeout=40):
        return self.wait(lambda: self.runs() and all(run["status"] == "completed" for run in self.runs()), timeout)

    def find(self, title, timeout=0, last=False):
        deadline = time.monotonic() + timeout
        while True:
            snap = self.probe.view().snap
            found = [item for item in snap.elements if item.role in ("AXButton", "AXCheckBox") and item.w > 0
                     and any(isinstance(text, str) and text.startswith(title) for text in (item.title, item.description))]
            if found:
                return (max if last else min)(found, key=lambda item: item.y)
            if time.monotonic() > deadline:
                return None
            time.sleep(0.4)

    def field(self):
        for item in self.probe.view().snap.elements:
            if item.role in ("AXTextField", "AXTextArea") and item.w > 0 and item.placeholder in HOLDER:
                return item
        return None

    def typed(self):
        time.sleep(0.8)
        field = self.field()
        return field.value if field is not None and isinstance(field.value, str) else None

    def ask(self, text):
        self.before = len(self.answers())
        _, composer = self.probe.composer_field(30)
        cg.click(composer.x + composer.w - 12, composer.y + composer.h - 6)
        time.sleep(0.5)
        typing(text, 0.02)
        time.sleep(0.4)
        press(cg.KEY_RETURN)
        ok = self.wait(lambda: self.field() is not None, 25)
        time.sleep(1.2)
        return self.record(ok, f"«{text}»: карточка появилась сама")

    def got(self, title, want):
        self.wait(lambda: len(self.answers()) > self.before, 12)
        got = self.answers()[self.before:]
        self.record(got == [want] if not callable(want) else len(got) == 1 and want(got[0]), title, f"сервер получил {got!r}")
        self.record(self.idle(), f"{title}: ответ дописан дальше", str([run["status"] for run in self.runs()][-2:]))
        self.record(self.field() is None, f"{title}: карточка свернулась")

    def click(self, title, last=False):
        button = self.find(title, 6, last)
        if button is None:
            self.record(False, f"Кнопка «{title}» найдена")
            return False
        cg.click(*button.center())
        time.sleep(0.6)
        return True

    def choice(self):
        self.ask("Задай вопрос про формат")
        self.probe.shot("choice")
        self.click("Короткий текст")
        self.got("Нажатие мышкой на вариант", "Короткий текст")
        self.probe.shot("choice-after")

    def edge(self):
        self.ask("Задай вопрос, дай варианты")
        self.probe.shot("long")
        button = self.find(LONG, 6)
        if self.record(button is not None, "Длинный вариант виден"):
            cg.click(button.x + 8, button.y + button.h / 2)
            self.got("Нажатие у самого края длинной кнопки", lambda text: text.startswith(LONG))

    def ticks(self):
        self.ask("Задай вопрос с галочками")
        self.click("Письмо")
        self.click("Таблица")
        self.probe.shot("ticks")
        self.click("Отправить")
        self.got("Две галочки и «Отправить»", lambda text: json.loads(text) == ["Письмо", "Таблица"])

    def skip(self):
        self.ask("Задай вопрос про формат")
        self.click("Пропустить")
        self.got("«Пропустить»", "")

    def lines(self):
        self.ask("Задай вопрос про формат")
        field = self.field()
        if field is None:
            return
        cg.click(*field.center())
        time.sleep(0.6)
        typing("Первая вторая", 0.02)
        for _ in range(6):
            press(LEFT, ARROW)
            time.sleep(0.03)
        press(cg.KEY_RETURN, SHIFT)
        value = self.typed()
        self.probe.shot("lines")
        sent = self.answers()[self.before:]
        self.record(value == "Первая \nвторая" and not sent, "Shift+Enter ставит новую строку у курсора", f"{value!r}, отправлено {sent!r}")
        if sent:
            self.idle()
            return
        press(KEYPAD_ENTER, SHIFT)
        value = self.typed()
        self.record(value == "Первая \n\nвторая" and not self.answers()[self.before:], "Shift+Enter на цифровой клавиатуре", repr(value))
        press(cg.KEY_RETURN)
        self.got("Обычный Enter отправляет ответ", "Первая \n\nвторая")

    def composer(self):
        self.ask("Задай вопрос про формат")
        _, composer = self.probe.composer_field(10)
        cg.click(composer.x + composer.w - 12, composer.y + composer.h - 6)
        time.sleep(0.5)
        typing("Давай таблицу", 0.02)
        press(cg.KEY_RETURN)
        self.record(self.wait(lambda: self.field() is None, 20), "Ответ в обычной строке: карточка не держит чат")
        self.record(self.idle(), "Ответ в обычной строке: Claude прочитал и продолжил", str(self.answers()[self.before:]))
        time.sleep(1)
        self.probe.shot("composer")

    def run(self):
        probe = self.probe
        probe.http("POST", "/fake/reset", {"scenario": "scroll", "join": True})
        try:
            probe.launch("Light", "-card", chat=CHAT)
            probe.composer_field(45)
            probe.settle(6)
            for part in (self.choice, self.edge, self.ticks, self.skip, self.lines, self.composer):
                try:
                    part()
                except Exception as error:
                    self.record(False, f"{part.__name__} сорвалась", f"{type(error).__name__}: {error}")
                    probe.shot(f"{part.__name__}-crash")
        finally:
            probe.quit()
        failed = [item for item in self.results if not item[0]]
        with open(os.path.join(probe.out, "summary.md"), "w") as handle:
            handle.write(f"## Карточка с вопросом на Маке: {len(self.results) - len(failed)}/{len(self.results)}\n\n"
                         + "".join(f"- {'✅' if ok else '❌'} {title} — {detail}\n" for ok, title, detail in self.results))
        return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    sys.exit(Card(parser.parse_args()).run())


if __name__ == "__main__":
    main()
