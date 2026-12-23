#!/usr/bin/env bash
# Esegue tutti i test di regressione in tests/. Usato anche dalla CI.
set -u
cd "$(dirname "$0")/.." || exit 1

bash -n vm-healthcheck.sh || { echo "Sintassi vm-healthcheck.sh: ERRORE"; exit 1; }
echo "Sintassi vm-healthcheck.sh: ok"

FAIL=0
for t in tests/test-*.sh; do
    echo "== $t =="
    bash "$t" || FAIL=1
done

if [ "$FAIL" -eq 0 ]; then echo "Tutti i test superati."; else echo "Alcuni test sono falliti."; fi
exit "$FAIL"
