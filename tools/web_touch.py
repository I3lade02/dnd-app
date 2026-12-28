#!/usr/bin/env python3
# web_touch.py – webový build na „telefonu“ (headless Chrome, 412×892, dotyk přes DevTools): hráč si klepnutím vezme
# postavu, počká na souboj, posune mapu prstem a přiblíží ji dvěma. Kontroluje, že se obraz mapy opravdu změnil.
# Server --dev, serve_web.sh a DM (tools/ui_bot.gd --role=dm) musí běžet zvlášť; DM spusť, až skript vypíše READY.
#   python3 tools/web_touch.py "http://localhost:8060/?dev=hrac1" /tmp/out
import base64, json, os, socket, subprocess, sys, tempfile, time, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from web_check import CHROME, WS

W, H = 412, 892


def main():
    url, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    port = 9334
    prof = tempfile.mkdtemp(prefix="chrome_prof_")
    proc = subprocess.Popen([CHROME, "--headless=new", f"--user-data-dir={prof}", "--no-first-run", "--disable-extensions",
                             "--enable-unsafe-swiftshader", f"--window-size={W},{H}", f"--remote-debugging-port={port}",
                             "about:blank"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    logs, sent = [], []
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
                        sent.append(json.loads(fr["payloadData"]).get("t"))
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
                if until and until in sent:
                    return True
            return False

        def shot(name):
            data = base64.b64decode(ws.call("Page.captureScreenshot", {"format": "png"}, log=log)["data"])
            with open(os.path.join(out, name + ".png"), "wb") as f:
                f.write(data)
            return data

        def touch(kind, pts):
            ws.call("Input.dispatchTouchEvent", {"type": kind, "touchPoints": [
                {"x": x, "y": y, "id": i} for i, (x, y) in enumerate(pts)]}, log=log)
            wait(0.05)

        for m in ("Runtime.enable", "Page.enable", "Network.enable"):
            ws.call(m, log=log)
        ws.call("Emulation.setDeviceMetricsOverride", {"width": W, "height": H, "deviceScaleFactor": 2, "mobile": True}, log=log)
        ws.call("Emulation.setTouchEmulationEnabled", {"enabled": True, "maxTouchPoints": 5}, log=log)
        ws.call("Page.navigate", {"url": url}, log=log)
        wait(60, "campaign.snapshot")
        wait(6)
        shot("1_lobby")
        touch("touchStart", [(141, 815)])
        touch("touchEnd", [])
        print("vzetí postavy klepnutím:", "ok" if wait(5, "char.claim") else "CHYBA", flush=True)
        print("READY", flush=True)
        wait(60, "combat.started")
        wait(12)
        a = shot("2_combat")
        touch("touchStart", [(200, 300)])
        for k in range(1, 9):
            touch("touchMove", [(200 - 12 * k, 300 + 6 * k)])
        touch("touchEnd", [])
        wait(1)
        b = shot("3_pan")
        touch("touchStart", [(170, 300), (240, 300)])
        for k in range(1, 9):
            touch("touchMove", [(170 - 9 * k, 300), (240 + 9 * k, 300)])
        touch("touchEnd", [])
        wait(1)
        c = shot("4_pinch")
        print("posun změnil obraz:", "ok" if a != b else "CHYBA")
        print("přiblížení změnilo obraz:", "ok" if b != c else "CHYBA")
        bad = [x for x in logs if "SCRIPT ERROR" in x or x.startswith("EXCEPTION:")]
        print("chyby skriptů:", len(bad), *bad[:3])
    finally:
        proc.terminate()
        proc.wait(timeout=10)


if __name__ == "__main__":
    main()
