import json, os, subprocess, sys, time
app, out = sys.argv[1:3]
device = open(".probe-device").read()
ident = "dev.kireyeu.ikai"
results = []


def sim(*args, timeout=120):
    return subprocess.run(["xcrun", "simctl", *args], capture_output=True, text=True, timeout=timeout)


def fresh():
    sim("uninstall", device, ident)
    print("install", sim("install", device, app).returncode, flush=True)


def go(phases):
    ran = sim("launch", "--console-pty", device, ident, "-Zash", phases)
    lines = [line[5:] for line in ran.stdout.splitlines() if line.startswith("ZASH ")]
    print(phases, "\n  ", "\n   ".join(lines), ran.stderr.strip()[:300], flush=True)
    rows = [json.loads(line) for line in lines if line.startswith("{")]
    return rows[-1] if rows else {}


def record(ok, title, detail=""):
    results.append((bool(ok), title, str(detail)))
    print("PASS" if ok else "FAIL", title, "—", detail, flush=True)


def shot(name):
    sim("launch", device, ident)
    time.sleep(8)
    sim("io", device, "screenshot", os.path.join(out, name + ".png"))
    sim("terminate", device, ident)


HERE = "cku"
fresh()
a = go("signout+dump")
record(a.get("signed") is False and a.get("stored") == "-", "чистая установка: не вошли", a)
go("oldkeys+oldfiles+level")
b = go("dump")
record(b.get("signed") and b.get("key") == "zash-key-old" and b.get("chats") == ["Старый чат"], "обновление: вход и чаты на месте", b)
record(set(b["kinds"].values()) == {HERE}, "обновление: ключи только на этом телефоне", b["kinds"])
record(b["excluded"], "обновление: чаты не идут в копию", b["excluded"])
record(b["installed"], "обновление: метка поставлена")
c = go("dump")
record(c.get("key") == "zash-key-old" and c["installed"], "повторный запуск", c.get("ms"))
print("files", c["files"], flush=True)
d = go("change+savefiles+dump")
record(d.get("stored") == "zash-key-changed" and set(d["kinds"].values()) == {HERE}, "ключ обновился на месте", d["kinds"])
record(d["excluded"] and len(d["files"]) == 5, "новые файлы на месте", d["files"])
e = go("clear+savefiles+dump")
record(e["excluded"], "после очистки папка снова вне копии", e["files"])
shot("1-voshli")
sim("install", device, app)
f = go("dump")
record(f.get("signed") and f.get("stored") == "zash-key-changed", "установка поверх: вход цел", f.get("key"))
fresh()
g = go("dump")
record(g.get("signed") is False and set(g["kinds"].values()) == {"status -25300"}, "удалили и поставили заново: старый вход стёрт", g)
shot("2-zanovo")
h = go("signin+dump")
record(h.get("signed") and h["installed"] and h["kinds"]["credentials"] == HERE, "вход после переустановки", h)
i = go("dump")
record(i.get("signed") and i.get("key") == "zash-key-signin", "и он сохраняется", i.get("key"))
fresh()
go("signout")
go("oldkeys+oldfiles")
j = go("dump")
record(j.get("signed") and j.get("key") == "zash-key-old", "обновление без выбранной модели: вход цел", j.get("key"))
fresh()
go("oldkeys+level")
k = go("dump")
record(k.get("signed"), "обновление без чатов: вход цел", k.get("key"))
with open(os.path.join(out, "summary.md"), "w") as handle:
    handle.write("## Ключ и чаты на айфоне\n\n| итог | что | подробности |\n|---|---|---|\n")
    for ok, title, detail in results:
        handle.write(f"| {'✅' if ok else '❌'} | {title} | {detail[:300].replace('|', '/')} |\n")
