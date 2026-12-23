#!/usr/bin/env bash
# --serve deve pubblicare solo il report HTML corrente, porta validata.
set -u
cd "$(dirname "$0")/.." || exit 1
SCRIPT="./vm-healthcheck.sh"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  ok   - $1"; }
ko() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
if ! command -v python3 >/dev/null 2>&1; then
    echo "  SALTATO - serve python3"
    echo "test-serve: 0 superati, 0 falliti (saltato)"
    exit 0
fi
for porta in 0 65536 abc; do
    timeout 5 bash "$SCRIPT" --serve "$porta" >/dev/null 2>"${TMPDIR:-/tmp}/hc-serve-err.txt"; code=$?
    if [ "$code" -eq 3 ] && grep -q "porta --serve non valida" "${TMPDIR:-/tmp}/hc-serve-err.txt"; then
        ok "--serve $porta -> exit 3"
    else
        ko "--serve $porta -> exit $code (atteso 3)"
    fi
done
TMP="$(mktemp -d)"; SRV=""
cleanup() { [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT
PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
timeout 60 bash "$SCRIPT" --no-net -q -o "$TMP/report" --serve "$PORT" >/dev/null 2>&1 &
SRV=$!
python3 - "$PORT" <<'PY'
import sys, time, urllib.request, urllib.error
port = sys.argv[1]
def get(path):
    try:
        with urllib.request.urlopen("http://127.0.0.1:%s%s" % (port, path), timeout=3) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, ""
    except Exception:
        return 0, ""
for _ in range(50):
    code, body = get("/")
    if code == 200:
        break
    time.sleep(0.2)
checks = [
    ("report su /", code == 200 and "Stato generale" in body),
    ("report su /index.html", get("/index.html")[0] == 200),
    ("JSON non pubblicato", get("/index.json")[0] == 404),
    ("cartella non elencata", get("/report/")[0] == 404),
    ("path traversal negato", get("/../vm-healthcheck.sh")[0] == 404),
]
for name, passed in checks:
    print(("  ok   - " if passed else "  FAIL - ") + name)
sys.exit(0 if all(p for _, p in checks) else 1)
PY
if [ $? -eq 0 ]; then PASS=$((PASS+5)); else FAIL=$((FAIL+1)); fi
echo "test-serve: $PASS superati, $FAIL falliti"
[ "$FAIL" -eq 0 ]
