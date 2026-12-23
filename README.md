<p align="center"><img src="logo.png" width="96" alt="vm technology"></p>
<h1 align="center">VM Linux Health Check</h1>
<p align="center">Lo stato di un server o di un PC Linux in pochi secondi, con report HTML a semaforo. Un solo script, nessuna installazione, sola lettura.</p>
<p align="center"><small>Versione 1.0.3</small></p>

---

## Uso rapido

```bash
curl -fsSLO https://github.com/Mivenner/vm-linux-health-check/releases/download/v1.0.3/vm-healthcheck.sh
curl -fsSLO https://github.com/Mivenner/vm-linux-health-check/releases/download/v1.0.3/vm-healthcheck.sh.sha256
sha256sum -c vm-healthcheck.sh.sha256
chmod +x vm-healthcheck.sh
sudo ./vm-healthcheck.sh
```

Il risultato compare a schermo e viene salvato in `./healthcheck/` come HTML e JSON. Senza `sudo` funziona lo stesso, ma alcuni controlli risultano "non disponibili".

Nella cartella di output trovi `healthcheck_<computer>_<data>.html` e `.json` per ogni esecuzione, più un `index.html` che viene **sovrascritto a ogni esecuzione** con l'ultimo report (è la copia servita da `--serve`): se ti serve lo storico, tieni i file con la data nel nome.

Per vederlo dal browser:

```bash
sudo ./vm-healthcheck.sh --serve          # http://127.0.0.1:8080, solo da questa macchina
sudo ./vm-healthcheck.sh --serve 9000 --bind 0.0.0.0   # visibile in rete: pubblica solo il report HTML corrente
```

## Cosa controlla

| Area | Controlli |
|---|---|
| Sistema | distribuzione, kernel, virtualizzazione, tempo dall'ultimo riavvio, riavvio richiesto, sincronizzazione orario |
| Risorse | carico rispetto ai core, RAM, swap, processi terminati per memoria |
| Dischi | spazio e inode per file system, file system finiti in sola lettura, RAID mdadm, ZFS, Btrfs, SMART |
| Servizi | unità systemd fallite, stato generale, errori nel log dall'ultimo avvio |
| Aggiornamenti | pacchetti in attesa e di sicurezza, aggiornamenti automatici |
| Sicurezza | SSH (root e password), tentativi di accesso falliti, firewall, SELinux/AppArmor, account con UID 0 o senza password |
| Rete | indirizzi, gateway, DNS, porte in ascolto verso la rete |
| Certificati | scadenza dei certificati Let's Encrypt e di quelli indicati con `--cert` |

Ogni voce ha uno stato (OK, attenzione, critico, info, non disponibile) e, quando serve, l'azione consigliata.

## Distribuzioni

Debian, Ubuntu, RHEL/Rocky/AlmaLinux, Fedora, openSUSE, Arch, Alpine. Servono solo `bash` 4 o successivo e gli strumenti di base; `smartctl`, `openssl` e `python3` (per `--serve`) vengono usati se presenti. Per il controllo della scadenza dei certificati è consigliata la `date` GNU (pacchetto coreutils): senza, la scadenza viene segnalata come "non verificabile" invece di dare un falso critico.

## Opzioni

```
-o, --out DIR        cartella del report (default ./healthcheck)
-c, --cliente NOME   cliente o sede
-t, --tecnico NOME   tecnico
    --cert FILE      certificato aggiuntivo da controllare (ripetibile)
    --no-net         salta i controlli che richiedono rete
    --json           solo JSON su stdout
-q, --quiet          nessun output, solo file e codice di uscita
    --serve [PORTA]  pubblica il report via web
    --bind INDIRIZZO indirizzo di ascolto per --serve
    --no-color       output senza colori (utile in log e automazione)
-h, --help           aiuto con l'elenco completo delle opzioni
    --version        stampa la versione ed esce
```

Le opzioni con valore (`-o`, `-c`, `-t`, `--cert`, `--bind`) richiedono il valore: se manca, lo script termina subito con un errore e codice di uscita `3`.

## Automazione

Il codice di uscita è `0` verde, `1` giallo, `2` rosso, `3` errore. Esempio con cron, ogni mattina alle 7 (cartella privata, mai la document root di un server web: il report contiene dettagli sul sistema):

```
0 7 * * * /usr/local/bin/vm-healthcheck.sh -q -o /var/lib/vm-healthcheck || logger -t healthcheck "stato non verde"
```

## Limiti

- Non sostituisce un audit di sicurezza: per quello c'è [Lynis](https://cisofy.com/lynis/). Questo strumento guarda la salute generale del sistema.
- Non modifica nulla e non corregge i problemi: li segnala.
- In un container alcuni controlli (SMART, firewall, systemd) non hanno senso e vengono saltati.
- In una rete senza Internet il controllo DNS segnala un avviso, non un critico, se la risoluzione dei nomi locali funziona; con `--no-net` i controlli di rete vengono saltati del tutto.

## Licenza

VM Linux Health Check è distribuito con licenza MIT: vedi il file [LICENSE](LICENSE).

## Release

La versione corrente è la **1.0.3**: [Release v1.0.3](https://github.com/Mivenner/vm-linux-health-check/releases/tag/v1.0.3), con script e SHA256 verificabile. Le modifiche di ogni versione sono in [CHANGELOG.md](CHANGELOG.md); le note pronte per la release GitHub sono in [RELEASE-NOTES.md](RELEASE-NOTES.md). Per aggiornare basta sostituire `vm-healthcheck.sh` con la nuova versione: opzioni e formato del report restano gli stessi.

Altri strumenti vm technology: [Migration Suite](https://github.com/Mivenner/vm-migration-suite) · [Health Check per Windows](https://github.com/Mivenner/vm-health-check) · [Setup Suite](https://github.com/Mivenner/vm-setup-suite) · [Printer Manager](https://github.com/Mivenner/vm-printer-manager)
