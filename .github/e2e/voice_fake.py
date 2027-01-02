import array
import base64
import hashlib
import json
import socket
import struct
import threading
import time

LOCK = threading.Lock()
PLANS = []
BATCH = []
SAYS = []
SPOKEN = []
LOG = []
REPORTS = []
STARTED = time.time()
RATE = 32000
WORD_MIN = 0.25


def note(**row):
    row["t"] = round(time.time() - STARTED, 2)
    with LOCK:
        LOG.append(row)


def take(queue):
    with LOCK:
        return queue.pop(0) if queue else {}


def levels(data):
    block = 320
    out = []
    for offset in range(0, len(data) - 1, block):
        piece = data[offset:offset + block]
        first = piece[:2]
        if piece == first * (len(piece) // 2):
            out.append((struct.unpack("<h", first)[0], len(piece)))
        else:
            values = array.array("h", piece[: len(piece) // 2 * 2])
            value, count = values[0], 0
            for item in values:
                if item == value:
                    count += 1
                else:
                    out.append((value, count * 2))
                    value, count = item, 1
            out.append((value, count * 2))
    return out


def number(value):
    return (abs(value) - 1000) // 100 if abs(value) >= 900 else None


class Listener:
    def __init__(self, final_ms, quiet_ms):
        self.final_after = final_ms / 1000
        self.quiet_after = quiet_ms / 1000
        self.time = 0.0
        self.value = None
        self.run = 0.0
        self.counted = False
        self.words = []
        self.segment = 0
        self.start = None
        self.voiced = 0.0
        self.quiet = 0.0
        self.active = False
        self.finals = []
        self.rest = b""

    def feed(self, data):
        data = self.rest + data
        self.rest = data[len(data) // 2 * 2:]
        data = data[: len(data) // 2 * 2]
        events = []
        for value, size in levels(data):
            span = size / RATE
            heard = number(value)
            if heard is None:
                self.value, self.run, self.counted = None, 0.0, False
                self.quiet += span
                self.time += span
                if self.words and self.quiet >= self.final_after:
                    events.append(self.final())
                if self.active and self.quiet >= self.quiet_after:
                    self.active = False
                    events.append({"type": "speech", "active": False, "at": round(self.time, 3)})
                continue
            if heard != self.value:
                self.value, self.run, self.counted = heard, 0.0, False
            if not self.active:
                self.active = True
                events.append({"type": "speech", "active": True, "at": round(self.time, 3)})
            self.quiet = 0.0
            self.run += span
            self.time += span
            self.voiced = self.time
            if not self.counted and self.run >= WORD_MIN:
                self.counted = True
                if self.start is None:
                    self.start = self.time - self.run
                self.words.append(f"слово{heard}")
                events.append({"type": "partial", "segment": self.segment, "text": " ".join(self.words), "start": round(self.start, 3)})
        return events

    def final(self):
        text = " ".join(self.words)
        event = {"type": "final", "segment": self.segment, "text": text, "start": round(self.start or 0, 3), "end": round(self.voiced, 3)}
        self.finals.append(text)
        self.segment += 1
        self.words = []
        self.start = None
        return event

    def finish(self):
        return [self.final()] if self.words else []


def words_of(pcm):
    listener = Listener(10 ** 9, 10 ** 9)
    listener.feed(pcm)
    return " ".join(listener.words)


def frame(opcode, payload):
    size = len(payload)
    head = bytes([0x80 | opcode])
    if size < 126:
        head += bytes([size])
    elif size < 65536:
        head += bytes([126]) + struct.pack(">H", size)
    else:
        head += bytes([127]) + struct.pack(">Q", size)
    return head + payload


def read_frame(stream):
    head = stream.read(2)
    if len(head) < 2:
        return None, b""
    opcode, size = head[0] & 15, head[1] & 127
    if size == 126:
        size = struct.unpack(">H", stream.read(2))[0]
    elif size == 127:
        size = struct.unpack(">Q", stream.read(8))[0]
    mask = stream.read(4) if head[1] & 128 else None
    data = stream.read(size)
    if mask:
        mask_long = (mask * (size // 4 + 1))[:size]
        data = (int.from_bytes(data, "big") ^ int.from_bytes(mask_long, "big")).to_bytes(size, "big") if size else b""
    return opcode, data


def stream(handler):
    plan = take(PLANS)
    handler.close_connection = True
    if plan.get("refuse"):
        note(what="refused")
        handler.error(503, "voice_unavailable", "Speech recognition is unavailable")
        return
    key = handler.headers.get("Sec-WebSocket-Key", "")
    accept = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
    handler.wfile.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n").encode())
    handler.wfile.flush()
    listener = None
    received = 0
    silent = False
    note(what="open", plan=plan)

    def send(event):
        if not silent:
            handler.wfile.write(frame(1, json.dumps(event, ensure_ascii=False).encode()))
            handler.wfile.flush()

    def drop(code=None):
        note(what="drop", seconds=round(received / RATE, 2), code=code, finals=listener.finals if listener else [], words=len(listener.words) if listener else 0)
        if code:
            handler.wfile.write(frame(8, struct.pack(">H", code)))
            handler.wfile.flush()
        try:
            handler.connection.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    while True:
        try:
            opcode, data = read_frame(handler.rfile)
        except (OSError, struct.error):
            opcode, data = None, b""
        if opcode is None or opcode == 8:
            note(what="closed", seconds=round(received / RATE, 2), finals=listener.finals if listener else [])
            return
        if opcode == 9:
            if not silent:
                handler.wfile.write(frame(10, data))
                handler.wfile.flush()
            continue
        if opcode == 2 and listener:
            received += len(data)
            if "drop_at" in plan and received / RATE >= plan["drop_at"]:
                return drop(plan.get("code"))
            if "silent_from" in plan and received / RATE >= plan["silent_from"] and not silent:
                silent = True
                note(what="silent", seconds=round(received / RATE, 2))
            if not silent:
                for event in listener.feed(data):
                    if "lag_from" not in plan or listener.time < plan["lag_from"]:
                        send(event)
            continue
        if opcode != 1:
            continue
        message = json.loads(data.decode())
        if message.get("type") == "start":
            pause = message.get("pause_ms", 600)
            listener = Listener(plan.get("final_ms", pause), plan.get("quiet_ms", pause))
            send({"type": "ready"})
        elif message.get("type") == "cancel":
            note(what="cancel", seconds=round(received / RATE, 2))
            return
        elif message.get("type") == "stop":
            note(what="stop", seconds=round(received / RATE, 2))
            if plan.get("drop_on_stop"):
                return drop()
            if plan.get("no_done"):
                silent = True
                continue
            for event in listener.finish():
                send(event)
            send({"type": "done", "text": " ".join(listener.finals)})


def transcribe(handler):
    plan = take(BATCH)
    pcm = handler.raw[44:]
    note(what="batch", seconds=round(len(pcm) / RATE, 2), plan=plan)
    time.sleep(plan.get("wait", 0.2))
    if plan.get("fail"):
        return handler.error(503, "voice_unavailable", "Speech recognition is unavailable")
    handler.send_json(200, {"text": words_of(pcm)})


def tone(seconds, value=3000):
    return struct.pack("<h", value) * int(24000 * seconds)


def settings(handler):
    handler.send_json(200, {"available": True, "formats": ["pcm"], "voice": "female", "voices": []})


def say(handler):
    plan = take(SAYS)
    seconds = plan.get("seconds", 3)
    note(what="say", plan=plan)
    handler.close_connection = True
    handler.send_response(200)
    handler.send_header("Content-Type", "audio/pcm")
    if plan.get("cut"):
        handler.send_header("Content-Length", str(int(48000 * seconds)))
    handler.send_header("Connection", "close")
    handler.end_headers()
    left = plan.get("cut", seconds)
    while left > 0.01:
        piece = min(left, 0.5)
        handler.wfile.write(tone(piece))
        handler.wfile.flush()
        left -= piece
        time.sleep(0.1)


def speech_events(handler, run_id):
    plan = take(SPOKEN)
    note(what="speech", plan=plan)
    handler.close_connection = True
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream; charset=utf-8")
    handler.send_header("Connection", "close")
    handler.end_headers()
    for index in range(plan.get("chunks", 3)):
        row = {"event": "speech.chunk", "seq": index, "text": f"Фраза {index + 1}. ", "format": "pcm", "audio": base64.b64encode(tone(1)).decode()}
        handler.wfile.write(("data: " + json.dumps(row, ensure_ascii=False) + "\n\n").encode())
        handler.wfile.flush()
        time.sleep(0.05)
    handler.wfile.write(b'data: {"event": "speech.done"}\n\n')
    handler.wfile.flush()


def control(handler):
    data = handler.data
    with LOCK:
        for name, queue in (("plans", PLANS), ("batch", BATCH), ("says", SAYS), ("spoken", SPOKEN)):
            queue[:] = data.get(name) or []
        LOG.clear()
    handler.send_json(200, {"ok": True})


def state(handler):
    with LOCK:
        payload = {"log": list(LOG), "left": {"plans": len(PLANS), "batch": len(BATCH)}, "reports": list(REPORTS)}
    handler.send_json(200, payload)


def report(handler):
    with LOCK:
        REPORTS.append(handler.data)
    print("REPORT " + json.dumps(handler.data, ensure_ascii=False), flush=True)
    handler.send_json(200, {"ok": True})
