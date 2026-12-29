import json, os, plistlib, re, shutil, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
root = os.getcwd()
here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(root, "macprobe")
home = os.path.expanduser("~")
base = os.path.join(home, "AkaiE2E", "zashchita")
results = []


def record(who, ok, title, detail=""):
    results.append((who, bool(ok), title, str(detail)))
    print("PASS" if ok else "FAIL", f"[{who}]", title, "—", detail, flush=True)


def sh(*args, **more):
    return subprocess.run(args, capture_output=True, text=True, timeout=more.pop("timeout", 120), **more)


def pump(text):
    start = text.index("final class MacOutputPump")
    end = text.index("\n}\n", start) + 3
    return "import Foundation\n\n" + text[start:end]


def bundle(version):
    source = os.path.join(here, version)
    folder = os.path.join(root, ".proba", version)
    shutil.rmtree(folder, ignore_errors=True)
    app = os.path.join(folder, f"Zash{version}.app", "Contents")
    os.makedirs(os.path.join(app, "MacOS"))
    paths = []
    for name in ("MacRunner.swift", "MacTools.swift", "MacHelper.swift"):
        shutil.copy(os.path.join(source, name), folder)
        paths.append(os.path.join(folder, name))
    open(os.path.join(folder, "Pump.swift"), "w").write(pump(open(os.path.join(source, "MacLink.swift")).read()))
    shutil.copy(os.path.join(here, "main.swift"), folder)
    paths += [os.path.join(folder, "Pump.swift"), os.path.join(folder, "main.swift")]
    binary = os.path.join(app, "MacOS", "Zash")
    built = sh("swiftc", "-swift-version", "5", "-o", binary, *paths, timeout=500)
    if built.returncode:
        print(built.stdout, built.stderr, flush=True)
        record(version, False, "сборка")
        return None, None
    identifier = f"dev.proba.zash.{version}"
    plistlib.dump({"CFBundleIdentifier": identifier, "CFBundleExecutable": "Zash", "CFBundleName": "Zash", "CFBundlePackageType": "APPL",
                   "NSPrincipalClass": "NSApplication"}, open(os.path.join(app, "Info.plist"), "wb"))
    rights = os.path.join(folder, "rights.plist")
    plistlib.dump({"com.apple.security.app-sandbox": True, "com.apple.security.files.user-selected.read-write": True,
                   "com.apple.security.temporary-exception.files.home-relative-path.read-write": ["/AkaiE2E/"]}, open(rights, "wb"))
    print(sh("codesign", "--force", "-s", "-", "--entitlements", rights, os.path.dirname(app)).stderr, flush=True)
    return binary, os.path.join(home, "Library", "Application Scripts", identifier, "akai-run.zsh")


def alive(tag):
    lines = sh("ps", "-axo", "pid,ppid,pgid,command").stdout.splitlines()
    return [line.strip() for line in lines if re.search(r"(^|\s)(/bin/)?sleep " + tag + r"\b", line)]


def jobs(n):
    return [
        {"name": "обычная", "command": "echo hi; echo bad >&2; exit 3"},
        {"name": "подмена", "command": "yes | head -2"},
        {"name": "кавычки", "command": "echo \"a 'b' $((2+3))\"; for i in 1 2; do echo $i; done"},
        {"name": "фоновая", "command": f"sleep {n}1 & echo hi", "tag": f"{n}1"},
        {"name": "nohup", "command": f"nohup sleep {n}2 >/dev/null 2>&1 & disown; echo hi", "tag": f"{n}2"},
        {"name": "упрямая", "command": f"(trap '' TERM INT HUP; sleep {n}3) & echo hi", "tag": f"{n}3"},
        {"name": "стоп", "command": f"echo go; sleep {n}4 & sleep {n}5", "tag": f"{n}[45]", "stop": 2},
        {"name": "стоп вложенный", "command": f"bash -c 'sleep {n}6 & nohup sleep {n}7'", "tag": f"{n}[67]", "stop": 2},
        {"name": "лимит времени", "command": f"sleep {n}8 & sleep {n}9", "tag": f"{n}[89]", "limit": 2},
        {"name": "быстрая после", "command": "true"},
        {"name": "домашняя", "command": "echo \"home=$HOME\"; cd ~ && pwd; ls -A ~ | head -20; echo x > ~/proba.txt && echo wrote"},
        {"name": "обычные программы", "command": "git --version; python3 --version; defaults read -g AppleLocale; mktemp; ls | wc -l; echo 'b\na' | sort | head -1; date +%Y; which git; plutil -help | head -1; sw_vers -productVersion"},
        {"name": "много вывода", "command": "yes abcdefghi | head -c 60000000", "slow": True},
        {"name": "много вывода сразу", "command": "yes abcdefghi | head -c 60000000"},
    ]


