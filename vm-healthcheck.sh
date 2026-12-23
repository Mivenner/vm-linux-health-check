#!/usr/bin/env bash
# VM Linux Health Check - diagnostica rapida di un server/PC Linux con report a semaforo.
# (c) 2026 vm technology. Licenza MIT (vedi LICENSE). Sola lettura: non modifica nulla sul sistema.
# Funziona su Debian/Ubuntu, RHEL/Rocky/Alma/Fedora, openSUSE, Arch, Alpine. Richiede bash >= 4; coreutils (date GNU) e' consigliato per il controllo certificati.
# Uso: sudo ./vm-healthcheck.sh [opzioni]   (vedi --help). Uscita: 0 verde, 1 giallo, 2 rosso, 3 errore.

VERSION="1.0.3"
OUT_DIR=""; CLIENTE=""; TECNICO="${SUDO_USER:-${USER:-}}"; QUIET=0; JSON_ONLY=0; NO_COLOR=0
SERVE=0; SERVE_PORT=8080; SERVE_BIND="127.0.0.1"; NO_NET=0
DISK_WARN=80; DISK_CRIT=90; CERT_WARN_DAYS=30; CERT_CRIT_DAYS=7; EXTRA_CERTS=()

usage() {
cat <<'EOF'
VM Linux Health Check - diagnostica di un sistema Linux con report HTML/JSON a semaforo.

Uso: sudo ./vm-healthcheck.sh [opzioni]

  -o, --out DIR        cartella dove salvare il report (default: ./healthcheck)
  -c, --cliente NOME   cliente o sede da riportare nel report
  -t, --tecnico NOME   tecnico che esegue il controllo
      --cert FILE      certificato aggiuntivo di cui controllare la scadenza (ripetibile)
      --no-net         salta i controlli che richiedono rete (ping, DNS, elenco aggiornamenti online)
      --json           stampa solo il JSON su stdout, senza creare file
  -q, --quiet          nessun output a schermo, solo file e codice di uscita
      --no-color       output senza colori
      --serve [PORTA]  dopo il controllo pubblica il report via web (default porta 8080, solo localhost)
      --bind INDIRIZZO indirizzo di ascolto per --serve (es. 0.0.0.0 per renderlo visibile in rete)
  -h, --help           questo aiuto
      --version        versione

Senza root funziona lo stesso, ma alcuni controlli risultano "non disponibili".
Codice di uscita: 0 = verde, 1 = giallo (avvisi), 2 = rosso (critici), 3 = errore di esecuzione.
EOF
}

# Le opzioni con valore devono averne uno: senza controllo, un'opzione in ultima
# posizione farebbe avanzare il parsing oltre la fine e il ciclo non terminerebbe.
richiede_valore() { # richiede_valore OPZIONE NUMERO_ARGOMENTI_RESTANTI VALORE
    if [ "$2" -lt 2 ] || [[ "${3:-}" == -* ]]; then
        echo "Errore: l'opzione $1 richiede un valore (usa --help)." >&2
        exit 3
    fi
}

while [ $# -gt 0 ]; do
    case "$1" in
        -o|--out) richiede_valore "$1" "$#" "${2:-}"; OUT_DIR="$2"; shift 2 ;;
        -c|--cliente) richiede_valore "$1" "$#" "${2:-}"; CLIENTE="$2"; shift 2 ;;
        -t|--tecnico) richiede_valore "$1" "$#" "${2:-}"; TECNICO="$2"; shift 2 ;;
        --cert) richiede_valore "$1" "$#" "${2:-}"; EXTRA_CERTS+=("$2"); shift 2 ;;
        --no-net) NO_NET=1; shift ;;
        --json) JSON_ONLY=1; QUIET=1; shift ;;
        -q|--quiet) QUIET=1; shift ;;
        --no-color) NO_COLOR=1; shift ;;
        --serve) SERVE=1
            if [ $# -ge 2 ] && [[ "$2" != -* ]]; then
                if [[ "$2" =~ ^[0-9]+$ ]] && [ "$2" -ge 1 ] && [ "$2" -le 65535 ]; then SERVE_PORT="$2"; shift
                else echo "Errore: porta --serve non valida: $2 (serve un numero da 1 a 65535)." >&2; exit 3; fi
            fi
            shift ;;
        --bind) richiede_valore "$1" "$#" "${2:-}"; SERVE_BIND="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        --version) echo "$VERSION"; exit 0 ;;
        *) echo "Opzione sconosciuta: $1 (usa --help)" >&2; exit 3 ;;
    esac
done
if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then echo "Serve bash 4 o successivo." >&2; exit 3; fi
[ -z "$OUT_DIR" ] && OUT_DIR="./healthcheck"
export LC_ALL=C LANG=C
IS_ROOT=0; [ "$(id -u)" -eq 0 ] && IS_ROOT=1
have() { command -v "$1" >/dev/null 2>&1; }
# esegue un comando con limite di tempo se "timeout" esiste
tmo() { local s="$1"; shift; if have timeout; then timeout "$s" "$@"; else "$@"; fi; }

if [ "$NO_COLOR" -eq 0 ] && [ -t 1 ]; then C_OK=$'\e[32m'; C_WARN=$'\e[33m'; C_CRIT=$'\e[31m'; C_INFO=$'\e[36m'; C_NA=$'\e[90m'; C_B=$'\e[1m'; C_0=$'\e[0m'
else C_OK=""; C_WARN=""; C_CRIT=""; C_INFO=""; C_NA=""; C_B=""; C_0=""; fi

# --- risultati -------------------------------------------------------------------------------------
R_CAT=(); R_TIT=(); R_ST=(); R_MSG=(); R_DET=(); R_ACT=()
N_OK=0; N_WARN=0; N_CRIT=0; LAST_CAT=""
# add CATEGORIA TITOLO STATO MESSAGGIO [DETTAGLI] [AZIONE]   STATO = OK|WARN|CRIT|INFO|NA
add() {
    local cat="$1" tit="$2" st="$3" msg="$4" det="${5:-}" act="${6:-}"
    R_CAT+=("$cat"); R_TIT+=("$tit"); R_ST+=("$st"); R_MSG+=("$msg"); R_DET+=("$det"); R_ACT+=("$act")
    case "$st" in OK) N_OK=$((N_OK+1));; WARN) N_WARN=$((N_WARN+1));; CRIT) N_CRIT=$((N_CRIT+1));; esac
    [ "$QUIET" -eq 1 ] && return 0
    if [ "$cat" != "$LAST_CAT" ]; then printf '\n%s== %s ==%s\n' "$C_B" "$cat" "$C_0"; LAST_CAT="$cat"; fi
    local col lab
    case "$st" in OK) col="$C_OK"; lab=" OK ";; WARN) col="$C_WARN"; lab="WARN";; CRIT) col="$C_CRIT"; lab="CRIT";; INFO) col="$C_INFO"; lab="INFO";; *) col="$C_NA"; lab="N/D ";; esac
    printf '  %s[%s]%s %s: %s\n' "$col" "$lab" "$C_0" "$tit" "$msg"
    [ -n "$act" ] && printf '         %s-> %s%s\n' "$C_NA" "$act" "$C_0"
    return 0
}
human() { # byte -> leggibile
    awk -v b="${1:-0}" 'BEGIN{ split("B KB MB GB TB PB",u," "); i=1; while (b>=1024 && i<6) { b/=1024; i++ } if (i==1) printf "%d %s", b, u[i]; else printf "%.1f %s", b, u[i] }'
}
first_lines() { head -n "${1:-10}" | sed 's/[[:space:]]*$//' ; }

