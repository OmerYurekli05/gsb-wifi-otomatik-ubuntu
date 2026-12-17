#!/usr/bin/env bash
# Oto WiFi Giriş: yurt (GSBWIFI) ve okul (CU-WiFi) ağlarına otomatik bağlanır,
# giriş sayfasını doldurur, bağlantı koparsa yeniden bağlanır.
#   oto-wifi.sh        -> başlat (zaten çalışıyorsa bir şey yapmaz)
#   oto-wifi.sh stop   -> durdur

CONF_DIR="$HOME/.config/oto-wifi"           # gsb ve cu dosyaları: kullanıcı adı ve şifre
PROTO="=https"                               # portallara yalnızca HTTPS
CHECK_URL="http://connectivitycheck.gstatic.com/generate_204"
INTERVAL=15                                  # kaç saniyede bir kontrol
ASK_PAUSE=600                                # "Hayır" denirse kaç saniye tekrar sorulmasın
RUN_DIR="${XDG_RUNTIME_DIR:-/tmp}"
LOCK="$RUN_DIR/oto-wifi.lock"
LOG="$RUN_DIR/oto-wifi.log"
COOKIES="$RUN_DIR/oto-wifi.cookies"
MAXPAGE="$RUN_DIR/oto-wifi-maxcihaz.html"

# Bilinen ağlar: SSID -> profil. Bağlı değilken bu sırayla aranır.
declare -A PROFILE=([GSBWIFI]=gsb [CU-WiFi]=cu)
declare -A TITLE=([gsb]="GSB" [cu]="CU")
KNOWN_ORDER=(GSBWIFI CU-WiFi)

GSB_PORTAL="https://wifi.gsb.gov.tr"
CU_PORTAL="https://netlogin.cu.edu.tr:8090"
CU_LIVE_EVERY=180                            # portal sayfası da 180 sn'de bir "live" gönderir

log()    { echo "$(date '+%H:%M:%S') $*" >>"$LOG"; }
notify() { log "$*"; notify-send -a "Oto WiFi" "Oto WiFi" "$*" 2>/dev/null; }

