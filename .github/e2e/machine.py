import ctypes
import glob
import json
import os
import re
import subprocess
import sys
import time

FIELDS = {"user": 0, "system": 1, "pageins": 4, "resident": 6, "footprint": 7, "instructions": 29, "cycles": 30, "runnable": 34}
TIMES = ("user", "system", "runnable")


class Machine:
    def __init__(self, device, out):
        self.device, self.out = device, out
        self.docs = os.path.expanduser(f"~/Library/Developer/CoreSimulator/Devices/{device}/data/Containers/Data/Application/*/Documents/probe-scroll.txt")
        self.lib = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
        base = (ctypes.c_uint32 * 2)()
        self.lib.mach_timebase_info(base)
        self.tick = base[0] / base[1] / 1e9
        self.place, self.dumps, self.past, self.used, self.pages = 0, 0, None, {}, {}

    def usage(self, pid):
        room = (ctypes.c_uint8 * 512)()
        if self.lib.proc_pid_rusage(pid, 4, ctypes.byref(room)) != 0:
            return None
        values = ctypes.cast(ctypes.byref(room, 16), ctypes.POINTER(ctypes.c_uint64))
        return {name: values[index] * (self.tick if name in TIMES else 1) for name, index in FIELDS.items()}

    def seconds(self, text):
        total = 0.0
        for part in text.replace("-", ":").split(":"):
            total = total * 60 + float(part)
        return total

    def processes(self):
        text = subprocess.run(["ps", "-Ao", "pid=,time=,comm="], capture_output=True, text=True, timeout=30).stdout
        found = {}
        for line in text.splitlines():
            words = line.split(None, 2)
            if len(words) == 3:
                found[int(words[0])] = (self.seconds(words[1]), words[2])
        return found

    def memory(self):
        text = subprocess.run(["vm_stat"], capture_output=True, text=True, timeout=30).stdout
        return {name.strip().strip('"'): int(value) for name, value in re.findall(r'^(.+?):\s+(\d+)\.', text, re.M)}

    def stalled(self):
        logs = sorted(glob.glob(self.docs), key=os.path.getmtime)
        if not logs:
            return 0
        size = os.path.getsize(logs[-1])
        if size < self.place:
            self.place = 0
        with open(logs[-1]) as handle:
            handle.seek(self.place)
            text = handle.read()
            self.place = handle.tell()
        return max([int(value) for value in re.findall(r" stall (\d+)", text)], default=0)

    def dump(self, pid):
        self.dumps += 1
        name = os.path.join(self.out, f"stall-{self.dumps}")
        began = time.strftime("%T")
        done = subprocess.run(["sudo", "-n", "spindump", str(pid), "4", "10", "-onlyTarget", "-timeline", "-noBinary", "-o", name + "-spindump.txt"], capture_output=True, text=True, timeout=120)
        subprocess.run(["sudo", "-n", "chmod", "644", name + "-spindump.txt"], capture_output=True, timeout=30)
        if done.returncode != 0:
            subprocess.run(["sample", str(pid), "3", "-mayDie", "-file", name + "-sample.txt"], capture_output=True, timeout=120)
        self.keep({"dump": self.dumps, "began": began, "code": done.returncode, "error": done.stderr[-200:]})

    def keep(self, row):
        with open(os.path.join(self.out, "machine.txt"), "a") as handle:
            handle.write(json.dumps({"at": time.strftime("%T"), **row}) + "\n")

    def look(self):
        now, processes, pages = time.time(), self.processes(), self.memory()
        pid = next((pid for pid, (_, name) in processes.items() if name.endswith("/Neron.app/Neron")), None)
        app = self.usage(pid) if pid else None
        stalled = self.stalled()
        if self.past:
            length = now - self.past[0]
            busy = sorted(((spent - self.used.get(other, (0, ""))[0], os.path.basename(name)) for other, (spent, name) in processes.items()), reverse=True)[:9]
            row = {"for": round(length, 1), "load": round(os.getloadavg()[0]), "stall": stalled, "busy": " ".join(f"{name}={100 * spent / length:.0f}" for spent, name in busy if spent > 0),
                   "pages": {name: pages.get(name, 0) - self.pages.get(name, 0) for name in ("Swapins", "Swapouts", "Decompressions", "Compressions", "Pageins")}}
            if app and self.past[1] == pid and self.past[2]:
                old = self.past[2]
                spent = app["user"] + app["system"] - old["user"] - old["system"]
                row["app"] = {"cpu": round(100 * spent / length), "system": round(100 * (app["system"] - old["system"]) / length), "waiting": round(100 * (app["runnable"] - old["runnable"] - spent) / length),
                              "minstructions": round((app["instructions"] - old["instructions"]) / length / 1e6), "pageins": app["pageins"] - old["pageins"],
                              "footprint": round(app["footprint"] / 1e6), "resident": round(app["resident"] / 1e6)}
            self.keep(row)
        self.past, self.used, self.pages = (now, pid, app), processes, pages
        if pid and stalled > 1500 and self.dumps < 3:
            self.dump(pid)
            self.past = None

    def run(self):
        while True:
            try:
                self.look()
            except Exception as error:
                self.keep({"error": repr(error)[:200]})
            time.sleep(5)


if __name__ == "__main__":
    Machine(*sys.argv[1:3]).run()