# --- rilevamento distribuzione ---------------------------------------------------------------------
OS_ID=""; OS_NAME=""; OS_VER=""; OS_LIKE=""
if [ -r /etc/os-release ]; then
    OS_ID="$(. /etc/os-release 2>/dev/null; echo "${ID:-}")"
    OS_NAME="$(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-${NAME:-}}")"
    OS_VER="$(. /etc/os-release 2>/dev/null; echo "${VERSION_ID:-}")"
    OS_LIKE="$(. /etc/os-release 2>/dev/null; echo "${ID_LIKE:-}")"
fi
PKG=""
if have apt-get; then PKG="apt"; elif have dnf; then PKG="dnf"; elif have yum; then PKG="yum"; elif have zypper; then PKG="zypper"; elif have pacman; then PKG="pacman"; elif have apk; then PKG="apk"; fi
HAS_SYSTEMD=0; [ -d /run/systemd/system ] && have systemctl && HAS_SYSTEMD=1
IN_CONTAINER=0
if [ -f /.dockerenv ] || [ -f /run/.containerenv ] || grep -qaE '(docker|lxc|kubepods|containerd)' /proc/1/cgroup 2>/dev/null; then IN_CONTAINER=1; fi
if have systemd-detect-virt && systemd-detect-virt -c -q 2>/dev/null; then IN_CONTAINER=1; fi

# ===================================================================================================
check_sistema() {
    local c="Sistema" host kern arch virt up_s up_txt
    host="$(hostname 2>/dev/null || cat /proc/sys/kernel/hostname 2>/dev/null)"
    kern="$(uname -r)"; arch="$(uname -m)"
    virt="fisico"; if have systemd-detect-virt; then virt="$(systemd-detect-virt 2>/dev/null)"; [ -z "$virt" ] || [ "$virt" = "none" ] && virt="fisico"; elif [ "$IN_CONTAINER" -eq 1 ]; then virt="container"; fi
    add "$c" "Computer" INFO "$host - $arch - $virt" "Utente: $(id -un) (root: $([ $IS_ROOT -eq 1 ] && echo si || echo no))"
    add "$c" "Distribuzione" INFO "${OS_NAME:-sconosciuta} - kernel $kern - gestore pacchetti: ${PKG:-non rilevato}"
    up_s="$(awk '{print int($1)}' /proc/uptime 2>/dev/null)"; up_s="${up_s:-0}"
    up_txt="$((up_s/86400)) giorni, $(((up_s%86400)/3600)) ore"
    if [ "$up_s" -gt $((180*86400)) ]; then add "$c" "Tempo dall'ultimo riavvio" WARN "$up_txt" "" "Oltre 6 mesi senza riavvio: il kernel in esecuzione e' quasi certamente non aggiornato."
    else add "$c" "Tempo dall'ultimo riavvio" OK "$up_txt"; fi
    # riavvio richiesto
    local rb=0 why=""
    if [ -f /var/run/reboot-required ] || [ -f /run/reboot-required ]; then rb=1; why="$(cat /var/run/reboot-required.pkgs 2>/dev/null | sort -u | first_lines 8 | tr '\n' ' ')"; fi
    if [ "$rb" -eq 0 ] && have needs-restarting; then tmo 20 needs-restarting -r >/dev/null 2>&1; [ $? -eq 1 ] && rb=1; fi
    if [ "$rb" -eq 0 ] && [ "$IN_CONTAINER" -eq 0 ] && [ -d /lib/modules ] && [ ! -d "/lib/modules/$kern" ]; then rb=1; why="kernel in esecuzione ($kern) non piu' installato"; fi
    if [ "$rb" -eq 1 ]; then add "$c" "Riavvio richiesto" WARN "Il sistema richiede un riavvio per completare gli aggiornamenti." "$why" "Pianificare un riavvio."
    else add "$c" "Riavvio richiesto" OK "Nessun riavvio in sospeso."; fi
    # orologio
    if have timedatectl && [ "$HAS_SYSTEMD" -eq 1 ]; then
        local sync; sync="$(timedatectl show -p NTPSynchronized --value 2>/dev/null)"
        if [ "$sync" = "yes" ]; then add "$c" "Sincronizzazione orario" OK "Orologio sincronizzato (NTP)."
        elif [ "$sync" = "no" ]; then add "$c" "Sincronizzazione orario" WARN "Orologio NON sincronizzato via NTP." "" "Attivare systemd-timesyncd o chrony (timedatectl set-ntp true)."
        fi
    elif have chronyc; then
        if tmo 5 chronyc tracking 2>/dev/null | grep -q 'Leap status *: Normal'; then add "$c" "Sincronizzazione orario" OK "chrony sincronizzato."; else add "$c" "Sincronizzazione orario" WARN "chrony non sincronizzato." "" "Verificare con chronyc sources."; fi
    fi
}

check_risorse() {
    local c="Risorse" cores load1 load5 load15
    cores="$(getconf _NPROCESSORS_ONLN 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null)"; cores="${cores:-1}"
    read -r load1 load5 load15 _ < /proc/loadavg
    local model; model="$(awk -F: '/model name/ {gsub(/^[ \t]+/,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null)"
    local st=OK act=""
    if awk -v l="$load5" -v n="$cores" 'BEGIN{exit !(l > n*2)}'; then st=CRIT; act="Carico molto superiore ai core disponibili: individuare i processi con top/htop."
    elif awk -v l="$load5" -v n="$cores" 'BEGIN{exit !(l > n)}'; then st=WARN; act="Carico superiore ai core disponibili: verificare i processi piu' attivi."; fi
    add "$c" "Carico CPU" "$st" "media 1/5/15 min: $load1 / $load5 / $load15 su $cores core" "${model:-CPU non identificata}" "$act"
    # memoria
    local mt ma st2=OK act2="" pct
    mt="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"; ma="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
    [ -z "$ma" ] && ma="$(awk '/^MemFree:|^Buffers:|^Cached:/ {s+=$2} END{print s}' /proc/meminfo)"
    if [ -n "$mt" ] && [ "$mt" -gt 0 ]; then
        pct=$(( (mt-ma)*100/mt ))
        if [ "$pct" -ge 95 ]; then st2=CRIT; act2="Memoria quasi esaurita: rischio di OOM killer."; elif [ "$pct" -ge 85 ]; then st2=WARN; act2="Memoria in uso elevata: valutare i processi o aggiungere RAM."; fi
        add "$c" "Memoria RAM" "$st2" "$(human $((mt*1024))) totali, ${pct}% in uso (disponibili $(human $((ma*1024))))" "" "$act2"
    fi
    local stt sf; stt="$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)"; sf="$(awk '/^SwapFree:/ {print $2}' /proc/meminfo)"
    if [ -n "$stt" ] && [ "$stt" -gt 0 ]; then
        local sp=$(( (stt-sf)*100/stt ))
        if [ "$sp" -ge 60 ]; then add "$c" "Swap" WARN "$(human $((stt*1024))) totali, ${sp}% in uso" "" "Uso intenso di swap: il sistema e' a corto di RAM."
        else add "$c" "Swap" OK "$(human $((stt*1024))) totali, ${sp}% in uso"; fi
    else add "$c" "Swap" INFO "Nessuna area di swap configurata."; fi
    # OOM
    if [ "$HAS_SYSTEMD" -eq 1 ] && have journalctl; then
        local oom_out oom_rc oom
        oom_out="$(tmo 15 journalctl -k --since '-7 days' --no-pager 2>/dev/null)"; oom_rc=$?
        if [ "$oom_rc" -ne 0 ]; then add "$c" "Processi terminati per memoria (7 giorni)" NA "Log del kernel non leggibile (journalctl ha restituito errore $oom_rc)."
        else
            oom="$(printf '%s
' "$oom_out" | grep -ciE 'out of memory|oom-kill|killed process')"
            if [ "${oom:-0}" -gt 0 ]; then add "$c" "Processi terminati per memoria (7 giorni)" WARN "$oom eventi OOM nel log del kernel" "" "Un processo e' stato ucciso per mancanza di memoria: journalctl -k | grep -i oom"; fi
        fi
    fi
}