def go(who, binary, kind, n, script=None, target=None):
    if target:
        os.makedirs(os.path.dirname(target), exist_ok=True)
        open(target, "w").write(script)
        os.chmod(target, 0o755)
    os.makedirs(base, exist_ok=True)
    todo = jobs(n)
    process = subprocess.Popen([binary, kind, base], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    process.stdin.write(json.dumps([{k: v for k, v in job.items() if k != "tag"} for job in todo]))
    process.stdin.close()
    table = {}
    for line in process.stdout:
        line = line.rstrip()
        print(f"[{who}]", line[:1800], flush=True)
        if line.startswith("JOB "):
            row = json.loads(line[4:])
            job = next(item for item in todo if item["name"] == row["name"])
            if "tag" in job:
                row["left"] = alive(job["tag"])
                print(f"[{who}] осталось", row["left"], flush=True)
            table[row["name"]] = row
    process.wait()
    sh("pkill", "-9", "-f", f"^sleep {n}")
    time.sleep(1)
    return table


def check(who, t, kind):
    note = "Neron stopped the processes"
    a = t["обычная"]
    record(who, a.get("exit") == 3 and a["out"] == "hi\n" and a["err"].strip() == "bad", "обычная: код и вывод", (a.get("exit"), a.get("out"), a.get("err")))
    record(who, note not in a["err"] and note not in t["подмена"]["err"], "у обычных лишней записи нет")
    record(who, t["подмена"].get("exit") == 0 and t["подмена"]["out"] == "y\ny\n", "конвейер", t["подмена"].get("seconds"))
    record(who, t["кавычки"]["out"] == "a 'b' 5\n1\n2\n", "кавычки и цикл")
    for name in ("фоновая", "nohup", "упрямая"):
        row = t[name]
        record(who, row.get("exit") == 0 and row["out"] == "hi\n", f"{name}: результат цел", (row.get("exit"), row["out"][:80]))
        record(who, not row["left"], f"{name}: фоновое остановлено", (row.get("seconds"), row["left"]))
        record(who, note in row["err"], f"{name}: сказано, что остановлено")
    for name in ("стоп", "стоп вложенный"):
        row = t[name]
        record(who, row.get("cancelled") and not row["left"], f"{name}: всё остановлено", (row.get("seconds"), row["left"]))
    row = t["лимит времени"]
    record(who, row.get("timedout") and not row["left"], "лимит времени: всё остановлено", (row.get("seconds"), row["left"]))
    record(who, t["быстрая после"].get("exit") == 0 and t["быстрая после"]["seconds"] < 1.6, "быстрая команда быстрая", t["быстрая после"].get("seconds"))
    text = t["домашняя"]["out"]
    record(who, "wrote" in text and ("Containers" not in text or "/tmp/commands" in text), "домашняя папка", text[:300])
    record(who, t["обычные программы"].get("exit") == 0, "обычные программы", (t["обычные программы"]["out"] + t["обычные программы"]["err"])[:600])
    row = t["много вывода"]
    record(who, row.get("exit") == 0 and all(int(item.split(":")[1]) <= 9_000_000 for item in row["pump"]) and any("bytes skipped" in item for item in row["pump"]), "много вывода без связи: предел", (row["memory"], row["pump"]))
    record(who, t["много вывода сразу"].get("exit") == 0 and t["много вывода сразу"]["outsize"] <= 1048576, "много вывода", (t["много вывода сразу"].get("seconds"), t["много вывода сразу"]["memory"]))


def main():
    print(sh("sw_vers").stdout, sh("/bin/zsh", "--version").stdout, flush=True)
    shutil.rmtree(base, ignore_errors=True)
    os.makedirs(base)
    with ThreadPoolExecutor(2) as pool:
        (old, oldscript), (new, newscript) = pool.map(bundle, ("old", "new"))
    def text(binary, name):
        path = os.path.join(base, name)
        print(sh(binary, "sandbox", base, "--script", path).stdout, flush=True)
        return open(path).read()
    oldtext, newtext = text(old, "old.zsh"), text(new, "new.zsh")
    os.makedirs(os.path.dirname(newscript), exist_ok=True)
    def state(value):
        if value is None:
            if os.path.exists(newscript):
                os.remove(newscript)
        else:
            open(newscript, "w").write(value)
        return sh(new, "sandbox", base, "--script", os.path.join(base, "x.zsh")).stdout.split()[1]
    for value, wanted in ((None, "missing"), (oldtext, "older"), (newtext, "ready"), (newtext + "#", "outdated")):
        got = state(value)
        record("new", got == wanted, f"помощник: {wanted}", got)
    bare = newtext.replace("/usr/bin/perl", "/usr/bin/perl-missing")
    assert bare != newtext
    lanes = [
        [("new/sandbox", new, "sandbox", 81, None, None), ("old/sandbox", old, "sandbox", 85, None, None)],
        [("new/perl", new, "full", 82, newtext, newscript), ("new/без perl", new, "full", 83, bare, newscript)],
        [("new+старый помощник", new, "full", 84, oldtext, newscript.replace(".new/", ".second/")), ("old/full", old, "full", 86, oldtext, oldscript)],
    ]
    second = shutil.copytree(os.path.join(root, ".proba", "new"), os.path.join(root, ".proba", "second"))
    plist = os.path.join(second, "Zashnew.app", "Contents", "Info.plist")
    info = plistlib.load(open(plist, "rb"))
    info["CFBundleIdentifier"] = "dev.proba.zash.second"
    plistlib.dump(info, open(plist, "wb"))
    print(sh("codesign", "--force", "-s", "-", "--entitlements", os.path.join(second, "rights.plist"), os.path.join(second, "Zashnew.app")).stderr, flush=True)
    lanes[2][0] = (lanes[2][0][0], os.path.join(second, "Zashnew.app", "Contents", "MacOS", "Zash"), *lanes[2][0][2:])
    def lane(items):
        return [(item[0], go(*item), item[2]) for item in items]
    with ThreadPoolExecutor(3) as pool:
        for who, table, kind in [row for rows in pool.map(lane, lanes) for row in rows]:
            check(who, table, kind)
    with open(os.path.join(out, "summary.md"), "w") as handle:
        handle.write("## Защита команд\n\n| кто | итог | что | подробности |\n|---|---|---|---|\n")
        for who, ok, title, detail in results:
            handle.write(f"| {who} | {'✅' if ok else '❌'} | {title} | {detail[:200].replace(chr(10), ' ⏎ ').replace('|', '/')} |\n")
    shutil.rmtree(base, ignore_errors=True)


main()
