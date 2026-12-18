#!/usr/bin/env bash
# serve_web.sh – lokální webový server pro build/web na portu 8060 (správný MIME typ pro .wasm).
# Stránka na portu 8060 se sama připojí k ws://<stejný host>:9080 (server spusť run_server.sh nebo run_local.sh).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/build/web"
PORT="${WEB_PORT:-8060}"
if [[ ! -f "$DIR/index.html" ]]; then
  echo "Chybí $DIR/index.html – nejdřív spusť scripts/export_web.sh"; exit 1
fi
LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || true)"
echo "Web: http://localhost:$PORT"
[[ -n "$LAN_IP" ]] && echo "V síti (LAN): http://$LAN_IP:$PORT   (server musí běžet na portu 9080)"
cd "$DIR"
exec python3 -c "
import http.server, socketserver
class H(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, '.wasm': 'application/wasm', '.js': 'application/javascript', '.pck': 'application/octet-stream'}
    def end_headers(self):
        self.send_header('Cache-Control', 'no-cache')
        super().end_headers()
socketserver.ThreadingTCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(('0.0.0.0', $PORT), H) as s:
    s.serve_forever()
"