check_dischi() {
    local c="Dischi" line fs size used avail pct mp
    # mount in sola lettura: se e' voluto (fstab con "ro", immagini, snap) non e' un problema e non conta lo spazio
    local ro_all df_out df_rc n_fs=0; ro_all="$(awk '$4 ~ /(^|,)ro(,|$)/ {print $2}' /proc/mounts 2>/dev/null)"
    is_ro() { echo "$ro_all" | grep -qxF "$1"; }
    df_out="$(df -P -k -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs -x iso9660 2>/dev/null)"; df_rc=$?
    if [ "$df_rc" -ne 0 ] || [ -z "$df_out" ]; then add "$c" "Spazio su disco" NA "Elenco dei file system non leggibile (df ha restituito errore $df_rc)."; else
    while read -r fs size used avail pct mp; do
        [ -z "$mp" ] && continue
        is_ro "$mp" && continue
        pct="${pct%\%}"; [[ "$pct" =~ ^[0-9]+$ ]] || continue
        local st=OK act=""
        if [ "$pct" -ge "$DISK_CRIT" ]; then st=CRIT; act="Liberare spazio subito (log, cache pacchetti, vecchi kernel, du -xh $mp | sort -h | tail)."
        elif [ "$pct" -ge "$DISK_WARN" ]; then st=WARN; act="Spazio in esaurimento: fare pulizia o ampliare il volume."; fi
        n_fs=$((n_fs+1))
        add "$c" "Spazio su $mp" "$st" "${pct}% usato - $(human $((avail*1024))) liberi su $(human $((size*1024)))" "$fs" "$act"
    done < <(printf '%s
' "$df_out" | awk 'NR>1 && $1 !~ /^(none|shm|udev|run)$/ {print $1, $2, $3, $4, $5, $6}')
    [ "$n_fs" -eq 0 ] && add "$c" "Spazio su disco" NA "Nessun file system locale verificabile nell'elenco di df."
    fi
    # inode
    while read -r fs _ _ _ pct mp; do
        pct="${pct%\%}"; [[ "$pct" =~ ^[0-9]+$ ]] || continue
        if [ "$pct" -ge 90 ]; then add "$c" "Inode su $mp" CRIT "${pct}% degli inode usati" "$fs" "Troppi file piccoli: cercare cartelle con milioni di file (sessioni, cache, code di posta)."
        elif [ "$pct" -ge 80 ]; then add "$c" "Inode su $mp" WARN "${pct}% degli inode usati" "$fs" "Inode in esaurimento."; fi
    done < <(df -P -i -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null | awk 'NR>1 {print $1, $2, $3, $4, $5, $6}')
    # file system passati in sola lettura per errore: quelli che fstab vuole in scrittura ma risultano "ro"
    local ro_bad="" m opts
    while read -r m; do
        [ -z "$m" ] && continue
        opts="$(awk -v m="$m" '$1 !~ /^#/ && $2 == m {print $4}' /etc/fstab 2>/dev/null | tail -1)"
        [ -z "$opts" ] && continue
        echo "$opts" | grep -qE '(^|,)ro(,|$)' && continue
        ro_bad="$ro_bad $m"
    done < <(awk '$3 ~ /^(ext[234]|xfs|btrfs)$/ && $4 ~ /(^|,)ro(,|$)/ {print $2}' /proc/mounts 2>/dev/null)
    if [ -n "$ro_bad" ]; then add "$c" "File system in sola lettura" CRIT "Previsti in scrittura ma montati in sola lettura:$ro_bad" "" "Di solito indica errori di I/O: controllare dmesg, fare backup ed eseguire fsck."; fi
    # RAID software
    if [ -r /proc/mdstat ] && grep -q '^md' /proc/mdstat; then
        if grep -qE '\[[U_]*_[U_]*\]' /proc/mdstat; then add "$c" "RAID software (mdadm)" CRIT "Almeno un array e' degradato" "$(grep -A2 '^md' /proc/mdstat | first_lines 12)" "Sostituire il disco guasto e ricostruire l'array (mdadm --detail /dev/mdX)."
        else add "$c" "RAID software (mdadm)" OK "Tutti gli array sono integri" "$(grep '^md' /proc/mdstat | first_lines 6)"; fi
    fi
    # ZFS
    if have zpool; then
        local zs; zs="$(tmo 15 zpool status -x 2>/dev/null)"
        if [ -n "$zs" ]; then
            if echo "$zs" | grep -qiE 'all pools are healthy|no pools available'; then add "$c" "ZFS" OK "$(echo "$zs" | head -1)"
            else add "$c" "ZFS" CRIT "Almeno un pool ZFS non e' integro" "$(echo "$zs" | first_lines 15)" "Controllare zpool status e sostituire il dispositivo guasto."; fi
        fi
    fi
    # Btrfs: errori dispositivo
    if have btrfs && [ "$IS_ROOT" -eq 1 ]; then
        local bm be
        while read -r bm; do
            be="$(tmo 10 btrfs device stats "$bm" 2>/dev/null | awk '$2 != 0 {n++} END{print n+0}')"
            [ "${be:-0}" -gt 0 ] && add "$c" "Btrfs $bm" WARN "$be contatori di errore diversi da zero" "" "Controllare con: btrfs device stats $bm"
        done < <(awk '$3 == "btrfs" {print $2}' /proc/mounts | sort -u)
    fi
    # SMART
    if [ "$IN_CONTAINER" -eq 1 ]; then return 0; fi
    if ! have smartctl; then add "$c" "Salute dischi (SMART)" NA "smartctl non installato" "" "Installare smartmontools per leggere lo stato dei dischi."; return 0; fi
    if [ "$IS_ROOT" -eq 0 ]; then add "$c" "Salute dischi (SMART)" NA "Servono i privilegi di root"; return 0; fi
    local dev found=0
    for dev in $(lsblk -dn -o NAME,TYPE 2>/dev/null | awk '$2 == "disk" {print $1}'); do
        case "$dev" in loop*|ram*|zram*|sr*|fd*) continue ;; esac
        local out h; out="$(tmo 20 smartctl -H -A "/dev/$dev" 2>/dev/null)"
        [ -z "$out" ] && continue
        if echo "$out" | grep -qiE 'Unable to detect|Unknown USB bridge|not support SMART|SMART support is: Unavailable'; then continue; fi
        found=1
        h="$(echo "$out" | grep -iE 'overall-health|SMART Health Status' | head -1 | sed 's/.*: *//')"
        local realloc pend wear temp det
        realloc="$(echo "$out" | awk '$2 == "Reallocated_Sector_Ct" {print $10}')"
        pend="$(echo "$out" | awk '$2 == "Current_Pending_Sector" {print $10}')"
        wear="$(echo "$out" | awk -F: '/Percentage Used/ {gsub(/[ %]/,"",$2); print $2}')"
        temp="$(echo "$out" | awk '$2 ~ /^Temperature_Celsius|^Airflow_Temperature/ {print $10; exit}')"; [ -z "$temp" ] && temp="$(echo "$out" | awk -F: '/^Temperature:/ {gsub(/[^0-9]/,"",$2); print $2; exit}')"
        det="settori riallocati: ${realloc:-n/d}, in attesa: ${pend:-n/d}, usura SSD: ${wear:-n/d}%, temperatura: ${temp:-n/d} C"
        if echo "$h" | grep -qiE 'FAIL|BAD'; then add "$c" "Disco /dev/$dev" CRIT "SMART segnala guasto: $h" "$det" "Backup immediato e sostituzione del disco."
        elif [ "${pend:-0}" -gt 0 ] 2>/dev/null || [ "${realloc:-0}" -gt 10 ] 2>/dev/null || [ "${wear:-0}" -ge 90 ] 2>/dev/null; then add "$c" "Disco /dev/$dev" WARN "SMART ${h:-ok} ma con segnali di usura" "$det" "Pianificare la sostituzione e verificare i backup."
        elif echo "$h" | grep -qiE 'PASSED|^OK$'; then add "$c" "Disco /dev/$dev" OK "SMART: $h" "$det"
        else add "$c" "Disco /dev/$dev" NA "Stato SMART non verificabile: smartctl non ha riportato un esito riconoscibile" "$det" "Verificare manualmente con: smartctl -H /dev/$dev"; fi
    done
    [ "$found" -eq 0 ] && add "$c" "Salute dischi (SMART)" NA "Nessun disco con SMART leggibile (macchina virtuale o controller RAID)."
    return 0
}

