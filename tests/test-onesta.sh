#!/usr/bin/env bash
# Un comando di controllo che fallisce deve dare N/D, non un falso "0 problemi".
set -u
cd "$(dirname "$0")/.." || exit 1
SCRIPT="./vm-healthcheck.sh"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  ok   - $1"; }
ko() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }
if ! command -v python3 >/dev/null 2>&1; then
    echo "  SALTATO - serve python3 per leggere il JSON"
    echo "test-onesta: 0 superati, 0 falliti (saltato)"
    exit 0
fi
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
for cmd in apt-get ss df; do
    printf '#!/usr/bin/env bash\nexit 42\n' > "$TMP/bin/$cmd"
    chmod +x "$TMP/bin/$cmd"
done
voce() { # titolo
    PATH="$TMP/bin:$PATH" timeout 120 bash "$SCRIPT" --json --no-net 2>/dev/null | python3 -c '
import json, sys
try: d = json.load(sys.stdin)
except Exception: print("JSON-NON-VALIDO"); sys.exit(0)
for r in d["risultati"]:
    if r["titolo"] == sys.argv[1]:
        print(r["stato"] + "|" + r["messaggio"]); break
else: print("ASSENTE")
' "$1"
}
for titolo in "Aggiornamenti in attesa" "Porte in ascolto verso la rete" "Spazio su disco"; do
    v="$(voce "$titolo")"
    case "$v" in NA\|*) ok "$titolo con comando fallito -> N/D ($v)" ;; *) ko "$titolo -> $v (atteso NA)" ;; esac
done
echo "test-onesta: $PASS superati, $FAIL falliti"
[ "$FAIL" -eq 0 ]
