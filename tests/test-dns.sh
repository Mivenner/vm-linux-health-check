#!/usr/bin/env bash
# Test di regressione sul controllo DNS in reti senza Internet.
# Regressione coperta: se il nome esterno non risolveva ma la risoluzione
# locale funzionava, il report segnalava un falso critico.
set -u
cd "$(dirname "$0")/.." || exit 1
SCRIPT="./vm-healthcheck.sh"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  ok   - $1"; }
ko() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

if ! command -v python3 >/dev/null 2>&1; then
    echo "  SALTATO - serve python3 per leggere il JSON"
    echo "test-dns: 0 superati, 0 falliti (saltato)"
    exit 0
fi

REAL_GETENT="$(command -v getent)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"

# getent finto: il comportamento dipende da FAKE_DNS (esterno|locale|niente).
# Le altre chiamate (es. "getent group") vanno al getent vero.
cat > "$TMP/bin/getent" <<EOF
#!/usr/bin/env bash
if [ "\$1" != "hosts" ]; then exec "$REAL_GETENT" "\$@"; fi
case "\${FAKE_DNS:-}" in
    esterno) echo "151.101.2.132 \$2"; exit 0 ;;
    locale)  case "\$2" in debian.org) exit 2 ;; *) echo "127.0.0.1 \$2"; exit 0 ;; esac ;;
    *)       exit 2 ;;
esac
EOF
chmod +x "$TMP/bin/getent"

# stampa "STATO|MESSAGGIO" della voce DNS, o "ASSENTE"
dns_voce() {
    local modo="$1"; shift
    FAKE_DNS="$modo" PATH="$TMP/bin:$PATH" timeout 120 bash "$SCRIPT" --json "$@" 2>/dev/null | python3 -c '
import json, sys
try: d = json.load(sys.stdin)
except Exception: print("JSON-NON-VALIDO"); sys.exit(0)
for r in d["risultati"]:
    if r["titolo"] == "Risoluzione DNS":
        print(r["stato"] + "|" + r["messaggio"]); break
else:
    print("ASSENTE")
'
}

echo "DNS con nome esterno risolvibile:"
v="$(dns_voce esterno)"
case "$v" in OK\|*) ok "esterno risolve -> OK ($v)" ;; *) ko "esterno risolve -> $v (atteso OK)" ;; esac

echo "DNS senza Internet ma con risoluzione locale funzionante:"
v="$(dns_voce locale)"
case "$v" in
    WARN\|*"Internet non raggiungibile"*) ok "solo locale risolve -> WARN, non critico ($v)" ;;
    *) ko "solo locale risolve -> $v (atteso WARN 'Internet non raggiungibile...')" ;;
esac

echo "DNS completamente guasto:"
v="$(dns_voce niente)"
case "$v" in CRIT\|*) ok "nulla risolve -> CRIT ($v)" ;; *) ko "nulla risolve -> $v (atteso CRIT)" ;; esac

echo "Con --no-net il controllo DNS non deve comparire:"
v="$(dns_voce niente --no-net)"
if [ "$v" = "ASSENTE" ]; then ok "--no-net -> nessuna voce DNS"; else ko "--no-net -> $v (atteso ASSENTE)"; fi

echo "test-dns: $PASS superati, $FAIL falliti"
[ "$FAIL" -eq 0 ]
