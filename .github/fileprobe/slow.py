import gzip, http.server, random, sys, threading, time, urllib.parse

SIZE = 4404019
random.seed(7)
words = ["<p>", "море", "гора", "январь", "дождь", "ветер", "</p>", "карта", "степь", "снег"]
text = []
length = 0
while length < SIZE:
    piece = (random.choice(words) + str(random.randrange(10 ** 6)) + " ").encode()
    text.append(piece)
    length += len(piece)
BODY = b"".join(text)[:SIZE]
PACKED = gzip.compress(BODY, 6)
sent = {}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        kind = url.path.strip("/")
        query = dict(urllib.parse.parse_qsl(url.query))
        if kind == "sent":
            data = str(sent.get(query.get("id"), -1)).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        seconds = float(query.get("seconds", "5"))
        ident = query.get("id", kind)
        packed = kind.startswith("gzip")
        body = PACKED if packed else BODY
        chunked = kind in ("chunked", "gzipchunked")
        sent[ident] = 0
        time.sleep(float(query.get("wait", "0.7")))
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        if packed:
            self.send_header("Content-Encoding", "gzip")
        if chunked:
            self.send_header("Transfer-Encoding", "chunked")
        else:
            self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        steps = max(1, int(seconds / 0.1))
        size = -(-len(body) // steps)
        try:
            for start in range(0, len(body), size):
                piece = body[start:start + size]
                if chunked:
                    self.wfile.write(b"%x\r\n" % len(piece) + piece + b"\r\n")
                else:
                    self.wfile.write(piece)
                self.wfile.flush()
                sent[ident] += len(piece)
                time.sleep(0.1)
            if chunked:
                self.wfile.write(b"0\r\n\r\n")
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True


print("body", len(BODY), "packed", len(PACKED), flush=True)
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
