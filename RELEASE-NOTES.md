# VM Linux Health Check 1.0.3

Release di correzione: niente nuovi controlli, ma tre falsi allarmi e un blocco in meno. Consigliato l'aggiornamento a chi usa la 1.0.2 in automazione (cron, monitoraggio).

## Correzioni

- **Blocco sulle opzioni senza valore.** `./vm-healthcheck.sh -o` (o `-c`, `-t`, `--cert`, `--bind` come ultimo argomento) restava appeso all'infinito. Ora termina subito con un errore chiaro e codice di uscita 3.
- **Falso critico DNS senza Internet.** In una LAN senza uscita Internet il controllo DNS segnava rosso anche con risoluzione locale funzionante. Ora è un avviso ("Internet non raggiungibile o DNS esterno non risponde"); il critico resta solo se non si risolve nemmeno un nome locale. Per saltare del tutto i controlli di rete resta `--no-net`.
- **Falso critico certificati senza coreutils.** Su Alpine minimale senza `date` GNU la scadenza risultava a 0 giorni (critico). Ora la voce è "non verificabile", con un ripiego che gestisce anche la `date` di BusyBox. Per il controllo completo è consigliato coreutils.

## Altro

- Licenza MIT esplicita, test di regressione in `tests/` eseguiti in CI, documentazione completata (opzioni `--no-color`, `--help`, `--version`; `index.html` nella cartella di output viene sovrascritto a ogni esecuzione).
- **Niente falsi verdi da comandi falliti**: se `systemctl`, `journalctl`, `df`, `ss` o il gestore pacchetti restituiscono errore, la voce è N/D dichiarata, non "0 problemi".
- **`--serve` pubblica solo il report HTML corrente**: niente elenco della cartella, JSON o report storici; porta validata (1-65535). Esempio cron spostato fuori dalla document root web.

## Aggiornamento

Si aggiorna sostituendo il file: scaricare `vm-healthcheck.sh` e `vm-healthcheck.sh.sha256` dalla release e verificare con `sha256sum -c vm-healthcheck.sh.sha256`. Nessuna configurazione da migrare; opzioni e formato del report (HTML/JSON) sono invariati.

Requisiti invariati: `bash` 4 o successivo; `smartctl`, `openssl` e `python3` (per `--serve`) usati se presenti; coreutils consigliato per il controllo certificati.
