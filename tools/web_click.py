#!/usr/bin/env python3
# web_click.py – projde webový build v headless Chrome podle kroků: klik na souřadnice, čekání, snímek. Hlásí chyby skriptů a odeslané zprávy.
# Server --dev a serve_web.sh musí běžet (viz build/webclick.sh).
#   python3 tools/web_click.py URL výstup 1600x900 "click 57 232" "wait 2" "shot vypravy" "until ok 10" …
import base64, json, os, socket, subprocess, sys, tempfile, time, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from web_check import CHROME, WS


def main():
    url, out, size = sys.argv[1:4]
    w, h = (int(x) for x in size.split("x"))
    os.makedirs(out, exist_ok=True)
    port = 9335
    prof = tempfile.mkdtemp(prefix="chrome_prof_")
    proc = subprocess.Popen([CHROME, "--headless=new", f"--user-data-dir={prof}", "--no-first-run", "--disable-extensions", "--enable-unsafe-swiftshader",
                             f"--window-size={w},{h}", f"--remote-debugging-port={port}", "about:blank"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    logs, seen = [], []
    try:
        tabs = []
        for _ in range(50):
            try:
                tabs = json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json/list"))
                if tabs:
                    break
            except Exception:
                pass
            time.sleep(0.2)
        ws = WS([t for t in tabs if t.get("type") == "page"][0]["webSocketDebuggerUrl"])

        def log(m):
            if m.get("method") == "Runtime.consoleAPICalled":
                logs.append(" ".join(str(a.get("value", a.get("description", ""))) for a in m["params"].get("args", [])))
            elif m.get("method") == "Runtime.exceptionThrown":
                logs.append("EXCEPTION: " + json.dumps(m["params"].get("exceptionDetails", {}))[:400])
            elif m.get("method") in ("Network.webSocketFrameSent", "Network.webSocketFrameReceived"):
                fr = m["params"]["response"]
                if fr.get("opcode") == 1:
                    try:
                        seen.append(json.loads(fr["payloadData"]).get("t"))
                    except ValueError:
                        pass

        def wait(sec, until=None):
            end = time.monotonic() + sec
            while time.monotonic() < end:
                ws.s.settimeout(0.3)
                try:
                    log(ws.recv())
                except (socket.timeout, TimeoutError):
                    pass
                if until and until in seen:
                    return True
            return False

        for m in ("Runtime.enable", "Page.enable", "Network.enable"):
            ws.call(m, log=log)
        ws.call("Emulation.setDeviceMetricsOverride", {"width": w, "height": h, "deviceScaleFactor": 1, "mobile": False}, log=log)
        ws.call("Page.navigate", {"url": url}, log=log)
        print("snímek kampaně:", "ok" if wait(60, "campaign.snapshot") else "CHYBA", flush=True)
        wait(4)
        for step in sys.argv[4:]:
            a = step.split()
            if a[0] == "click":
                x, y = float(a[1]), float(a[2])
                for kind in ("mouseMoved", "mousePressed", "mouseReleased"):
                    ws.call("Input.dispatchMouseEvent", {"type": kind, "x": x, "y": y, "button": "none" if kind == "mouseMoved" else "left", "clickCount": 0 if kind == "mouseMoved" else 1}, log=log)
                    wait(0.08)
            elif a[0] == "wait":
                wait(float(a[1]))
            elif a[0] == "until":
                seen.clear()
                print("zpráva %s:" % a[1], "ok" if wait(float(a[2]), a[1]) else "CHYBA", flush=True)
            elif a[0] == "shot":
                data = base64.b64decode(ws.call("Page.captureScreenshot", {"format": "png"}, log=log)["data"])
                with open(os.path.join(out, a[1] + ".png"), "wb") as f:
                    f.write(data)
        bad = [x for x in logs if "ERROR" in x or x.startswith("EXCEPTION:")]
        print("chyby:", len(bad), *bad[:6], sep="\n  ")
    finally:
        proc.terminate()
        proc.wait(timeout=10)


if __name__ == "__main__":
    main()
