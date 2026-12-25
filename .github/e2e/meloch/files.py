import base64, glob, json, os, plistlib, re, shutil, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import mac_probe_ax as ax
import mac_probe_cg as cg

here = os.path.dirname(os.path.abspath(__file__))
root = os.getcwd()
out = os.path.join(root, "macprobe")
home = os.path.expanduser("~")
base = os.path.join(home, "AkaiE2E")
downloads = os.path.join(home, "Downloads")
results = []


def record(version, ok, title, detail=""):
    results.append((version, bool(ok), title, detail))
    print(("PASS" if ok else "FAIL"), f"[{version}]", title, "—", detail, flush=True)


def sh(*args, **more):
    return subprocess.run(args, capture_output=True, text=True, timeout=more.pop("timeout", 120), **more)


def bundle(name, version, sources, frameworks=()):
    folder = os.path.join(root, ".proba", f"{name}-{version}")
    shutil.rmtree(folder, ignore_errors=True)
    app = os.path.join(folder, f"{name}{version}.app", "Contents")
    os.makedirs(os.path.join(app, "MacOS"))
    paths = []
    for file, text in sources.items():
        path = os.path.join(folder, file)
        open(path, "w").write(text)
        paths.append(path)
    binary = os.path.join(app, "MacOS", name)
    built = sh("swiftc", "-swift-version", "5", "-o", binary, *paths, timeout=400)
    if built.returncode:
        print(built.stdout, built.stderr, flush=True)
        raise SystemExit(f"{name} {version} did not build")
    plistlib.dump({"CFBundleIdentifier": f"dev.proba.{name}.{version}", "CFBundleExecutable": name, "CFBundleName": name, "CFBundlePackageType": "APPL",
                   "NSPrincipalClass": "NSApplication"}, open(os.path.join(app, "Info.plist"), "wb"))
    rights = os.path.join(folder, "rights.plist")
    plistlib.dump({"com.apple.security.app-sandbox": True, "com.apple.security.files.user-selected.read-write": True,
                   "com.apple.security.temporary-exception.files.home-relative-path.read-write": ["/AkaiE2E/"]}, open(rights, "wb"))
    signed = sh("codesign", "--force", "-s", "-", "--entitlements", rights, os.path.dirname(app))
    print("sign", signed.returncode, signed.stderr.strip(), flush=True)
    return binary


def saver_source(text):
    start = text.index("#if os(macOS)\nenum FileSaver {")
    end = text.index("#endif", start) + len("#endif")
    return "import AppKit\nimport Foundation\n\n" + text[start:end] + "\n"


def look(path):
    info = os.stat(path)
    listing = sh("ls", "-le", path).stdout
    names = sh("xattr", path).stdout.split()
    return {"mode": oct(info.st_mode & 0o7777), "birth": int(info.st_birthtime), "mtime": info.st_mtime, "xattr": sorted(names),
            "acl": [line.strip() for line in listing.splitlines()[1:]], "text": open(path).read() if os.access(path, os.R_OK) else None}


def encoded(text):
    return base64.b64encode(text.encode()).decode()