check_servizi() {
    local c="Servizi"
    if [ "$HAS_SYSTEMD" -eq 0 ]; then add "$c" "Servizi" NA "systemd non in uso su questo sistema (controllo non disponibile)."; return 0; fi
    local failed_raw failed_rc failed n
    failed_raw="$(tmo 15 systemctl --failed --no-legend --plain --no-pager 2>/dev/null)"; failed_rc=$?
    if [ "$failed_rc" -ne 0 ]; then
        add "$c" "Unita' systemd fallite" NA "Elenco non leggibile (systemctl ha restituito errore $failed_rc)."
    else
        failed="$(printf '%s
' "$failed_raw" | awk 'NF {print $1}')"
        n="$(printf '%s
' "$failed" | grep -c .)"
        if [ "$n" -gt 0 ]; then add "$c" "Unita' systemd fallite" "$([ "$n" -gt 3 ] && echo CRIT || echo WARN)" "$n unita' in stato failed" "$(echo "$failed" | first_lines 15)" "Vedere il motivo con: systemctl status NOME; journalctl -u NOME -b"
        else add "$c" "Unita' systemd fallite" OK "Nessuna unita' in errore."; fi
    fi
    local state state_rc; state="$(systemctl is-system-running 2>/dev/null)"; state_rc=$?
    if [ -z "$state" ]; then add "$c" "Stato generale systemd" NA "Stato non leggibile (systemctl ha restituito errore $state_rc)."
    else add "$c" "Stato generale systemd" "$([ "$state" = "running" ] && echo OK || echo INFO)" "$state"; fi
    # errori nel log dall'ultimo avvio
    if have journalctl; then
        local log_out log_rc errs
        log_out="$(tmo 20 journalctl -p 3 -b --no-pager -q 2>/dev/null)"; log_rc=$?
        if [ "$log_rc" -ne 0 ]; then add "$c" "Errori nel log dall'ultimo avvio" NA "Log non leggibile (journalctl ha restituito errore $log_rc)."
        else
            errs="$(printf '%s
' "$log_out" | grep -c .)"
            if [ "$errs" -gt 200 ]; then add "$c" "Errori nel log dall'ultimo avvio" WARN "$errs righe di livello errore o superiore" "$(printf '%s
' "$log_out" | awk '{ $1=$2=$3=""; print }' | sed 's/^ *//' | cut -c1-120 | sort | uniq -c | sort -rn | first_lines 6)" "Guardare i messaggi ricorrenti: journalctl -p 3 -b"
            else add "$c" "Errori nel log dall'ultimo avvio" "$([ "$errs" -gt 0 ] && echo INFO || echo OK)" "$errs righe di livello errore o superiore"; fi
        fi
    fi
}

check_aggiornamenti() {
    local c="Aggiornamenti" n=0 sec=0 list="" st=OK raw="" rc=0
    case "$PKG" in
        apt)
            raw="$(tmo 60 apt-get -s -o Debug::NoLocking=true upgrade 2>/dev/null)"; rc=$?
            if [ "$rc" -ne 0 ]; then add "$c" "Aggiornamenti in attesa" NA "Elenco non verificabile (apt-get ha restituito errore $rc)."; return 0; fi
            list="$(printf '%s
' "$raw" | awk '/^Inst / {print $2, ($0 ~ /[Ss]ecurity/ ? "(sicurezza)" : "")}')"
            n="$(echo "$list" | grep -c .)"; sec="$(echo "$list" | grep -c 'sicurezza')"
            local stamp age
            stamp="$(stat -c %Y /var/lib/apt/periodic/update-success-stamp 2>/dev/null || stat -c %Y /var/lib/apt/lists 2>/dev/null)"
            if [ -n "$stamp" ]; then age=$(( ($(date +%s) - stamp) / 86400 )); if [ "$age" -gt 14 ]; then add "$c" "Elenco pacchetti" WARN "Ultimo 'apt update' $age giorni fa: l'elenco degli aggiornamenti potrebbe non essere attuale" "" "Eseguire apt update."; fi; fi
            if dpkg -l unattended-upgrades 2>/dev/null | grep -q '^ii'; then add "$c" "Aggiornamenti automatici" OK "unattended-upgrades installato."; else add "$c" "Aggiornamenti automatici" INFO "unattended-upgrades non installato" "" "Valutare gli aggiornamenti di sicurezza automatici."; fi
            ;;
        dnf|yum)
            if [ "$NO_NET" -eq 1 ]; then add "$c" "Aggiornamenti in attesa" NA "Controllo saltato (--no-net)."; return 0; fi
            raw="$(tmo 120 "$PKG" -q check-update 2>/dev/null)"; rc=$?
            # dnf/yum: 0 = nessun aggiornamento, 100 = aggiornamenti disponibili
            if [ "$rc" -ne 0 ] && [ "$rc" -ne 100 ]; then add "$c" "Aggiornamenti in attesa" NA "Elenco non verificabile ($PKG ha restituito errore $rc)."; return 0; fi
            list="$(printf '%s
