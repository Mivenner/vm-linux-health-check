#!/usr/bin/env bash
# Test di regressione sul parsing delle opzioni di vm-healthcheck.sh.
# Regressione coperta: un'opzione con valore in ultima posizione (es. "-o")
# bloccava il parsing all'infinito invece di dare errore.
set -u
cd "$(dirname "$0")/.." || exit 1
SCRIPT="./vm-healthcheck.sh"
PASS=0; FAIL=0

ok()   { PASS=$((PASS+1)); echo "  ok   - $1"; }
ko()   { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

# esegui con limite di tempo: se il parsing si blocca, timeout restituisce 124
run() { timeout 5 bash "$SCRIPT" "$@" > /tmp/hc-test-out.txt 2> /tmp/hc-test-err.txt; echo $?; }

echo "Opzioni con valore senza argomento (devono terminare subito con errore 3):"
for opt in -o --out -c --cliente -t --tecnico --cert --bind; do
    code="$(run "$opt")"
    if [ "$code" -eq 3 ] && grep -q "richiede un valore" /tmp/hc-test-err.txt; then
        ok "$opt senza argomento -> exit 3 con messaggio chiaro"
    else
        ko "$opt senza argomento -> exit $code (atteso 3; 124 = blocco)"
    fi
done

echo "Opzione con valore seguita da un'altra opzione:"
code="$(run -o --no-net)"
if [ "$code" -eq 3 ] && grep -q "richiede un valore" /tmp/hc-test-err.txt; then
    ok "-o --no-net -> exit 3"
else
    ko "-o --no-net -> exit $code (atteso 3)"
fi

echo "Opzioni valide:"
code="$(run -o /tmp/hc-test-report -c "Cliente di prova" --version)"
ver="$(grep -m1 '^VERSION=' "$SCRIPT" | cut -d'"' -f2)"
if [ "$code" -eq 0 ] && grep -qx "$ver" /tmp/hc-test-out.txt; then
    ok "-o DIR -c NOME --version -> exit 0, versione $ver"
else
    ko "-o DIR -c NOME --version -> exit $code, output: $(cat /tmp/hc-test-out.txt)"
fi

code="$(run --help)"
if [ "$code" -eq 0 ] && grep -q -- "--no-color" /tmp/hc-test-out.txt && grep -q -- "--version" /tmp/hc-test-out.txt; then
    ok "--help -> exit 0 e documenta --no-color e --version"
else
    ko "--help -> exit $code"
fi

code="$(run --opzione-inesistente)"
if [ "$code" -eq 3 ] && grep -q "Opzione sconosciuta" /tmp/hc-test-err.txt; then
    ok "opzione sconosciuta -> exit 3"
else
    ko "opzione sconosciuta -> exit $code (atteso 3)"
fi

echo "test-opzioni: $PASS superati, $FAIL falliti"
[ "$FAIL" -eq 0 ]
