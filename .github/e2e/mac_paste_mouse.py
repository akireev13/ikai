import argparse
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
from mac_paste import Paste
from mac_probe import COMMAND, KEY_V, press, typing

KEY_ESCAPE = 53


class Mouse(Paste):
    def copy(self, *paths):
        subprocess.run(["pbcopy"], input=b"sentinel", timeout=10)
        listed = ", ".join(f'(POSIX file "{path}" as alias)' for path in paths)
        self.script(f'tell application "Finder"\nactivate\nreveal {{{listed}}}\nselect {{{listed}}}\nend tell\ndelay 1.5\ntell application "System Events" to keystroke "c" using command down\ndelay 0.8')
        info = self.info()
        subprocess.run(["osascript", "-e", 'tell application "Finder" to close every window'], capture_output=True, timeout=20)
        self.probe.activate()
        time.sleep(0.6)
        return "furl" in info

    def text(self, value):
        subprocess.run(["pbcopy"], input=value.encode(), timeout=10, env={**os.environ, "LANG": "en_US.UTF-8"})

    def edit_menu(self, what="click"):
        item = 'menu item "Вставить" of menu 1 of (first menu bar item of menu bar 1 whose name is "Правка")'
        order = f"click {item}" if what == "click" else f"get enabled of {item}"
        return self.script(f'tell application "System Events" to tell (first process whose unix id is {self.probe.process.pid}) to {order}')[-160:]

    def right_menu(self, tag, x=None, y=None):
        if x is None:
            view, field = self.probe.composer_field(10)
            x, y = field.x + 30, field.y + field.h / 2
        point = cg.CGPoint(x, y)
        for kind in (3, 4):
            event = cg.CG.CGEventCreateMouseEvent(None, kind, point, 1)
            cg.CG.CGEventPost(cg.HID, event)
            cg.CF.CFRelease(event)
            time.sleep(0.08)
        time.sleep(1.2)
        typing("Вставить", 0.02)
        time.sleep(0.5)
        subprocess.run(["screencapture", "-x", os.path.join(self.out, f"menu-{tag}.png")], timeout=20)
        press(cg.KEY_RETURN)
        time.sleep(0.6)

    def expect(self, title, act, added, text=None, counted=True):
        before, had = self.state()
        said = act()
        value, count = self.state()
        same = value == before if text is None else (text in value and value != before)
        self.record(same and count - had == added, title, f"{before[-40:]!r} → {value[-60:]!r}, attached {count - had} of {added}; {said or ''}", counted=counted)
        if value != before:
            self.focus()
            self.probe.clear_field()
            typing("Смотри: ", 0.02)

    def run(self):
        folder = os.path.expanduser("~/PasteProbe")
        os.makedirs(folder, exist_ok=True)
        one = os.path.join(folder, "Смета на проверку от 15.12.26.pdf")
        note = os.path.join(folder, "Список покупок.txt")
        picture = os.path.join(folder, "Картинка.png")
        with open(one, "wb") as handle:
            handle.write(b"%PDF-1.4\n%%EOF\n")
        with open(note, "w") as handle:
            handle.write("хлеб\n")
        from PIL import Image
        Image.new("RGB", (240, 160), (90, 140, 200)).save(picture)

        probe = self.probe
        probe.launch("Light", "-mouse")
        view, field = probe.composer_field(45)
        if not field:
            return self.record(False, "The composer is in the accessibility tree")
        probe.settle(6)
        self.focus()
        typing("Смотри: ", 0.02)

        real = self.copy(one)
        self.record(real, "Finder copied the file itself", self.info()[:120], counted=False)
        self.expect("Edit menu: one file", self.edit_menu, 1)
        self.expect("Edit menu: the same file again", self.edit_menu, 1)
        self.expect("Right click: one file", lambda: self.right_menu("one"), 1)
        probe.shot("one")
        typing("+", 0.02)
        value, _ = self.state()
        self.record(value == "Смотри+: ", "Typing after a right click paste keeps the word under the pointer", repr(value))
        self.expect("Command-V: one file attaches once", lambda: press(KEY_V, COMMAND), 1)
        self.copy(one, note, picture)
        self.expect("Edit menu: three files", self.edit_menu, 3)
        self.expect("Right click: three files", lambda: self.right_menu("three"), 3)

        self.text("обычный текст")
        self.expect("Edit menu: plain text", self.edit_menu, 0, "обычный текст")
        self.expect("Right click: plain text", lambda: self.right_menu("text"), 0, "обычный текст")
        self.expect("Command-V: plain text", lambda: press(KEY_V, COMMAND), 0, "обычный текст")
        self.board("cells", picture)
        self.expect("Edit menu: table cells", self.edit_menu, 0, "Итого 128")
        self.board("image", picture)
        self.record(True, "Edit menu Paste with a picture only: enabled", self.edit_menu("enabled"), counted=False)

        self.copy(one)
        view = probe.view()
        search = [element for element in view.snap.elements if element.role == "AXButton" and element.w > 0 and any(isinstance(text, str) and text in ("Поиск", "Search") for text in (element.description, element.title, element.help))]
        if not search:
            return self.record(False, "The sidebar search button is in the accessibility tree", counted=False)
        cg.click(*search[0].center())
        time.sleep(1.2)
        before, had = self.state()
        said = self.edit_menu()
        value, count = self.state()
        narrow = [element.value for element in probe.view().snap.elements if element.role in ("AXTextField", "AXTextArea") and 0 < element.w <= 400]
        probe.shot("search")
        self.record(value == before and count == had and any(isinstance(text, str) and "Смета" in text for text in narrow), "Edit menu in the sidebar search stays an ordinary paste", f"search {narrow}, attached {count - had}; {said}")
        self.expect("Right click in the composer while the search has focus", lambda: self.right_menu("unfocused"), 1)
        probe.shot("end")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    paste = Mouse(parser.parse_args())
    try:
        paste.run()
    except Exception as error:
        paste.record(False, "Paste checks crashed", f"{type(error).__name__}: {error}")
    finally:
        paste.probe.quit()
    sys.exit(paste.finish())


if __name__ == "__main__":
    main()