' "$raw" | awk 'NF==3 && $1 !~ /^(Obsoleting|Last|Security:)/ {print $1, $2}')"
            n="$(echo "$list" | grep -c .)"
            # updateinfo elenca gli avvisi (piu' di uno per pacchetto): conto i pacchetti distinti
            raw="$(tmo 120 "$PKG" -q updateinfo list --security 2>/dev/null)"; rc=$?
            if [ "$rc" -ne 0 ]; then add "$c" "Aggiornamenti di sicurezza" NA "Conteggio non verificabile ($PKG updateinfo ha restituito errore $rc)."; sec=0
            else sec="$(printf '%s
' "$raw" | awk 'NF>=3 {print $NF}' | sort -u | grep -c .)"; fi
            [ "${sec:-0}" -gt "${n:-0}" ] && sec="$n"
            if rpm -q dnf-automatic >/dev/null 2>&1 || rpm -q yum-cron >/dev/null 2>&1; then add "$c" "Aggiornamenti automatici" OK "dnf-automatic / yum-cron installato."; else add "$c" "Aggiornamenti automatici" INFO "dnf-automatic non installato"; fi
            ;;
        zypper)
            if [ "$NO_NET" -eq 1 ]; then add "$c" "Aggiornamenti in attesa" NA "Controllo saltato (--no-net)."; return 0; fi
            raw="$(tmo 120 zypper -n -q list-updates 2>/dev/null)"; rc=$?
            if [ "$rc" -ne 0 ]; then add "$c" "Aggiornamenti in attesa" NA "Elenco non verificabile (zypper ha restituito errore $rc)."; return 0; fi
            list="$(printf '%s
' "$raw" | awk -F'|' 'NR>2 && NF>4 {gsub(/ /,"",$3); print $3}')"
            n="$(echo "$list" | grep -c .)"
            raw="$(tmo 120 zypper -n -q list-patches --category security 2>/dev/null)"; rc=$?
            if [ "$rc" -ne 0 ]; then add "$c" "Aggiornamenti di sicurezza" NA "Conteggio non verificabile (zypper ha restituito errore $rc)."; sec=0
            else sec="$(printf '%s
' "$raw" | grep -c '| security')"; fi
            ;;
        pacman)
            if have checkupdates && [ "$NO_NET" -eq 0 ]; then
                raw="$(tmo 120 checkupdates 2>/dev/null)"; rc=$?
                # checkupdates: 0 = aggiornamenti, 2 = nessuno
                if [ "$rc" -ne 0 ] && [ "$rc" -ne 2 ]; then add "$c" "Aggiornamenti in attesa" NA "Elenco non verificabile (checkupdates ha restituito errore $rc)."; return 0; fi
            else
                raw="$(pacman -Qu 2>/dev/null)"; rc=$?
                # pacman -Qu: 1 = nessun aggiornamento
                if [ "$rc" -ne 0 ] && [ "$rc" -ne 1 ]; then add "$c" "Aggiornamenti in attesa" NA "Elenco non verificabile (pacman ha restituito errore $rc)."; return 0; fi
            fi
            list="$(printf '%s
' "$raw" | awk 'NF {print $1}')"
            n="$(echo "$list" | grep -c .)"; sec=0
            ;;
        apk)
            raw="$(tmo 60 apk version -l '<' 2>/dev/null)"; rc=$?
            if [ "$rc" -ne 0 ]; then add "$c" "Aggiornamenti in attesa" NA "Elenco non verificabile (apk ha restituito errore $rc)."; return 0; fi
            list="$(printf '%s
' "$raw" | awk 'NR>1 {print $1}')"
            n="$(echo "$list" | grep -c .)"; sec=0
            ;;
        *) add "$c" "Aggiornamenti in attesa" NA "Gestore pacchetti non riconosciuto."; return 0 ;;
    esac
    local act=""
    if [ "${sec:-0}" -gt 0 ]; then st=WARN; act="Installare almeno gli aggiornamenti di sicurezza."; [ "$sec" -ge 20 ] && st=CRIT
    elif [ "${n:-0}" -gt 50 ]; then st=WARN; act="Molti aggiornamenti arretrati: pianificare un aggiornamento."; elif [ "${n:-0}" -gt 0 ]; then st=INFO; fi
    add "$c" "Aggiornamenti in attesa" "$st" "$n pacchetti da aggiornare$([ "$PKG" != pacman ] && [ "$PKG" != apk ] && echo ", di cui $sec di sicurezza")" "$(echo "$list" | first_lines 12)" "$act"
}

