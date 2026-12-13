#!/usr/bin/env bash
# GSBWIFI otomatik bağlanma + portal girişi (Ubuntu / NetworkManager).
# Bir kez başlatınca oturum boyunca çalışır; bağlantı koparsa tekrar bağlanır.
#   gsb-wifi.sh        -> başlat (zaten çalışıyorsa bir şey yapmaz)
#   gsb-wifi.sh stop   -> durdur

SSID="GSBWIFI"
CONF="$HOME/.config/gsb-wifi/credentials"   # içinde: GSB_USER=... ve GSB_PASS=...
PORTAL="https://wifi.gsb.gov.tr"
PROTO="=https"                               # yalnızca HTTPS
CHECK_URL="http://connectivitycheck.gstatic.com/generate_204"
INTERVAL=15                                  # kaç saniyede bir kontrol
ASK_PAUSE=600                                # "Hayır" denirse kaç saniye tekrar sorulmasın
RUN_DIR="${XDG_RUNTIME_DIR:-/tmp}"
LOCK="$RUN_DIR/gsb-wifi.lock"
LOG="$RUN_DIR/gsb-wifi.log"
COOKIES="$RUN_DIR/gsb-wifi.cookies"
MAXPAGE="$RUN_DIR/gsb-wifi-maxcihaz.html"

log()    { echo "$(date '+%H:%M:%S') $*" >>"$LOG"; }
notify() { log "$*"; notify-send -a "GSB WiFi" "GSB WiFi" "$*" 2>/dev/null; }

on_gsb() { [[ "$(nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes:' | cut -d: -f2-)" == "$SSID" ]]; }
online() { [[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$CHECK_URL")" == "204" ]]; }

# Bu bilgisayarın WiFi MAC adresi, portalın yazdığı biçimde (aa-bb-cc-dd-ee-ff)
own_mac() {
    local dev
    dev=$(nmcli -t -f DEVICE,TYPE dev 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}')
    [[ -n "$dev" ]] && tr 'A-F:' 'a-f-' <"/sys/class/net/$dev/address"
}

# curl yapılandırma dosyası için tırnak kaçışı
cfg_quote() { local s=${1//\\/\\\\}; s=${s//\"/\\\"}; printf '"%s"' "$s"; }

# Giriş yapar. LOGIN_RESULT: ok | maxcihaz | fail
portal_login() {
    LOGIN_RESULT=fail
    rm -f "$COOKIES"
    # Sertifika doğrulaması AÇIK: sahte bir "GSBWIFI" ağı bilgileri alamaz.
    if ! curl -s --proto "$PROTO" --max-time 10 -c "$COOKIES" -o /dev/null "$PORTAL/"; then
        log "portal açılamadı ya da sertifikası geçersiz, giriş yapılmadı"
        return 1
    fi
    # TC ve şifre komut satırına değil stdin'e yazılır (ps ile görünmez).
    local loc
    loc=$({
        echo "data-urlencode = $(cfg_quote "j_username=$GSB_USER")"
        echo "data-urlencode = $(cfg_quote "j_password=$GSB_PASS")"
        echo "data-urlencode = \"submit=Giriş\""
    } | curl -s --proto "$PROTO" --max-time 10 \
        -b "$COOKIES" -c "$COOKIES" -o /dev/null -K - -w '%{redirect_url}' \
        "$PORTAL/j_spring_security_check")
    case "$loc" in
        *maksimumCihazHakkiDolu*) LOGIN_RESULT=maxcihaz ;;
        *error*|*hata*|*login*)   LOGIN_RESULT=fail; log "giriş reddedildi (TC/şifre yanlış olabilir)" ;;
        *)                        LOGIN_RESULT=ok ;;
    esac
}

# Maksimum cihaz sayfasındaki oturumları yazdırır:
#   VS <viewstate>
#   ROW <mac> <form-id> <buton-id>
parse_sessions() {
    python3 -I -c '
import sys, re, html
t = sys.stdin.read()
m = re.search(r"name=\"javax\.faces\.ViewState\"[^>]*value=\"([^\"]+)\"", t)
print("VS", html.unescape(m.group(1)) if m else "-")
for seg in re.split(r"<tr[\s>]", t):
    mac = re.search(r">\s*([0-9a-fA-F]{2}(?:[-:][0-9a-fA-F]{2}){5})\s*<", seg)
    form = re.search(r"<form id=\"([^\"]+)\"", seg)
    btn = re.search(r"<button id=\"([^\"]+)\"[^>]*data-pfconfirmcommand", seg)
    if mac and form and btn:
        print("ROW", mac.group(1).lower().replace(":", "-"), form.group(1), btn.group(1))
'
}