def tools(version, binary):
    folder = os.path.join(base, f"tools-{version}")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    script, secret, locked, long = (os.path.join(folder, name) for name in ("run.sh", "secret.txt", "readonly.txt", "long.txt"))
    for path, text in ((script, "#!/bin/bash\necho old\n"), (secret, "old\n"), (locked, "old\n"), (long, "old\n")):
        open(path, "w").write(text)
        sh("xattr", "-w", "ru.proba.note", "keep", path)
    sh("xattr", "-w", "com.apple.metadata:_kMDItemUserTags", "bplist-red", script)
    sh("chmod", "+a", "everyone allow read", script)
    sh("touch", "-t", "202001020304", script)
    os.chmod(script, 0o755)
    os.chmod(secret, 0o600)
    os.chmod(locked, 0o444)
    os.chmod(long, 0o640)
    before = {path: look(path) for path in (script, secret, locked, long)}
    head, tail = "a" * 1000, "b" * 500
    jobs = [("run.sh", {"data": encoded("#!/bin/bash\necho new\n")}), ("secret.txt", {"data": encoded("new\n")}), ("readonly.txt", {"data": encoded("new\n")}),
            ("long.txt", {"data": encoded(head), "offset": 0, "final": False}), ("long.txt", {"data": encoded(tail), "offset": 1000, "final": True, "mtime": 1700000000}),
            ("fresh.txt", {"data": encoded("fresh\n")})]
    started = time.time()
    run = subprocess.run([binary, folder], input=json.dumps([{"tool": "write", "args": {"path": f"Proba/{name}", **args}} for name, args in jobs]),
                         capture_output=True, text=True, timeout=60)
    print(run.stdout, run.stderr[-1500:], flush=True)
    record(version, run.stdout.count("ok ") == len(jobs), "запись: все шесть записей прошли", run.stdout.replace("\n", "; ")[:200])
    after = {path: look(path) for path in (script, secret, locked, long)}
    for path in after:
        print(version, os.path.basename(path), "\n  before", before[path], "\n  after ", {**after[path], "text": (after[path]["text"] or "")[:30]}, flush=True)
    a, b = after[script], before[script]
    record(version, a["text"] and "echo new" in a["text"], "сценарий: новое содержимое")
    record(version, a["mode"] == b["mode"], "сценарий: право запуска", f"{b['mode']} → {a['mode']}")
    record(version, set(b["xattr"]) - {"com.apple.provenance"} <= set(a["xattr"]), "сценарий: метки", f"{b['xattr']} → {a['xattr']}")
    record(version, a["acl"] == b["acl"], "сценарий: особые права", f"{b['acl']} → {a['acl']}")
    record(version, a["birth"] == b["birth"], "сценарий: дата создания", f"{b['birth']} → {a['birth']}")
    record(version, a["mtime"] >= started - 2, "сценарий: дата изменения новая")
    ran = sh("/bin/bash", "-c", f"'{script}'")
    record(version, ran.stdout.strip() == "new", "сценарий запускается", (ran.stdout + ran.stderr).strip()[:160])
    record(version, after[secret]["mode"] == "0o600" and after[secret]["text"] == "new\n", "личный файл остался закрытым", after[secret]["mode"])
    record(version, after[locked]["mode"] == "0o444" and after[locked]["text"] == "new\n", "файл только для чтения остался таким", after[locked]["mode"])
    record(version, after[long]["text"] == head + tail and after[long]["mode"] == "0o640" and int(after[long]["mtime"]) == 1700000000, "файл по частям", f"{after[long]['mode']} {len(after[long]['text'])} {after[long]['mtime']}")
    fresh = look(os.path.join(folder, "fresh.txt"))
    record(version, fresh["text"] == "fresh\n" and fresh["mode"] == "0o644", "новый файл", f"{fresh['mode']} {fresh['xattr']}")
    left = [name for name in os.listdir(folder) if name.endswith(".akai-part")]
    record(version, not left, "временного не осталось", str(left))


def shot(name):
    sh("screencapture", "-x", os.path.join(out, f"{name}.png"), timeout=30)


def press(app, titles, name, timeout=12):
    deadline = time.time() + timeout
    snap = None
    while time.time() < deadline:
        snap = app.snapshot()
        for element in snap.elements:
            if element.role == "AXButton" and (element.title in titles or element.description in titles) and element.w > 0:
                print("press", element.describe(), app.press(element), flush=True)
                return True
        time.sleep(0.5)
    if snap:
        snap.dump(os.path.join(out, f"tree-{name}.txt"))
    return False


