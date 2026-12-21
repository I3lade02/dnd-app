#!/usr/bin/env python3
# web_check.py – ověření webového buildu v headless Chrome (samostatný dočasný profil) přes DevTools protokol.
# Načte stránku, počká, uloží screenshoty a vypíše zprávy z konzole (chyby Godotu).
# Jen standardní knihovna. Použití:
#   python3 tools/web_check.py "http://localhost:8060/?dev=dm" /tmp/out 45
#   Volba --check-map-cache za časem provede druhé načtení stejného souboje či průzkumu v témže profilu.
import base64, json, os, socket, struct, subprocess, sys, tempfile, time, urllib.request

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


class WS:
    def __init__(self, url):
        assert url.startswith("ws://")
        hostport, path = url[5:].split("/", 1)
        host, port = hostport.split(":")
        self.s = socket.create_connection((host, int(port)))
        key = base64.b64encode(os.urandom(16)).decode()
        req = (f"GET /{path} HTTP/1.1\r\nHost: {hostport}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
               f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n")
        self.s.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.s.recv(4096)
        self.rest = buf.split(b"\r\n\r\n", 1)[1]
        self.n = 0

    def send(self, obj):
        data = json.dumps(obj).encode()
        hdr = bytearray([0x81])
        ln = len(data)
        if ln < 126:
            hdr.append(0x80 | ln)
        elif ln < 65536:
            hdr.append(0x80 | 126); hdr += struct.pack(">H", ln)
        else:
            hdr.append(0x80 | 127); hdr += struct.pack(">Q", ln)
        mask = os.urandom(4)
        hdr += mask
        self.s.sendall(bytes(hdr) + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def _read(self, n):
        while len(self.rest) < n:
            chunk = self.s.recv(1 << 20)
            if not chunk:
                raise EOFError
            self.rest += chunk
        out, self.rest = self.rest[:n], self.rest[n:]
        return out

    def recv(self):
        msg = b""
        while True:
            b1, b2 = self._read(2)
            ln = b2 & 0x7F
            if ln == 126:
                ln = struct.unpack(">H", self._read(2))[0]
            elif ln == 127:
                ln = struct.unpack(">Q", self._read(8))[0]
            msg += self._read(ln)
            if b1 & 0x80:
                return json.loads(msg.decode("utf-8", "replace"))

    def call(self, method, params=None, log=None, timeout=60):
        self.n += 1
        mid = self.n
        self.send({"id": mid, "method": method, "params": params or {}})
        self.s.settimeout(timeout)
        while True:
            m = self.recv()
            if m.get("id") == mid:
                return m.get("result", {})
            if log is not None:
                log(m)


def main():
    url = sys.argv[1]
    out = sys.argv[2]
    wait = float(sys.argv[3]) if len(sys.argv) > 3 else 40
    check_cache = "--check-map-cache" in sys.argv[4:]
    os.makedirs(out, exist_ok=True)
    prof = tempfile.mkdtemp(prefix="chrome_prof_")
    port = 9333
    proc = subprocess.Popen([CHROME, "--headless=new", f"--user-data-dir={prof}", "--no-first-run", "--disable-extensions",
                             "--enable-unsafe-swiftshader", "--window-size=1600,900", f"--remote-debugging-port={port}",
                             "about:blank"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(50):
            try:
                tabs = json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json/list"))
                if tabs:
                    break
            except Exception:
                time.sleep(0.2)
        page = [t for t in tabs if t.get("type") == "page"][0]
        ws = WS(page["webSocketDebuggerUrl"])
        logs = []
        messages = []

        def log(m):
            if m.get("method") == "Runtime.consoleAPICalled":
                args = m["params"].get("args", [])
                logs.append(m["params"].get("type", "") + ": " + " ".join(str(a.get("value", a.get("description", ""))) for a in args))
            elif m.get("method") in ("Network.webSocketFrameSent", "Network.webSocketFrameReceived"):
                frame = m["params"]["response"]
                if frame.get("opcode") == 1:
                    messages.append(json.loads(frame["payloadData"]).get("t"))
            elif m.get("method") == "Runtime.exceptionThrown":
                logs.append("EXCEPTION: " + json.dumps(m["params"].get("exceptionDetails", {}))[:400])

        ws.call("Runtime.enable", log=log)
        ws.call("Page.enable", log=log)
        if check_cache:
            ws.call("Network.enable", log=log)
        ws.call("Emulation.setDeviceMetricsOverride", {"width": 1600, "height": 900, "deviceScaleFactor": 1, "mobile": False}, log=log)
        ws.call("Page.navigate", {"url": url}, log=log)
        for attempt in range(2 if check_cache else 1):
            if attempt:
                messages.clear()
                ws.call("Page.reload", log=log)
            prefix = "web_reload" if attempt else "web"
            t0 = time.monotonic()
            for shot in range(1, 4):
                deadline = t0 + shot * wait / 3
                while time.monotonic() < deadline:
                    ws.s.settimeout(1.0)
                    try:
                        log(ws.recv())
                    except (socket.timeout, TimeoutError):
                        pass
                r = ws.call("Page.captureScreenshot", {"format": "png"}, log=log)
                data = base64.b64decode(r["data"])
                with open(os.path.join(out, f"{prefix}_{shot}.png"), "wb") as file:
                    file.write(data)
            with open(os.path.join(out, f"{prefix}_final.png"), "wb") as file:
                file.write(data)
            if check_cache:
                print(f"{prefix}  campaign.snapshot={messages.count('campaign.snapshot')}  "
                      f"asset.get={messages.count('asset.get')}  asset.done={messages.count('asset.done')}")
                if "campaign.snapshot" not in messages or (not attempt and "asset.done" not in messages) or (
                        attempt and "asset.get" in messages):
                    print("\n".join(logs[-20:]))
                    raise SystemExit("Kontrola opakovaného načtení mapy selhala.")
        print("\n".join(logs[-60:]))
        if any("SCRIPT ERROR" in line or line.startswith("EXCEPTION:") for line in logs):
            raise SystemExit("Webový klient ohlásil chybu skriptu.")
    finally:
        proc.terminate()
        proc.wait(timeout=10)


if __name__ == "__main__":
    main()
