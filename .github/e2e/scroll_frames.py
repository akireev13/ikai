import sys

BLANK = 80
SHIFT = 30
OVERSCROLL = 200


def parse(text):
    frames = []
    for line in text.splitlines():
        head, split, tail = line.partition(" | ")
        words = head.split()
        if not split or len(words) < 3 or words[1] != "frame":
            continue
        values = {}
        for word in words[2:]:
            key, _, value = word.partition("=")
            values[key] = float(value)
        if values.get("a") == 0:
            continue
        rows = []
        for item in tail.split():
            name, top, bottom = item.rsplit(":", 2)
            rows.append((name.rstrip("^$"), "^" in name, float(top), float(bottom)))
        frames.append((float(words[0]), values, rows))
    return frames


def blank(frame, overscroll=OVERSCROLL):
    _, values, rows = frame
    top, bottom = values["t"], values["b"]
    end = values["c"] - values["o"]
    if values["c"] <= bottom - top and rows:
        bottom = min(bottom, end, max(high for _, _, _, high in rows))
    elif bottom - end <= overscroll:
        bottom = min(bottom, end)
    edge, gap = top, 0
    for _, first, low, high in rows:
        if high <= top or low >= bottom:
            continue
        if not (first and low > edge):
            gap = max(gap, low - edge)
        edge = max(edge, high)
    return max(gap, bottom - edge)


def places(frame):
    _, values, rows = frame
    middle = (values["t"] + values["b"]) / 2
    nearest = {}
    for name, _, low, high in rows:
        away = max(low - middle, middle - high, 0)
        if name not in nearest or away < nearest[name][0]:
            nearest[name] = (away, low, high)
    return {name: (low, high) for name, (_, low, high) in nearest.items()}


def jumps(frames):
    found = []
    for old, new in zip(frames, frames[1:]):
        before = places(old)
        worst = None
        for name, (low, high) in places(new).items():
            if name not in before:
                continue
            shown = (before[name][1] > old[1]["t"] and before[name][0] < old[1]["b"]) or (high > new[1]["t"] and low < new[1]["b"])
            screen = low - before[name][0]
            content = screen + new[1]["o"] - old[1]["o"]
            if shown and abs(screen) > SHIFT and abs(content) > SHIFT and (worst is None or abs(screen) > abs(worst[2])):
                worst = (new[0], name[-6:], round(screen), round(old[1]["c"]), round(new[1]["c"]))
        if worst:
            found.append(worst)
    return found


def report(text, overscroll=OVERSCROLL):
    frames = parse(text)
    empty = [(index, blank(frame, overscroll)) for index, frame in enumerate(frames)]
    empty = [(index, gap) for index, gap in empty if gap > BLANK]
    lasting = sum(frames[index + 1][0] - frames[index][0] for index, _ in empty if index + 1 < len(frames))
    moved = jumps(frames)
    line = (f"{len(frames)} frames, blank {len(empty)} for {lasting:.2f} s up to {max((gap for _, gap in empty), default=0):.0f} pt, "
            f"jumps {len(moved)}: " + "; ".join(f"{time:.2f} {name} {screen} pt (content {before} -> {after})" for time, name, screen, before, after in moved[:12]))
    return frames, empty, moved, line


if __name__ == "__main__":
    path, since, answer = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    with open(path) as handle:
        lines = handle.read().splitlines()
    frames, empty, moved, line = report("\n".join(lines[since if since <= len(lines) else 0:]))
    with open(answer, "w") as handle:
        handle.write(f"{len(lines)}\n{'ok' if frames and not empty and not moved else 'fault'}\n{line}\n")