def saver(version, binary):
    source = os.path.join(base, f"source-{version}")
    shutil.rmtree(source, ignore_errors=True)
    os.makedirs(source)
    for case in ("replace", "broken", "fresh"):
        name = f"proba-{version}-{case}.txt"
        target = os.path.join(downloads, name)
        local = os.path.join(source, "local.txt")
        open(local, "w").write("NEW CONTENT\n")
        if os.path.exists(target):
            os.remove(target)
        if case != "fresh":
            open(target, "w").write("OLD CONTENT\n")
            sh("xattr", "-w", "ru.proba.note", "keep", target)
        process = subprocess.Popen([binary, local, name], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        app = ax.App(process.pid)
        time.sleep(4)
        app.activate()
        time.sleep(1)
        shot(f"{version}-{case}-1-panel")
        saved = press(app, ("Save",), f"{version}-{case}-panel")
        if not saved:
            cg.key(36)
        time.sleep(2)
        if case != "fresh":
            shot(f"{version}-{case}-2-replace")
            if case == "broken":
                os.remove(local)
            replaced = press(app, ("Replace",), f"{version}-{case}-replace")
            record(version, replaced, f"{case}: кнопка «Заменить» нажата")
            time.sleep(2)
        shot(f"{version}-{case}-3-after")
        text = open(target).read() if os.path.exists(target) else None
        if case == "broken":
            record(version, text == "OLD CONTENT\n", "сохранение сорвалось: старый файл цел", repr(text))
            snap = app.snapshot()
            words = [element.text() for element in snap.elements if element.role == "AXStaticText"]
            print("alert", words, flush=True)
        else:
            record(version, text == "NEW CONTENT\n", f"{case}: файл сохранён", repr(text))
        process.kill()
        said = process.communicate(timeout=10)[0].decode(errors="replace")
        print("said", said[-600:], flush=True)
        extra = [item for item in os.listdir(downloads) if item.startswith(f"proba-{version}") and item != name or "Being Saved" in item or item.startswith(".sb-")]
        record(version, not extra, f"{case}: лишних файлов рядом нет", str(extra))
        if os.path.exists(target):
            print(look(target), flush=True)
            os.remove(target)


def names():
    wanted = {"Read & Speak", "Spoken Content", "Voices", "Accessibility", "System Voice", "Live Speech"}
    spots = glob.glob("/Library/Developer/CoreSimulator/Volumes/*/Library/Developer/CoreSimulator/Profiles/Runtimes/*.simruntime/Contents/Resources/RuntimeRoot/System/Library/PreferenceBundles/AccessibilitySettings.bundle")
    spots += glob.glob("/System/Library/ExtensionKit/Extensions/Accessibility*.appex/Contents/Resources") + glob.glob("/System/Library/PreferencePanes/UniversalAccessPref.prefPane/Contents/Resources")
    for spot in spots:
        print("names", spot, flush=True)
        for path in glob.glob(spot + "/*.loctable"):
            try:
                table = plistlib.load(open(path, "rb"))
            except Exception:
                continue
            english, russian = table.get("en", {}), table.get("ru", {})
            for key, value in english.items():
                if isinstance(value, str) and value in wanted:
                    print("  ", os.path.basename(path), key, "|", value, "|", russian.get(key), flush=True)


def main():
    os.makedirs(base, exist_ok=True)
    print("trusted", ax.trusted(), cg.preflight(), sh("sw_vers").stdout, flush=True)
    old, new = os.path.join(here, "old"), os.path.join(root, "Akai")
    sources = {"old": (os.path.join(old, "MacTools.txt"), os.path.join(old, "FileActions.txt")),
               "new": (os.path.join(new, "Services/MacAccess/MacTools.swift"), os.path.join(new, "UI/Shared/Components/FileActions.swift"))}
    for version, (mac, actions) in sources.items():
        tools(version, bundle("tools", version, {"MacTools.swift": open(mac).read(), "main.swift": open(os.path.join(here, "tools/main.txt")).read()}))
        saver(version, bundle("saver", version, {"FileSaver.swift": saver_source(open(actions).read()), "main.swift": open(os.path.join(here, "saver/main.txt")).read()}))
    try:
        names()
    except Exception as error:
        print("names", repr(error), flush=True)
    lines = ["## Files", "", "| Version | Result | Check | Detail |", "|---|---|---|---|"]
    lines += [f"| {v} | {'PASS' if ok else 'FAIL'} | {t} | {d.replace('|', '/')} |" for v, ok, t, d in results]
    open(os.path.join(out, "summary.md"), "w").write("\n".join(lines) + "\n")
    return 0 if all(ok for v, ok, _, _ in results if v == "new") else 1


sys.exit(main())