check_sicurezza() {
    local c="Sicurezza"
    # SSH
    if have sshd || [ -f /etc/ssh/sshd_config ]; then
        local cfg="" prl="" pwa=""
        if [ "$IS_ROOT" -eq 1 ] && have sshd; then cfg="$(tmo 10 sshd -T 2>/dev/null)"; fi
        if [ -n "$cfg" ]; then prl="$(echo "$cfg" | awk 'tolower($1)=="permitrootlogin" {print tolower($2); exit}')"; pwa="$(echo "$cfg" | awk 'tolower($1)=="passwordauthentication" {print tolower($2); exit}')"
        else
            prl="$(cat /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk 'tolower($1)=="permitrootlogin" {v=$2} END{print tolower(v)}')"
            pwa="$(cat /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk 'tolower($1)=="passwordauthentication" {v=$2} END{print tolower(v)}')"
        fi
        if [ "$prl" = "yes" ]; then add "$c" "SSH: accesso root" WARN "PermitRootLogin yes: root puo' entrare con password" "" "Impostare PermitRootLogin prohibit-password (o no) e usare sudo."
        elif [ -n "$prl" ]; then add "$c" "SSH: accesso root" OK "PermitRootLogin $prl"; else add "$c" "SSH: accesso root" INFO "Valore predefinito della distribuzione (non impostato esplicitamente)."; fi
        if [ "$pwa" = "yes" ]; then add "$c" "SSH: accesso con password" INFO "PasswordAuthentication yes" "" "Su server esposti a Internet preferire solo chiavi SSH, o almeno fail2ban."
        elif [ "$pwa" = "no" ]; then add "$c" "SSH: accesso con password" OK "Solo chiavi (PasswordAuthentication no)"; fi
        # tentativi falliti
        local fails=""
        if [ "$HAS_SYSTEMD" -eq 1 ] && have journalctl; then fails="$(tmo 20 journalctl --since '-24 hours' --no-pager -q 2>/dev/null | grep -cE 'Failed password|Invalid user|authentication failure')"
        elif [ -r /var/log/auth.log ]; then fails="$(grep -cE 'Failed password|Invalid user' /var/log/auth.log 2>/dev/null)"; elif [ -r /var/log/secure ]; then fails="$(grep -cE 'Failed password|Invalid user' /var/log/secure 2>/dev/null)"; fi
        if [ -n "$fails" ]; then
            if [ "$fails" -gt 500 ]; then add "$c" "Tentativi di accesso falliti (24 ore)" WARN "$fails tentativi" "" "Server sotto attacco a forza bruta: installare fail2ban, limitare SSH per IP o cambiare porta."
            else add "$c" "Tentativi di accesso falliti (24 ore)" "$([ "$fails" -gt 0 ] && echo INFO || echo OK)" "$fails tentativi"; fi
        fi
    fi
    # firewall
    local fw=""
    if have ufw && [ "$IS_ROOT" -eq 1 ] && tmo 10 ufw status 2>/dev/null | grep -q 'Status: active'; then fw="ufw attivo"; fi
    if [ -z "$fw" ] && have firewall-cmd && [ "$(tmo 10 firewall-cmd --state 2>/dev/null)" = "running" ]; then fw="firewalld attivo"; fi
    if [ -z "$fw" ] && have nft && [ "$IS_ROOT" -eq 1 ]; then local nr; nr="$(tmo 10 nft list ruleset 2>/dev/null | grep -cE '^\s*(tcp|udp|ip|ip6|ct|iif|oif|meta|drop|reject|accept)')"; [ "${nr:-0}" -gt 0 ] && fw="nftables con $nr regole"; fi
    if [ -z "$fw" ] && have iptables && [ "$IS_ROOT" -eq 1 ]; then local ir; ir="$(tmo 10 iptables -S 2>/dev/null | grep -cvE '^-P ')"; [ "${ir:-0}" -gt 0 ] && fw="iptables con $ir regole"; fi
    if [ -n "$fw" ]; then add "$c" "Firewall" OK "$fw"
    elif [ "$IS_ROOT" -eq 0 ]; then add "$c" "Firewall" NA "Servono i privilegi di root per leggere le regole."
    elif [ "$IN_CONTAINER" -eq 1 ]; then add "$c" "Firewall" INFO "Nessun firewall nel container (normale: lo gestisce l'host)."
    else add "$c" "Firewall" WARN "Nessun firewall attivo rilevato (ufw, firewalld, nftables, iptables)" "" "Attivare un firewall, soprattutto se il sistema e' raggiungibile da Internet."; fi
    # MAC
    if have getenforce; then local se; se="$(getenforce 2>/dev/null)"; add "$c" "SELinux" "$([ "$se" = "Enforcing" ] && echo OK || echo INFO)" "${se:-non disponibile}"
    elif have aa-status && [ "$IS_ROOT" -eq 1 ]; then local ap; ap="$(tmo 10 aa-status --enforced 2>/dev/null)"; add "$c" "AppArmor" "$([ "${ap:-0}" -gt 0 ] && echo OK || echo INFO)" "${ap:-0} profili in modalita' enforce"; fi
    # account
    local uid0; uid0="$(awk -F: '$3 == 0 {print $1}' /etc/passwd | tr '\n' ' ')"
    if [ "$(echo "$uid0" | wc -w)" -gt 1 ]; then add "$c" "Account con UID 0" CRIT "Piu' account con privilegi di root: $uid0" "" "Solo root dovrebbe avere UID 0: verificare gli altri account."; else add "$c" "Account con UID 0" OK "Solo root."; fi
    if [ "$IS_ROOT" -eq 1 ] && [ -r /etc/shadow ]; then
        local empty; empty="$(awk -F: '$2 == "" {print $1}' /etc/shadow | tr '\n' ' ')"
        if [ -n "$empty" ]; then add "$c" "Account senza password" CRIT "$empty" "" "Impostare una password o bloccare l'account (passwd -l)."; else add "$c" "Account senza password" OK "Nessuno."; fi
    fi
    local sudoers; sudoers="$(getent group sudo wheel 2>/dev/null | awk -F: '{print $4}' | tr ',\n' '  ' | xargs 2>/dev/null)"
    [ -n "$sudoers" ] && add "$c" "Utenti amministratori (sudo/wheel)" INFO "$sudoers"
    if have fail2ban-client; then add "$c" "fail2ban" OK "Installato."; fi
}

check_rete() {
    local c="Rete"
    if have ip; then
        local addrs; addrs="$(ip -o -4 addr show scope global 2>/dev/null | awk '{print $2": "$4}' | tr '\n' ' ')"
        add "$c" "Indirizzi IP" "$([ -n "$addrs" ] && echo INFO || echo WARN)" "${addrs:-nessun indirizzo IPv4 globale}"
    fi
    if [ "$NO_NET" -eq 0 ]; then
        local gw=""; have ip && gw="$(ip -4 route show default 2>/dev/null | awk '/default/ {print $3; exit}')"
        if [ -n "$gw" ] && have ping; then
            if tmo 6 ping -c 2 -W 2 "$gw" >/dev/null 2>&1; then add "$c" "Gateway $gw" OK "Raggiungibile."; else add "$c" "Gateway $gw" WARN "Non risponde al ping (puo' essere filtrato)."; fi
        fi
        # Un nome esterno irraggiungibile non e' per forza un guasto: in una rete
        # senza Internet la risoluzione locale puo' funzionare benissimo. Critico
        # solo se non si risolve nemmeno un nome locale.
        if ! have getent; then
            add "$c" "Risoluzione DNS" NA "getent non disponibile: risoluzione non verificabile."
        elif tmo 8 getent hosts debian.org >/dev/null 2>&1; then
            add "$c" "Risoluzione DNS" OK "Funzionante (nomi esterni inclusi)."
        else
            local dns_local=0 dns_ns; dns_ns="$(grep -E '^nameserver' /etc/resolv.conf 2>/dev/null | tr '\n' ' ')"
            local nome_local; nome_local="$(hostname 2>/dev/null)"
            if tmo 5 getent hosts localhost >/dev/null 2>&1; then dns_local=1
            elif [ -n "$nome_local" ] && tmo 5 getent hosts "$nome_local" >/dev/null 2>&1; then dns_local=1
            elif [ -n "$gw" ] && tmo 5 getent hosts "$gw" >/dev/null 2>&1; then dns_local=1; fi
            if [ "$dns_local" -eq 1 ]; then
                add "$c" "Risoluzione DNS" WARN "Internet non raggiungibile o DNS esterno non risponde (la risoluzione locale funziona)" "$dns_ns" "Se la rete e' volutamente senza Internet si puo' ignorare (o usare --no-net); altrimenti controllare gateway e server DNS."
            else
                add "$c" "Risoluzione DNS" CRIT "Non riesce a risolvere i nomi (nemmeno quelli locali)" "$dns_ns" "Controllare /etc/resolv.conf e la raggiungibilita' dei server DNS."
            fi
        fi
    fi
    # porte in ascolto raggiungibili dall'esterno
    if have ss; then
        local ports_raw ports_rc ports n
        ports_raw="$(ss -H -tuln 2>/dev/null)"; ports_rc=$?
        if [ "$ports_rc" -ne 0 ]; then
            add "$c" "Porte in ascolto verso la rete" NA "Elenco non leggibile (ss ha restituito errore $ports_rc)."
        else
            ports="$(printf '%s
' "$ports_raw" | awk 'NF >= 5 {print $1, $5}' | grep -vE ' (127\.|\[::1\]|localhost)' | awk '{n=split($2,a,":"); print $1"/"a[n]}' | sort -u -t/ -k2,2n | tr '\n' ' ')"
            n="$(echo "$ports" | wc -w)"
            add "$c" "Porte in ascolto verso la rete" INFO "$n porte: ${ports:-nessuna}" "" "$([ "$n" -gt 15 ] && echo "Molte porte esposte: chiudere i servizi non necessari.")"
        fi
    fi
}

