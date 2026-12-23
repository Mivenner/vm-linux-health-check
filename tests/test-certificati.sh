#!/usr/bin/env bash
# Test di regressione sul controllo certificati senza date GNU.
# Regressione coperta: se il parsing della data di scadenza falliva (es.
# Alpine minimale senza coreutils), il certificato risultava a 0 giorni,
# cioe' un falso critico. Ora deve risultare "non verificabile" (N/D).
set -u
cd "$(dirname "$0")/.." || exit 1
SCRIPT="./vm-healthcheck.sh"
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  ok   - $1"; }
ko() { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

if ! command -v openssl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
    echo "  SALTATO - servono openssl e python3"
    echo "test-certificati: 0 superati, 0 falliti (saltato)"
    exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
REAL_DATE="$(command -v date)"

# certificati di prova: uno valido a lungo, uno in scadenza
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=prova.local" \
    -keyout "$TMP/k1.pem" -out "$TMP/cert-lungo.pem" >/dev/null 2>&1 || { echo "  FAIL - generazione certificato di prova"; exit 1; }
openssl req -x509 -newkey rsa:2048 -nodes -days 5 -subj "/CN=prova.local" \
    -keyout "$TMP/k2.pem" -out "$TMP/cert-breve.pem" >/dev/null 2>&1 || { echo "  FAIL - generazione certificato di prova"; exit 1; }

# date simulata "senza GNU": rifiuta ogni -d che non sia @epoch
mkdir -p "$TMP/bin-nognu"
cat > "$TMP/bin-nognu/date" <<EOF
#!/usr/bin/env bash
prev=""
for a in "\$@"; do
    if [ "\$prev" = "-d" ]; then case "\$a" in @*) ;; *) exit 1 ;; esac; fi
    prev="\$a"
done
exec "$REAL_DATE" "\$@"
EOF
# date simulata "BusyBox": rifiuta il formato openssl col mese a lettere,
# accetta le date ISO (il ripiego dello script deve bastare)
mkdir -p "$TMP/bin-busybox"
cat > "$TMP/bin-busybox/date" <<EOF
#!/usr/bin/env bash
prev=""
for a in "\$@"; do
    if [ "\$prev" = "-d" ]; then case "\$a" in Jan*|Feb*|Mar*|Apr*|May*|Jun*|Jul*|Aug*|Sep*|Oct*|Nov*|Dec*) exit 1 ;; esac; fi
    prev="\$a"
done
exec "$REAL_DATE" "\$@"
EOF
chmod +x "$TMP/bin-nognu/date" "$TMP/bin-busybox/date"

# stampa "STATO|MESSAGGIO" della voce del certificato indicato
cert_voce() { # bin-dir cert-file
    PATH="$1:$PATH" timeout 120 bash "$SCRIPT" --json --no-net --cert "$2" 2>/dev/null | python3 -c '
import json, sys
nome = sys.argv[1]
try: d = json.load(sys.stdin)
except Exception: print("JSON-NON-VALIDO"); sys.exit(0)
for r in d["risultati"]:
    if r["categoria"] == "Certificati" and r["titolo"].endswith("/" + nome):
        print(r["stato"] + "|" + r["messaggio"]); break
else:
    print("ASSENTE")
' "$(basename "$2")"
}

echo "Certificato valido 365 giorni, date GNU:"
v="$(cert_voce "$TMP" "$TMP/cert-lungo.pem")"
case "$v" in OK\|*) ok "valido -> OK ($v)" ;; *) ko "valido -> $v (atteso OK)" ;; esac

echo "Certificato in scadenza tra 5 giorni, date GNU:"
v="$(cert_voce "$TMP" "$TMP/cert-breve.pem")"
case "$v" in CRIT\|*) ok "in scadenza -> CRIT ($v)" ;; *) ko "in scadenza -> $v (atteso CRIT)" ;; esac

echo "Certificato valido, date senza sintassi GNU (simulazione Alpine minimale):"
v="$(cert_voce "$TMP/bin-nognu" "$TMP/cert-lungo.pem")"
case "$v" in
    NA\|*"non verificabile"*) ok "parsing impossibile -> N/D non verificabile, non critico ($v)" ;;
    *) ko "parsing impossibile -> $v (atteso NA 'non verificabile')" ;;
esac

echo "Certificato valido, date tipo BusyBox (niente formato openssl, si' ISO):"
v="$(cert_voce "$TMP/bin-busybox" "$TMP/cert-lungo.pem")"
case "$v" in OK\|*) ok "ripiego ISO -> OK ($v)" ;; *) ko "ripiego ISO -> $v (atteso OK)" ;; esac

echo "test-certificati: $PASS superati, $FAIL falliti"
[ "$FAIL" -eq 0 ]
