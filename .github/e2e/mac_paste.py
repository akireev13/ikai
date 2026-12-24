import argparse
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac_probe_cg as cg
from mac_probe import COMMAND, KEY_V, Probe, press, typing

BOARD = """
ObjC.import('AppKit');
function run(argv) {
  const board = $.NSPasteboard.generalPasteboard;
  board.clearContents;
  const mode = argv[0];
  const items = [];
  for (const path of argv.slice(1)) {
    const item = $.NSPasteboardItem.alloc.init;
    if (mode === 'files') {
      const url = $.NSURL.fileURLWithPath(path);
      item.setStringForType(url.absoluteString, 'public.file-url');
      item.setStringForType(url.lastPathComponent, 'public.utf8-plain-text');
    } else {
      item.setDataForType($.NSData.dataWithContentsOfFile(path), 'public.png');
      if (mode === 'cells') item.setStringForType('Итого 128', 'public.utf8-plain-text');
    }
    items.push(item);
  }
  return String(board.writeObjects($(items)));
}
"""


class Paste:
    def __init__(self, args):
        self.probe = Probe(args)
        self.out = self.probe.out
        self.results = []

    def record(self, ok, title, detail="", counted=True):
        self.results.append({"ok": bool(ok), "title": title, "detail": detail, "counted": counted})
        print((("PASS" if ok else "FAIL") if counted else "INFO") + f" {title} — {detail}", flush=True)

    def script(self, text, language=None):
        command = ["osascript"] + (["-l", language] if language else []) + ["-e", text]
        done = subprocess.run(command, capture_output=True, text=True, timeout=40)
        return (done.stdout + done.stderr).strip()

    def board(self, mode, *paths):
        done = subprocess.run(["osascript", "-l", "JavaScript", "-e", BOARD, mode, *paths], capture_output=True, text=True, timeout=40)
        return (done.stdout + done.stderr).strip()

    def info(self):
        return self.script("clipboard info")[:260]

    def finder_copy(self, path):
        subprocess.run(["pbcopy"], input=b"sentinel", timeout=10)
        said = self.script(f'tell application "Finder"\nactivate\nreveal (POSIX file "{path}" as alias)\nselect (POSIX file "{path}" as alias)\nend tell\ndelay 2\ntell application "System Events" to keystroke "c" using command down\ndelay 1')
        info = self.info()
        subprocess.run(["osascript", "-e", 'tell application "Finder" to close every window'], capture_output=True, timeout=20)
        return "furl" in info, said, info

    def state(self):
        time.sleep(1.2)
        view, value = self.probe.field_value()
        found = [element for element in view.snap.elements if element.identifier == "composer.attachment"]
        return value, len(found)

    def focus(self):
        self.probe.activate()
        view, field = self.probe.composer_field(10)
        cg.click(field.x + field.w - 12, field.y + field.h - 6)
        time.sleep(0.6)

    def run(self):
        folder = os.path.expanduser("~/PasteProbe")
        os.makedirs(folder, exist_ok=True)
        first = os.path.join(folder, "Смета на проверку от 15.12.26.pdf")
        second = os.path.join(folder, "Список покупок.txt")
        picture = os.path.join(folder, "Картинка.png")
        with open(first, "wb") as handle:
            handle.write(b"%PDF-1.4\n%%EOF\n")
        with open(second, "w") as handle:
            handle.write("хлеб\n")
        from PIL import Image
        Image.new("RGB", (240, 160), (90, 140, 200)).save(picture)

        probe = self.probe
        real, said, info = self.finder_copy(first)
        self.record(real, "Finder copied the file itself", f"{said!r}; {info}", counted=False)

        probe.launch("Light", "-paste")
        view, field = probe.composer_field(45)
        if not field:
            return self.record(False, "The composer is in the accessibility tree")
        probe.settle(6)
        self.focus()
        typing("Смотри: ", 0.02)
        value, count = self.state()
        start = value
        self.record(value.startswith("Смотри:") and count == 0, "Typing works, nothing is attached yet", f"{value!r}, {count}")

        if not real:
            self.record(True, "Finder copy replaced by a written pasteboard", f"{self.board('files', first)}; {self.info()}", counted=False)
        press(KEY_V, COMMAND)
        value, count = self.state()
        probe.shot("one-file")
        self.record(value == start and count == 1, "Pasting one file attaches it and leaves the text alone", f"{value!r}, attachments {count}, from Finder {real}")

        said = self.board("files", first, second, picture)
        press(KEY_V, COMMAND)
        value, count = self.state()
        probe.shot("three-files")
        self.record(value == start and count == 4, "Pasting three files attaches three and leaves the text alone", f"{value!r}, attachments {count}, board {said}")

        said = self.board("image", picture)
        press(KEY_V, COMMAND)
        value, count = self.state()
        self.record(value == start and count == 5, "Pasting a picture from the clipboard attaches it", f"{value!r}, attachments {count}, board {said}")

        subprocess.run(["pbcopy"], input="обычный текст".encode(), timeout=10, env={**os.environ, "LANG": "en_US.UTF-8"})
        press(KEY_V, COMMAND)
        value, count = self.state()
        probe.shot("text")
        self.record("обычный текст" in value and count == 5, "Pasting plain text still puts the text into the field", f"{value!r}, attachments {count}")

        said = self.board("cells", picture)
        press(KEY_V, COMMAND)
        value, count = self.state()
        self.record("Итого 128" in value, "Pasting table cells (text and picture together) still puts the text into the field", f"{value!r}, attachments {count}, board {said}")

        before, had = value, count
        self.board("files", second)
        said = self.script(f'tell application "System Events" to tell (first process whose unix id is {probe.process.pid}) to click menu item "Вставить" of menu 1 of (first menu bar item of menu bar 1 whose name is "Правка")')
        value, count = self.state()
        probe.shot("menu")
        self.record(value == before and count == had + 1, "Edit menu Paste with a file", f"text changed {value != before}: {value[-60:]!r}, attachments {had} → {count}; {said[:160]}", counted=False)

        view = probe.view()
        search = [element for element in view.snap.elements if element.role == "AXButton" and element.w > 0 and any(isinstance(text, str) and text in ("Поиск", "Search") for text in (element.description, element.title, element.help))]
        if search:
            cg.click(*search[0].center())
            time.sleep(1.2)
            self.board("files", second)
            press(KEY_V, COMMAND)
            time.sleep(1.2)
            view = probe.view()
            narrow = [element.value for element in view.snap.elements if element.role in ("AXTextField", "AXTextArea") and 0 < element.w <= 400]
            probe.shot("search")
            self.record(any(isinstance(text, str) and "Список" in text for text in narrow), "Pasting a file in the sidebar search", f"search fields {narrow}, attachments {self.state()[1]}", counted=False)
        else:
            self.record(False, "The sidebar search button is in the accessibility tree", counted=False)

    def finish(self):
        counted = [result for result in self.results if result["counted"]]
        failed = [result for result in counted if not result["ok"]]
        lines = [f"## Mac paste probe: {len(counted) - len(failed)}/{len(counted)} passed", ""]
        for result in self.results:
            mark = ("✅" if result["ok"] else "❌") if result["counted"] else "ℹ️"
            lines.append(f"- {mark} {result['title']} — {result['detail']}")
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
    paste = Paste(parser.parse_args())
    try:
        paste.run()
    except Exception as error:
        paste.record(False, "Paste checks crashed", f"{type(error).__name__}: {error}")
    finally:
        paste.probe.quit()
    sys.exit(paste.finish())


if __name__ == "__main__":
    main()