# Converte la data di scadenza openssl ("Jan  1 00:00:00 2030 GMT") in epoch.
# Prova la sintassi GNU; in ripiego ricostruisce una data ISO, accettata anche
# dalla date di BusyBox. Restituisce vuoto se non riesce (es. Alpine senza
# coreutils): in quel caso la scadenza va segnalata come non verificabile,
# non come un falso critico a 0 giorni.
cert_end_epoch() {
    local end="$1" ts="" mese giorno ora anno mm
    ts="$(date -d "$end" +%s 2>/dev/null)"
    if [[ "$ts" =~ ^[0-9]+$ ]]; then echo "$ts"; return 0; fi
    read -r mese giorno ora anno _ <<< "$end"
    case "$mese" in
        Jan) mm=01;; Feb) mm=02;; Mar) mm=03;; Apr) mm=04;; May) mm=05;; Jun) mm=06;;
        Jul) mm=07;; Aug) mm=08;; Sep) mm=09;; Oct) mm=10;; Nov) mm=11;; Dec) mm=12;;
        *) return 1 ;;
    esac
    [[ "$giorno" =~ ^[0-9]+$ && "$anno" =~ ^[0-9]+$ ]] || return 1
    giorno="$(printf '%02d' "$((10#$giorno))")"
    ts="$(date -u -d "$anno-$mm-$giorno $ora" +%s 2>/dev/null)"
    if [[ "$ts" =~ ^[0-9]+$ ]]; then echo "$ts"; return 0; fi
    return 1
}

check_certificati() {
    local c="Certificati" f files=() now end end_ts days subj nome
    have openssl || return 0
    for f in /etc/letsencrypt/live/*/cert.pem; do [ -r "$f" ] && files+=("$f"); done
    for f in "${EXTRA_CERTS[@]}"; do files+=("$f"); done
    [ "${#files[@]}" -eq 0 ] && return 0
    now="$(date +%s)"
    for f in "${files[@]}"; do
        if [ ! -r "$f" ]; then add "$c" "$f" NA "File non leggibile."; continue; fi
        end="$(openssl x509 -enddate -noout -in "$f" 2>/dev/null | cut -d= -f2)"
        [ -z "$end" ] && { add "$c" "$f" NA "Non e' un certificato X.509 valido."; continue; }
        nome="$(basename "$(dirname "$f")")/$(basename "$f")"
        subj="$(openssl x509 -subject -noout -in "$f" 2>/dev/null | sed 's/^subject= *//')"
        end_ts="$(cert_end_epoch "$end")"
        if [ -z "$end_ts" ]; then
            add "$c" "$nome" NA "Scadenza non verificabile: impossibile interpretare la data di scadenza" "$subj - scadenza dichiarata: $end" "Installare coreutils (date GNU) per abilitare il controllo, oppure verificare con: openssl x509 -enddate -noout -in $f"
            continue
        fi
        days=$(( (end_ts - now) / 86400 ))
        if [ "$days" -lt 0 ]; then add "$c" "$nome" CRIT "SCADUTO da $(( -days )) giorni" "$subj" "Rinnovare subito il certificato."
        elif [ "$days" -le "$CERT_CRIT_DAYS" ]; then add "$c" "$nome" CRIT "Scade tra $days giorni" "$subj" "Rinnovare subito (certbot renew)."
        elif [ "$days" -le "$CERT_WARN_DAYS" ]; then add "$c" "$nome" WARN "Scade tra $days giorni" "$subj" "Verificare che il rinnovo automatico funzioni."
        else add "$c" "$nome" OK "Valido per altri $days giorni" "$subj"; fi
    done
}

# --- esecuzione ------------------------------------------------------------------------------------
START_TS="$(date +%s)"; START_ISO="$(date '+%Y-%m-%d %H:%M:%S')"
[ "$QUIET" -eq 0 ] && printf '%sVM Linux Health Check %s%s - %s\n' "$C_B" "$VERSION" "$C_0" "$START_ISO"
[ "$QUIET" -eq 0 ] && [ "$IS_ROOT" -eq 0 ] && printf '%sNota: senza root alcuni controlli non sono disponibili.%s\n' "$C_WARN" "$C_0"
for fn in check_sistema check_risorse check_dischi check_servizi check_aggiornamenti check_sicurezza check_rete check_certificati; do
    "$fn" || add "Esecuzione" "$fn" NA "Controllo interrotto da un errore."
done
DUR=$(( $(date +%s) - START_TS ))
SEM="VERDE"; [ "$N_WARN" -gt 0 ] && SEM="GIALLO"; [ "$N_CRIT" -gt 0 ] && SEM="ROSSO"
HOST="$(hostname 2>/dev/null || echo host)"

json_esc() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\r'/}"; s="${s//$'\t'/\\t}"; printf '%s' "$s" | tr -d '\000-\010\013\014\016-\037'; }
html_esc() { local s="$1"; s="${s//&/&amp;}"; s="${s//</&lt;}"; s="${s//>/&gt;}"; s="${s//\"/&quot;}"; printf '%s' "$s"; }

make_json() {
    local i
    printf '{\n  "versione": "%s",\n  "computer": "%s",\n  "distribuzione": "%s",\n  "inizio": "%s",\n  "durata_secondi": %d,\n  "root": %s,\n  "cliente": "%s",\n  "tecnico": "%s",\n  "semaforo": "%s",\n  "critici": %d,\n  "avvisi": %d,\n  "ok": %d,\n  "risultati": [\n' \
        "$VERSION" "$(json_esc "$HOST")" "$(json_esc "$OS_NAME")" "$START_ISO" "$DUR" "$([ $IS_ROOT -eq 1 ] && echo true || echo false)" "$(json_esc "$CLIENTE")" "$(json_esc "$TECNICO")" "$SEM" "$N_CRIT" "$N_WARN" "$N_OK"
    for i in "${!R_CAT[@]}"; do
        printf '    {"categoria": "%s", "titolo": "%s", "stato": "%s", "messaggio": "%s", "dettagli": "%s", "azione": "%s"}%s\n' \
            "$(json_esc "${R_CAT[$i]}")" "$(json_esc "${R_TIT[$i]}")" "${R_ST[$i]}" "$(json_esc "${R_MSG[$i]}")" "$(json_esc "${R_DET[$i]}")" "$(json_esc "${R_ACT[$i]}")" "$([ "$i" -lt $(( ${#R_CAT[@]} - 1 )) ] && echo ,)"
    done
    printf '  ]\n}\n'
}

make_html() {
    local semcol semtxt i cat st col lab seen=" "
    case "$SEM" in VERDE) semcol="#2ecc71"; semtxt="Nessun problema rilevante: il sistema e' in buone condizioni.";; GIALLO) semcol="#f1c40f"; semtxt="Alcuni punti meritano attenzione: vedere le voci gialle.";; *) semcol="#e74c3c"; semtxt="Problemi critici rilevati: intervenire sulle voci rosse prima possibile.";; esac
    cat <<EOF
