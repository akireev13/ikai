import argparse
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mac_paste import Paste
from mac_probe import COMMAND, KEY_V, press


class Many(Paste):
    def copy_many(self, paths):
        subprocess.run(["pbcopy"], input=b"sentinel", timeout=10)
        listed = ", ".join(f'(POSIX file "{path}" as alias)' for path in paths)
        said = self.script(f'tell application "Finder"\nactivate\nreveal {{{listed}}}\nselect {{{listed}}}\nend tell\ndelay 2\ntell application "System Events" to keystroke "c" using command down\ndelay 1')
        info = self.info()
        subprocess.run(["osascript", "-e", 'tell application "Finder" to close every window'], capture_output=True, timeout=20)
        return "furl" in info, f"{said!r}; {info[:120]}"

    def group(self, tag, copy, paths, times):
        good, how = copy(paths)
        self.probe.launch("Light", f"-{tag}")
        view, field = self.probe.composer_field(45)
        self.probe.settle(6)
        self.focus()
        counts, notices = [], []
        had = 0
        for _ in range(times):
            press(KEY_V, COMMAND)
            value, count = self.state()
            counts.append(count - had)
            had = count
            view = self.probe.view()
            notices += [text for element in view.snap.elements for text in (element.value, element.description, element.title) if isinstance(text, str) and "прочитать" in text][:1]
        self.probe.shot(tag)
        self.probe.quit()
        self.record(good and counts == [len(paths)] * times, f"{tag}: every paste attaches {len(paths)}", f"attached {counts}, text {value[:60]!r}, notices {notices[:3]}, {how}")

    def run(self):
        folder = os.path.expanduser("~/PasteProbe")
        os.makedirs(folder, exist_ok=True)
        big = os.path.join(folder, "Большая смета от 15.12.26.pdf")
        note = os.path.join(folder, "Список покупок.txt")
        picture = os.path.join(folder, "Картинка.png")
        with open(big, "wb") as handle:
            handle.write(b"%PDF-1.4\n" + os.urandom(3_200_000))
        with open(note, "w") as handle:
            handle.write("хлеб\n")
        from PIL import Image
        Image.new("RGB", (240, 160), (90, 140, 200)).save(picture)
        self.group("finder-one", self.copy_many, [big], 8)
        self.group("finder-three", self.copy_many, [big, note, picture], 6)
        self.group("written-three", lambda paths: (True, self.board("files", *paths)), [big, note, picture], 4)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True)
    parser.add_argument("--hub", required=True)
    parser.add_argument("--out", required=True)
    paste = Many(parser.parse_args())
    try:
        paste.run()
    except Exception as error:
        paste.record(False, "Paste checks crashed", f"{type(error).__name__}: {error}")
    finally:
        paste.probe.quit()
    sys.exit(paste.finish())


if __name__ == "__main__":
    main()
