# Changelog

Tutte le modifiche rilevanti di VM Linux Health Check, dalla più recente.

## 1.0.3 — 2026-12-08

### Correzioni

- Un'opzione con valore senza argomento (`-o`, `-c`, `-t`, `--cert`, `--bind` in ultima posizione) non blocca più lo script all'infinito: ora produce un errore chiaro su stderr con codice di uscita 3. Lo stesso vale se al posto del valore c'è un'altra opzione.
- In una rete senza Internet, se la risoluzione dei nomi locali funziona ma il nome esterno non risolve, il controllo DNS segnala un avviso ("Internet non raggiungibile o DNS esterno non risponde") invece di un critico. Il critico resta solo quando non si risolve nemmeno un nome locale. Senza `getent` la voce è "non disponibile".
- Se la data di scadenza di un certificato non è interpretabile (es. Alpine minimale senza coreutils), la voce è "non verificabile" invece di un falso critico a 0 giorni. Aggiunto un ripiego con data ISO, accettato anche dalla `date` di BusyBox.

### Novità

- Test di regressione in `tests/` (opzioni, DNS, certificati), eseguiti anche dalla CI.
- Licenza MIT esplicita (file `LICENSE`), `.gitignore` per i report generati, documentazione delle opzioni `--no-color`, `--help`, `--version` e della sovrascrittura di `index.html` nella cartella di output.

## 1.0.2

- Controllo SSH corretto con OpenSSH 10.

## 1.0.1

- Conteggio degli aggiornamenti di sicurezza su dnf corretto; CI estesa a openSUSE.

## 1.0.0

- Prima versione: diagnostica di sistema, risorse, dischi, servizi, aggiornamenti, sicurezza, rete e certificati con report HTML/JSON a semaforo.
