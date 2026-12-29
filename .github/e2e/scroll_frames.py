import sys

BLANK = 80
SHIFT = 30
OVERSCROLL = 200
UNFOLD = 0.5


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
            rows.append((name.rstrip("^$"), "^" in name, float(top), float(bottom), "$" in name))
        frames.append((float(words[0]), values, rows))
    return frames


def gaps(frame, overscroll=OVERSCROLL):
    _, values, rows = frame
    top, bottom = values["t"], values["b"]
    end = values["c"] - values["o"]
    if values["c"] <= bottom - top and rows:
        bottom = min(bottom, end, max(row[3] for row in rows))
    elif bottom - end <= overscroll:
        bottom = min(bottom, end)
    edge, gap, ended = top, 0, False
    for _, first, low, high, last in rows:
        ended = ended or last and low < bottom
        if high <= top or low >= bottom:
            continue
        if not (first and low > edge):
            gap = max(gap, low - edge)
        edge = max(edge, high)
    under = max(0, bottom - edge)
    return (gap, under) if ended else (max(gap, under), 0)


def blank(frame, overscroll=OVERSCROLL):
    return gaps(frame, overscroll)[0]


def unfolding(frames, overscroll):
    longest, worst, since = 0, 0, None
    for index, frame in enumerate(frames):
        under = gaps(frame, overscroll)[1]
        if under > BLANK:
            since = frame[0] if since is None else since
            worst = max(worst, under)
            until = frames[index + 1][0] if index + 1 < len(frames) else since + 60
            longest = max(longest, until - since)
        else:
            since = None
    return longest, worst


def places(frame):
    _, values, rows = frame
    middle = (values["t"] + values["b"]) / 2
    nearest = {}
    for name, _, low, high, _ in rows:
        away = max(low - middle, middle - high, 0)
        if name not in nearest or away < nearest[name][0]:
            nearest[name] = (away, low, high)
    return {name: (low, high) for name, (_, low, high) in nearest.items()}


def speeds(name, index, spots, frames):
    found = []
    for first, second in ((index - 1, index), (index + 1, index + 2)):
        if first < 0 or second >= len(frames) or name not in spots[first] or name not in spots[second]:
            continue
        passed = frames[second][0] - frames[first][0]
        if 0 < passed < 0.5 and max(late(frames[first]), late(frames[second])) < 0.012:
            found.append((spots[second][name][0] - spots[first][name][0]) / passed)
    return found


def late(frame):
    return frame[1].get("z", 0) / 1000


def carries(speed, screen, old, new):
    least = max(0, new[0] - late(new) - old[0])
    most = new[0] - old[0] + late(old)
    nearest = min(max(screen / speed, least), most)
    return abs(screen - speed * nearest) <= SHIFT


def at_end(frame):
    _, values, _ = frame
    return abs(values["c"] - values["o"] - values["b"]) < 2


def below(name, spots):
    return max(high for _, high in spots.values()) - spots[name][1]


def jumps(frames):
    found = []
    spots = [places(frame) for frame in frames]
    for index, (old, new) in enumerate(zip(frames, frames[1:])):
        before = spots[index]
        ended = at_end(old) and at_end(new) and blank(new) <= BLANK
        worst = None
        for name, (low, high) in spots[index + 1].items():
            if name not in before:
                continue
            shown = (before[name][1] > old[1]["t"] and before[name][0] < old[1]["b"]) or (high > new[1]["t"] and low < new[1]["b"])
            screen = low - before[name][0]
            content = screen + new[1]["o"] - old[1]["o"]
            passed = new[0] - old[0]
            carried = any(abs(speed) > 100 and (carries(speed, screen, old, new) or passed > 0.1 and speed * screen > 0)
                          for speed in speeds(name, index, spots, frames))
            pushed = ended and abs(screen + below(name, spots[index + 1]) - below(name, before)) <= SHIFT
            if shown and not carried and not pushed and abs(screen) > SHIFT and abs(content) > SHIFT and (worst is None or abs(screen) > abs(worst[2])):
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
    longest, worst = unfolding(frames, overscroll)
    if longest > UNFOLD:
        empty.append((len(frames), worst))
    line = (f"{len(frames)} frames, blank {len(empty)} for {lasting:.2f} s up to {max((gap for _, gap in empty), default=0):.0f} pt, "
            f"under the answer {longest:.2f} s up to {worst:.0f} pt, jumps {len(moved)}: " + "; ".join(f"{time:.2f} {name} {screen} pt (content {before} -> {after})" for time, name, screen, before, after in moved[:12]))
    return frames, empty, moved, line


if __name__ == "__main__":
    path, since, answer = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    with open(path) as handle:
        lines = handle.read().splitlines()
    start = since if since <= len(lines) else 0
    if not parse("\n".join(lines[start:])):
        start = max((index for index, text in enumerate(lines[:start]) if " frame " in text), default=0)
    frames, empty, moved, line = report("\n".join(lines[start:]))
    with open(answer, "w") as handle:
        handle.write(f"{len(lines)}\n{'ok' if frames and not empty and not moved else 'fault'}\n{line}\n")
