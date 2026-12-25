import argparse
import os
import sys
import time

import mac_probe_cg as cg
import mac_groups
from mac_groups import ESCAPE, Groups

SHOP = "prj_shop0000000000000000000"
mac_groups.BUILD = SHOP

DROP = "Не сохранять"
KEEP = "Продолжить"
MARK = "ПРОБА"


class Close(Groups):
    def button(self, title, timeout=6):
        deadline = time.monotonic() + timeout
        while True:
            snap = self.app.snapshot()
            found = [item for item in snap.elements if item.role == "AXButton" and title in (item.title, item.description) and item.w > 0]
            if found:
                return found[0]
            if time.monotonic() > deadline:
                return None
            time.sleep(0.4)

    def shown(self, identifier):
        return bool([item for item in self.app.snapshot().by_identifier(identifier) if item.w > 0])

    def gone(self, identifier, timeout=8):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if not self.shown(identifier):
                return True
            time.sleep(0.4)
        return False

    def tap(self, identifier, text=""):
        element, _ = self.find(identifier, text)
        if element is None:
            raise RuntimeError(f"no {identifier}")
        cg.click(*element.center())
        time.sleep(1.2)
        return element

    def value(self, identifier):
        items = [item for item in self.app.snapshot().by_identifier(identifier) if item.w > 0]
        return next((item.value for item in items if isinstance(item.value, str)), None)

    def project(self):
        return next(item for item in self.http("GET", "/fake/projects")["projects"] if item["id"] == SHOP)

    def cycle(self, label, open_sheet, field):
        open_sheet()
        element, _ = self.find(field, "")
        if not self.record(element is not None, f"{label}: окно открылось"):
            return
        before = self.value(field)
        cg.key(ESCAPE)
        self.record(self.gone(field), f"{label}: без правок закрывается сразу", f"вопрос {self.button(DROP, 0) is not None}")
        open_sheet()
        self.tap(field)
        cg.type_text(MARK)
        time.sleep(1)
        typed = self.value(field)
        self.record(typed != before and MARK in (typed or ""), f"{label}: текст набран", repr((typed or "")[-60:]))
        cg.key(ESCAPE)
        asked = self.button(DROP)
        self.shot(f"{label}-question")
        self.record(asked is not None and self.button(KEEP, 0) is not None, f"{label}: Esc спрашивает, обе кнопки видны")
        if asked is None:
            return
        cg.click(*self.button(KEEP).center())
        time.sleep(1.2)
        self.record(self.value(field) == typed and self.button(DROP, 0) is None, f"{label}: «Продолжить» возвращает к тексту")
        cg.click(*self.button("Отменить").center())
        self.record(self.button(DROP) is not None, f"{label}: кнопка «Отмена» тоже спрашивает")
        cg.key(ESCAPE)
        time.sleep(1.2)
        self.record(self.value(field) == typed and self.button(DROP, 0) is None, f"{label}: Esc в вопросе возвращает к тексту")
        cg.key(ESCAPE)
        drop = self.button(DROP)
        if drop:
            cg.click(*drop.center())
        self.record(self.gone(field), f"{label}: «Не сохранять» закрывает окно")
        self.shot(f"{label}-closed")

    def start(self):
        for _ in range(3):
            self.launch()
            screen, _ = self.find("project.screen", "", timeout=12)
            if screen is not None:
                return
        raise RuntimeError("the project did not open")

    def widen(self):
        if self.shown("sidebar.projects.new"):
            cg.click(116, 57)
            time.sleep(1.5)
        self.shot("wide")

    def run(self):
        self.http("POST", "/fake/reset", {"scenario": "projects-shots"})
        self.start()
        first = self.project()
        steps = [lambda: self.cycle("new-project", lambda: self.tap("sidebar.projects.new"), "project.create.name"),
                 self.widen,
                 lambda: self.cycle("instructions", lambda: self.tap("project.instructions"), "project.instructions.editor"),
                 lambda: self.cycle("skill", lambda: self.tap("project.skill"), "skill.body"),
                 lambda: self.cycle("new-skill", lambda: self.tap("project.skills.add"), "skill.description")]
        for step in steps:
            try:
                step()
            except Exception as error:
                self.record(False, "step crashed", repr(error))
                self.shot("crash")
                self.app.snapshot().dump(os.path.join(self.out, f"tree-crash-{self.shots}.txt"))
                self.start()
                self.widen()
        now = self.project()
        self.record(now["instructions"] == first["instructions"] and now["skills"] == first["skills"], "на сервер ничего лишнего не ушло")
        try:
            self.tap("project.instructions")
            self.tap("project.instructions.editor")
            cg.type_text(MARK)
            time.sleep(0.8)
            save, _ = self.find("project.instructions.save", "")
            cg.click(*save.center())
            closed = self.gone("project.instructions.editor")
            self.record(closed and MARK in self.project()["instructions"] and self.button(DROP, 0) is None, "«Сохранить» сохраняет без вопроса")
        except Exception as error:
            self.record(False, "save crashed", repr(error))
        self.quit()
        lines = ["## Close", "", "| Result | Check | Detail |", "|---|---|---|"]
        lines += [f"| {'PASS' if item['ok'] else 'FAIL'} | {item['title']} | {item['detail'].replace('|', '/')} |" for item in self.results]
        with open(os.path.join(self.out, "summary.md"), "w") as handle:
            handle.write("\n".join(lines) + "\n")
        return 0 if all(item["ok"] for item in self.results) else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    sys.exit(Close(parser.parse_args()).run())
