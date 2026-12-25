import os, plistlib, shutil, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import mac_probe_ax as ax
import mac_probe_cg as cg

here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(os.getcwd(), "macprobe")
folder = os.path.join(os.getcwd(), ".proba", "esc")
shutil.rmtree(folder, ignore_errors=True)
contents = os.path.join(folder, "Esc.app", "Contents")
os.makedirs(os.path.join(contents, "MacOS"))
source = os.path.join(folder, "Esc.swift")
shutil.copy(os.path.join(here, "esc/app.txt"), source)
plistlib.dump({"CFBundleIdentifier": "dev.proba.esc", "CFBundleExecutable": "Esc", "CFBundleName": "Esc", "CFBundlePackageType": "APPL", "NSPrincipalClass": "NSApplication"},
              open(os.path.join(contents, "Info.plist"), "wb"))
binary = os.path.join(contents, "MacOS", "Esc")
subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "5", "-target", "arm64-apple-macosx14.0", "-o", binary, source], check=True, timeout=300)
subprocess.run(["codesign", "--force", "-s", "-", os.path.dirname(contents)], check=True)
lines = ["## Esc", ""]
for variant in ("A", "B", "C", "D", "Av", "Bv"):
    log = os.path.join(out, f"esc-{variant}.log")
    process = subprocess.Popen([binary], env={**os.environ, "VARIANT": variant}, stderr=open(log, "w"), stdout=subprocess.DEVNULL)
    app = ax.App(process.pid)
    time.sleep(4)
    app.activate()
    time.sleep(1)
    cg.type_text("abc")
    time.sleep(0.8)
    with open(log, "a") as handle:
        handle.write("-- escape\n")
    cg.key(53)
    time.sleep(1.5)
    subprocess.run(["screencapture", "-x", os.path.join(out, f"esc-{variant}.png")], timeout=30)
    process.kill()
    process.wait()
    text = open(log).read()
    print(variant, text, flush=True)
    lines += [f"### {variant}", "```", text, "```"]
open(os.path.join(out, "summary.md"), "w").write("\n".join(lines) + "\n")