<!DOCTYPE html><html lang="it"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Health Check $(html_esc "$HOST")</title><style>
body{font-family:Segoe UI,Ubuntu,Helvetica,Arial,sans-serif;margin:0;background:#f4f6fa;color:#1b2740}
.hdr{background:#0a1428;color:#e6f1ff;padding:18px 28px}.hdr h1{margin:0;font-size:20px;color:#38d6ff}.hdr small{color:#8fa3c7}
.wrap{max-width:1000px;margin:20px auto;padding:0 16px}
.sem{display:flex;flex-wrap:wrap;gap:14px;align-items:center;background:#fff;border-radius:10px;padding:16px 20px;box-shadow:0 1px 4px rgba(0,0,0,.08);margin-bottom:18px}
.dot{width:46px;height:46px;border-radius:50%;background:$semcol}
.kpi{display:flex;gap:10px;margin-left:auto}.kpi div{background:#f4f6fa;border-radius:8px;padding:8px 14px;text-align:center;font-size:12px;color:#5a6a8a}.kpi b{display:block;font-size:20px;color:#1b2740}
h2{font-size:15px;margin:22px 0 8px;color:#0a1428;border-bottom:2px solid #dfe6f2;padding-bottom:4px}
.row{background:#fff;border-radius:8px;padding:10px 14px;margin-bottom:6px;display:grid;grid-template-columns:110px 1fr;gap:10px;box-shadow:0 1px 3px rgba(0,0,0,.06)}
.badge{display:inline-block;padding:3px 10px;border-radius:12px;font-size:11px;font-weight:600;color:#0a1428}
.t{font-weight:600}.m{color:#3b4a66;font-size:13px}.d{color:#6b7a95;font-size:12px;margin-top:4px;white-space:pre-wrap;font-family:Consolas,Menlo,monospace}.a{color:#b03a2e;font-size:12px;margin-top:4px}
.foot{color:#8fa3c7;font-size:11px;text-align:center;margin:26px 0}@media print{.row{break-inside:avoid}body{background:#fff}}
</style></head><body>
<div class="hdr"><h1>VM Linux Health Check - Report diagnostico</h1><small>$(html_esc "$HOST") - $(html_esc "$OS_NAME") - $START_ISO - durata ${DUR} s$([ -n "$CLIENTE" ] && printf ' - Cliente: %s' "$(html_esc "$CLIENTE")")$([ -n "$TECNICO" ] && printf ' - Tecnico: %s' "$(html_esc "$TECNICO")")$([ $IS_ROOT -eq 0 ] && printf ' - eseguito senza root')</small></div>
<div class="wrap"><div class="sem"><div class="dot"></div><div><div style="font-size:18px;font-weight:700">Stato generale: $SEM</div><div class="m">$semtxt</div></div>
<div class="kpi"><div><b style="color:#e74c3c">$N_CRIT</b>critici</div><div><b style="color:#d4ac0d">$N_WARN</b>avvisi</div><div><b style="color:#27ae60">$N_OK</b>ok</div></div></div>
EOF
    for i in "${!R_CAT[@]}"; do
        cat="${R_CAT[$i]}"
        case "$seen" in *"|$cat|"*) continue ;; esac
        seen="$seen|$cat|"
        printf '<h2>%s</h2>\n' "$(html_esc "$cat")"
        for st in CRIT WARN OK INFO NA; do
            local j
            for j in "${!R_CAT[@]}"; do
                [ "${R_CAT[$j]}" = "$cat" ] && [ "${R_ST[$j]}" = "$st" ] || continue
                case "$st" in OK) col="#2ecc71"; lab="OK";; WARN) col="#f1c40f"; lab="Attenzione";; CRIT) col="#e74c3c"; lab="Critico";; INFO) col="#38d6ff"; lab="Info";; *) col="#8fa3c7"; lab="N/D";; esac
                printf '<div class="row"><div><span class="badge" style="background:%s">%s</span></div><div><div class="t">%s</div><div class="m">%s</div>' "$col" "$lab" "$(html_esc "${R_TIT[$j]}")" "$(html_esc "${R_MSG[$j]}")"
                [ -n "${R_DET[$j]}" ] && printf '<div class="d">%s</div>' "$(html_esc "${R_DET[$j]}")"
                [ -n "${R_ACT[$j]}" ] && printf '<div class="a">&#9654; %s</div>' "$(html_esc "${R_ACT[$j]}")"
                printf '</div></div>\n'
            done
        done
    done
    printf '<div class="foot">VM Linux Health Check v%s - vm technology - report generato automaticamente, sola lettura: nessuna modifica apportata al sistema.</div></div></body></html>\n' "$VERSION"
}

EXIT=0; [ "$SEM" = "GIALLO" ] && EXIT=1; [ "$SEM" = "ROSSO" ] && EXIT=2
if [ "$JSON_ONLY" -eq 1 ]; then make_json; exit "$EXIT"; fi

mkdir -p "$OUT_DIR" 2>/dev/null || { echo "Impossibile creare la cartella $OUT_DIR" >&2; exit 3; }
BASE="$OUT_DIR/healthcheck_${HOST}_$(date -d "@$START_TS" '+%Y%m%d-%H%M' 2>/dev/null || date '+%Y%m%d-%H%M')"
make_json > "$BASE.json" && make_html > "$BASE.html" || { echo "Errore nella scrittura del report in $OUT_DIR" >&2; exit 3; }
cp -f "$BASE.html" "$OUT_DIR/index.html" 2>/dev/null
if [ "$QUIET" -eq 0 ]; then
    case "$SEM" in VERDE) sc="$C_OK";; GIALLO) sc="$C_WARN";; *) sc="$C_CRIT";; esac
    printf '\n%sStato generale: %s%s%s - %d critici, %d avvisi, %d ok (%d s)\n' "$C_B" "$sc" "$SEM" "$C_0" "$N_CRIT" "$N_WARN" "$N_OK" "$DUR"
    printf 'Report: %s\n        %s\n' "$BASE.html" "$BASE.json"
fi

if [ "$SERVE" -eq 1 ]; then
    PY=""; have python3 && PY=python3; [ -z "$PY" ] && have python && PY=python
    if [ -z "$PY" ]; then echo "Per --serve serve python3 (non trovato). Il report resta in $OUT_DIR." >&2; exit "$EXIT"; fi
    echo; echo "Report disponibile su http://${SERVE_BIND}:${SERVE_PORT}/  (Ctrl+C per terminare)"
    [ "$SERVE_BIND" != "127.0.0.1" ] && echo "ATTENZIONE: il report e' visibile a chiunque raggiunga questo indirizzo e contiene dettagli sul sistema."
    # Pubblica solo index.html: niente elenco cartella, JSON o report storici.
    exec "$PY" - "$SERVE_BIND" "$SERVE_PORT" "$OUT_DIR/index.html" <<'PYEOF'
import sys
try:
    from http.server import BaseHTTPRequestHandler, HTTPServer
except ImportError:
    from BaseHTTPServer import BaseHTTPRequestHandler, HTTPServer
bind, port, report = sys.argv[1], int(sys.argv[2]), sys.argv[3]
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in ("/", "/index.html"):
            self.send_response(404); self.end_headers(); return
        try:
            with open(report, "rb") as f: data = f.read()
        except IOError:
            self.send_response(404); self.end_headers(); return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers(); self.wfile.write(data)
    def log_message(self, *args): pass
HTTPServer((bind, port), Handler).serve_forever()
PYEOF
fi
exit "$EXIT"