has_creds()    { [[ -r "$CONF_DIR/$1" ]]; }
# shellcheck disable=SC1090
load_creds()   { source "$CONF_DIR/$1"; }
current_ssid() { nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes:' | head -1 | cut -d: -f2-; }
online()       { [[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "$CHECK_URL")" == "204" ]]; }
now()          { date +%s; }
ms()           { date +%s%3N; }

# Hiçbir ağa bağlı değilken: görünen ilk bilinen ağa bağlan
connect_known() {
    local visible s
    visible=$(nmcli -t -f SSID dev wifi list 2>/dev/null)
    for s in "${KNOWN_ORDER[@]}"; do
        has_creds "${PROFILE[$s]}" || continue
        grep -qxF -- "$s" <<<"$visible" || continue
        nmcli con up id "$s" >/dev/null 2>&1 && return 0
    done
    return 1
}

# Bu bilgisayarın WiFi MAC adresi, GSB portalının yazdığı biçimde (aa-bb-cc-dd-ee-ff)
own_mac() {
    local dev
    dev=$(nmcli -t -f DEVICE,TYPE dev 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}')
    [[ -n "$dev" ]] && tr 'A-F:' 'a-f-' <"/sys/class/net/$dev/address"
}

# curl yapılandırma dosyası için tırnak kaçışı
cfg_quote() { local s=${1//\\/\\\\}; s=${s//\"/\\\"}; printf '"%s"' "$s"; }

# ---------------------------------------------------------------- GSB (yurt)
# Giriş yapar. LOGIN_RESULT: ok | maxcihaz | fail
gsb_login() {
    LOGIN_RESULT=fail
    load_creds gsb
    rm -f "$COOKIES"
    # Sertifika doğrulaması AÇIK: sahte bir "GSBWIFI" ağı bilgileri alamaz.
    if ! curl -s --proto "$PROTO" --max-time 10 -c "$COOKIES" -o /dev/null "$GSB_PORTAL/"; then
        log "GSB: portal açılamadı ya da sertifikası geçersiz, giriş yapılmadı"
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
        "$GSB_PORTAL/j_spring_security_check")
    case "$loc" in
        *maksimumCihazHakkiDolu*) LOGIN_RESULT=maxcihaz ;;
        *error*|*hata*|*login*)   log "GSB: giriş reddedildi (TC/şifre yanlış olabilir)" ;;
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
        "$GSB_PORTAL/maksimumCihazHakkiDolu.html")
    [[ "$code" == "200" ]]
}

ask_user() {  # $1=diğer cihazın MAC'i
    command -v zenity >/dev/null || return 1
    zenity --question --title="Oto WiFi" --width=380 --timeout=120 \
        --ok-label="Sonlandır ve geç" --cancel-label="Hayır" \
        --text="GSB'de başka bir cihaz bağlı (MAC: $1).\nAynı anda yalnızca bir cihaz bağlanabiliyor.\n\nO cihazın oturumunu kapatıp bu bilgisayara geçeyim mi?" 2>/dev/null
}

SKIP_UNTIL=0
handle_max_devices() {
    if ! curl -s --proto "$PROTO" --max-time 10 -b "$COOKIES" -c "$COOKIES" -o "$MAXPAGE" \
        "$GSB_PORTAL/maksimumCihazHakkiDolu.html"; then
        log "GSB: maksimum cihaz sayfası açılamadı"; return 1
    fi
    local vs="" me mac form btn ended=0 kind
    me=$(own_mac)
    while read -r kind mac form btn; do
        if [[ "$kind" == VS ]]; then vs=$mac; continue; fi
        if [[ "$mac" == "$me" ]]; then
            log "GSB: bu bilgisayarın eski oturumu kalmış, sonlandırılıyor"
        else
            if (( $(now) < SKIP_UNTIL )); then return 1; fi
            log "GSB: başka bir cihaz bağlı ($mac), kullanıcıya soruluyor"
            if ! ask_user "$mac" </dev/null; then
                SKIP_UNTIL=$(( $(now) + ASK_PAUSE ))
                notify "Diğer cihaz bağlı kalıyor. $((ASK_PAUSE / 60)) dakika sonra tekrar sorulacak."
                return 1
            fi
        fi
        if end_session "$form" "$btn" "$vs" </dev/null; then ended=1; log "GSB: oturum sonlandırıldı ($mac)"
        else log "GSB: oturum sonlandırılamadı ($mac)"; fi
    done < <(parse_sessions <"$MAXPAGE")

    if (( ended == 0 )); then
        log "GSB: sonlandırılacak oturum bulunamadı (sayfa: $MAXPAGE)"; return 1
    fi
    # Portal "oturumun kapanması zaman alabilir" diyor: birkaç kez dene
    local i
    for i in 1 2 3 4 5 6; do
        sleep 5
        gsb_login
        [[ "$LOGIN_RESULT" == ok ]] && return 0
    done
    return 1
}

# ---------------------------------------------------------------- CU (okul, Sophos)
CU_LAST_LIVE=0
CU_LIVE_ON=1                                 # portal live_off derse kapatılır

# Sophos/Cyberoam yanıtından bir etiketin değerini al (<x><![CDATA[...]]></x> ya da <x>...</x>)
xml_tag() { sed -n "s/.*<$1>\(<!\[CDATA\[\)\{0,1\}\([^]<]*\).*/\2/p" | head -1; }

cu_login() {
    LOGIN_RESULT=fail
    load_creds cu
    local user=${CU_USER//\'/\'\'} resp status msg   # portalın kendi JS'i de ' -> '' yapar
    # Sertifika doğrulaması AÇIK; kullanıcı adı ve şifre stdin'den verilir.
    if ! resp=$({
        echo "data-urlencode = $(cfg_quote "username=$user")"
        echo "data-urlencode = $(cfg_quote "password=$CU_PASS")"
        echo "data = \"mode=191&a=$(ms)&producttype=0\""
    } | curl -s --proto "$PROTO" --max-time 20 -K - "$CU_PORTAL/login.xml"); then
        log "CU: portala ulaşılamadı ya da sertifikası geçersiz, giriş yapılmadı"
        return 1
    fi
    resp=${resp//$'\n'/}
    status=$(xml_tag status <<<"$resp")
    if [[ "$status" == LIVE ]]; then
        LOGIN_RESULT=ok; CU_LAST_LIVE=$(now)
    else
        msg=$(xml_tag message <<<"$resp")
        [[ -n "$CU_USER" ]] && msg=${msg//"$CU_USER"/***}
        log "CU: giriş reddedildi (${status:-yanıt yok}): ${msg:0:160}"
    fi
}

# Oturumu canlı tut. Dönüş: 0 = tamam, 1 = portal yeniden giriş istiyor,
# 2 = bilinmiyor, 3 = portalda canlı tutma kapalı (live_off), gerek yok
cu_live() {
    load_creds cu
    local user resp
    user=$(printf '%s' "$CU_USER" | tr '[:upper:]' '[:lower:]')
    resp=$({
        echo "get"
        echo "data = \"mode=192\""
        echo "data-urlencode = $(cfg_quote "username=$user")"
        echo "data = \"a=$(ms)&producttype=0\""
    } | curl -s --proto "$PROTO" --max-time 20 -K - "$CU_PORTAL/live") || return 2
    CU_LAST_LIVE=$(now)
    case "$(xml_tag ack <<<"${resp//$'\n'/}")" in
        ack)              return 0 ;;
        nack|login_again) return 1 ;;
        live_off)         return 3 ;;
        *)                return 2 ;;
    esac
}

# ---------------------------------------------------------------- ana döngü
main() {
    if [[ "$1" == "stop" ]]; then
        local pids p
        pids=$(pgrep -f "bash .*oto-wifi\.sh run")
        if [[ -z "$pids" ]]; then echo "Çalışmıyordu."; exit 0; fi
        for p in $pids; do pkill -P "$p"; kill "$p" 2>/dev/null; done   # alt süreçlerle birlikte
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

    if ! has_creds gsb && ! has_creds cu; then
        notify "Giriş bilgisi yok: önce install.sh çalıştır"
        exit 1
    fi

    notify "Başladı, bağlantı izleniyor"
    local was_online=0 last_ssid="-" ssid p rc
    while true; do
        nmcli radio wifi on >/dev/null 2>&1
        ssid=$(current_ssid)

        if [[ -z "$ssid" ]]; then
            was_online=0
            if connect_known; then sleep 3; ssid=$(current_ssid); fi
            [[ -z "$ssid" ]] && { sleep "$INTERVAL"; continue; }
        fi

        p=${PROFILE[$ssid]:-}
        if [[ "$ssid" != "$last_ssid" ]]; then
            was_online=0; last_ssid=$ssid
            if [[ -z "$p" ]]; then log "tanımadığım bir ağ, dokunulmuyor"
            elif ! has_creds "$p"; then log "${TITLE[$p]}: giriş bilgisi yok, dokunulmuyor"; fi
        fi
        # Ev, hotspot gibi başka ağlara ya da bilgisi girilmemiş ağa dokunma
        if [[ -z "$p" ]] || ! has_creds "$p"; then sleep "$INTERVAL"; continue; fi

        if online; then
            [[ $was_online == 0 ]] && notify "${TITLE[$p]}: İnternete bağlı ✓"
            was_online=1
            if [[ "$p" == cu ]] && (( CU_LIVE_ON )) && (( $(now) - CU_LAST_LIVE >= CU_LIVE_EVERY )); then
                cu_live; rc=$?
                if (( rc == 1 )); then log "CU: portal yeniden giriş istedi"; cu_login; fi
                if (( rc == 3 )); then CU_LIVE_ON=0; log "CU: portalda canlı tutma kapalı, gerek yok"; fi
            fi
        else
            was_online=0
            log "${TITLE[$p]}: internet yok, portal girişi deneniyor"
            "${p}_login"
            if [[ "$p" == gsb && "$LOGIN_RESULT" == maxcihaz ]]; then
                log "GSB: maksimum cihaz sınırı dolu"
                handle_max_devices
            fi
            sleep 3
            if online; then notify "${TITLE[$p]}: Portal girişi yapıldı ✓"; was_online=1; fi
        fi

        sleep "$INTERVAL"
    done
}

# Kaynak olarak yüklenirse (test) çalıştırma, doğrudan çağrılırsa çalıştır
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
