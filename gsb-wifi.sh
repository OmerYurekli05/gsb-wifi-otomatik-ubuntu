#!/usr/bin/env bash
# GSBWIFI otomatik bağlanma + portal girişi (Ubuntu / NetworkManager).
# Bir kez başlatınca oturum boyunca çalışır; bağlantı koparsa tekrar bağlanır.
#   gsb-wifi.sh        -> başlat (zaten çalışıyorsa bir şey yapmaz)
#   gsb-wifi.sh stop   -> durdur

SSID="GSBWIFI"
CONF="$HOME/.config/gsb-wifi/credentials"   # içinde: GSB_USER=... ve GSB_PASS=...
PORTAL="https://wifi.gsb.gov.tr"
CHECK_URL="http://connectivitycheck.gstatic.com/generate_204"
INTERVAL=15                                  # kaç saniyede bir kontrol
RUN_DIR="${XDG_RUNTIME_DIR:-/tmp}"
LOCK="$RUN_DIR/gsb-wifi.lock"
LOG="$RUN_DIR/gsb-wifi.log"
COOKIES="$RUN_DIR/gsb-wifi.cookies"

notify() { echo "$(date '+%H:%M:%S') $*" >>"$LOG"; notify-send -a "GSB WiFi" "GSB WiFi" "$*" 2>/dev/null; }

if [[ "$1" == "stop" ]]; then
    if pkill -f "bash .*gsb-wifi\.sh run"; then notify "Durduruldu"; else echo "Çalışmıyordu."; fi
    exit 0
fi

# Arka plana at: terminal kapansa da çalışmaya devam etsin
if [[ "$1" != "run" ]]; then
    nohup bash "$(readlink -f "$0")" run >/dev/null 2>&1 &
    exit 0
fi

# Aynı anda tek kopya çalışsın
exec 9>"$LOCK"
flock -n 9 || exit 0

if [[ ! -r "$CONF" ]]; then
    notify "Bilgi dosyası yok: $CONF (önce install.sh çalıştır)"
    exit 1
fi
# shellcheck disable=SC1090
source "$CONF"

on_gsb() { [[ "$(nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes:' | cut -d: -f2-)" == "$SSID" ]]; }
online() { [[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$CHECK_URL")" == "204" ]]; }

# curl yapılandırma dosyası için tırnak kaçışı
cfg_quote() { local s=${1//\\/\\\\}; s=${s//\"/\\\"}; printf '"%s"' "$s"; }

portal_login() {
    rm -f "$COOKIES"
    # Sertifika doğrulaması AÇIK: sahte bir "GSBWIFI" ağı bilgileri alamaz.
    if ! curl -s --proto '=https' --max-time 10 -c "$COOKIES" -o /dev/null "$PORTAL/"; then
        echo "$(date '+%H:%M:%S') portal açılamadı ya da sertifikası geçersiz, giriş yapılmadı" >>"$LOG"
        return 1
    fi
    # TC ve şifre komut satırına değil stdin'e yazılır (ps ile görünmez).
    {
        echo "data-urlencode = $(cfg_quote "j_username=$GSB_USER")"
        echo "data-urlencode = $(cfg_quote "j_password=$GSB_PASS")"
        echo "data-urlencode = \"submit=Giriş\""
    } | curl -s --proto '=https' --max-redirs 0 --max-time 10 \
        -b "$COOKIES" -c "$COOKIES" -o /dev/null -K - \
        "$PORTAL/j_spring_security_check"
}

notify "Başladı, bağlantı izleniyor"
was_online=0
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
        echo "$(date '+%H:%M:%S') internet yok, portal girişi deneniyor" >>"$LOG"
        portal_login
        sleep 3
        if online; then notify "Portal girişi yapıldı ✓"; was_online=1; fi
    fi

    sleep "$INTERVAL"
done