# Sayfadaki "End" butonunun gönderdiği PrimeFaces isteği
end_session() {  # $1=form-id  $2=buton-id  $3=viewstate
    local code
    code=$(curl -s --proto "$PROTO" --max-time 15 -b "$COOKIES" -c "$COOKIES" -o /dev/null -w '%{http_code}' \
        -H 'Faces-Request: partial/ajax' -H 'X-Requested-With: XMLHttpRequest' \
        --data-urlencode "javax.faces.partial.ajax=true" \
        --data-urlencode "javax.faces.source=$2" \
        --data-urlencode "javax.faces.partial.execute=@all" \
        --data-urlencode "javax.faces.partial.render=$1" \
        --data-urlencode "$2=$2" \
        --data-urlencode "$1=$1" \
        --data-urlencode "javax.faces.ViewState=$3" \
        "$PORTAL/maksimumCihazHakkiDolu.html")
    [[ "$code" == "200" ]]
}

ask_user() {  # $1=diğer cihazın MAC'i
    command -v zenity >/dev/null || return 1
    zenity --question --title="GSB WiFi" --width=380 --timeout=120 \
        --ok-label="Sonlandır ve geç" --cancel-label="Hayır" \
        --text="GSB'de başka bir cihaz bağlı (MAC: $1).\nAynı anda yalnızca bir cihaz bağlanabiliyor.\n\nO cihazın oturumunu kapatıp bu bilgisayara geçeyim mi?" 2>/dev/null
}

SKIP_UNTIL=0
handle_max_devices() {
    if ! curl -s --proto "$PROTO" --max-time 10 -b "$COOKIES" -c "$COOKIES" -o "$MAXPAGE" \
        "$PORTAL/maksimumCihazHakkiDolu.html"; then
        log "maksimum cihaz sayfası açılamadı"; return 1
    fi
    local vs="" me mac form btn ended=0 kind
    me=$(own_mac)
    while read -r kind mac form btn; do
        if [[ "$kind" == VS ]]; then vs=$mac; continue; fi
        if [[ "$mac" == "$me" ]]; then
            log "bu bilgisayarın eski oturumu kalmış, sonlandırılıyor"
        else
            if (( $(date +%s) < SKIP_UNTIL )); then return 1; fi
            log "başka bir cihaz bağlı ($mac), kullanıcıya soruluyor"
            if ! ask_user "$mac" </dev/null; then
                SKIP_UNTIL=$(( $(date +%s) + ASK_PAUSE ))
                notify "Diğer cihaz bağlı kalıyor. $((ASK_PAUSE / 60)) dakika sonra tekrar sorulacak."
                return 1
            fi
        fi
        if end_session "$form" "$btn" "$vs" </dev/null; then ended=1; log "oturum sonlandırıldı ($mac)"
        else log "oturum sonlandırılamadı ($mac)"; fi
    done < <(parse_sessions <"$MAXPAGE")

    if (( ended == 0 )); then
        log "sonlandırılacak oturum bulunamadı (sayfa: $MAXPAGE)"; return 1
    fi
    # Portal "oturumun kapanması zaman alabilir" diyor: birkaç kez dene
    local i
    for i in 1 2 3 4 5 6; do
        sleep 5
        portal_login
        [[ "$LOGIN_RESULT" == ok ]] && return 0
    done
    return 1
}

main() {
    if [[ "$1" == "stop" ]]; then
        local pids p
        pids=$(pgrep -f "bash .*gsb-wifi\.sh run")
        if [[ -z "$pids" ]]; then echo "Çalışmıyordu."; exit 0; fi
        for p in $pids; do pkill -P "$p"; kill "$p"; done   # alt süreçlerle birlikte
        notify "Durduruldu"
        exit 0
    fi

    # Arka plana at: terminal kapansa da çalışmaya devam etsin
    if [[ "$1" != "run" ]]; then
        nohup bash "$(readlink -f "$0")" run >/dev/null 2>&1 &
        exit 0
    fi

    # Aynı anda tek kopya çalışsın. Az önce durdurulan kopyanın alt süreçleri
    # kilidi birkaç saniye tutabilir, o yüzden biraz bekle.
    exec 9>"$LOCK"
    flock -w 20 9 || exit 0

    if [[ ! -r "$CONF" ]]; then
        notify "Bilgi dosyası yok: $CONF (önce install.sh çalıştır)"
        exit 1
    fi
    # shellcheck disable=SC1090
    source "$CONF"

    notify "Başladı, bağlantı izleniyor"
    local was_online=0
    while true; do
        nmcli radio wifi on >/dev/null 2>&1

        if ! on_gsb; then
            was_online=0
            nmcli con up id "$SSID" >/dev/null 2>&1 || { sleep "$INTERVAL"; continue; }
            sleep 3
        fi

        if online; then
            [[ $was_online == 0 ]] && notify "İnternete bağlı ✓"
            was_online=1
        else
            was_online=0
            log "internet yok, portal girişi deneniyor"
            portal_login
            if [[ "$LOGIN_RESULT" == maxcihaz ]]; then
                log "portal: maksimum cihaz sınırı dolu"
                handle_max_devices
            fi
            sleep 3
            if online; then notify "Portal girişi yapıldı ✓"; was_online=1; fi
        fi

        sleep "$INTERVAL"
    done
}

# Kaynak olarak yüklenirse (test) çalıştırma, doğrudan çağrılırsa çalıştır
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
