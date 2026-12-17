#!/usr/bin/env bash
# Oto WiFi Giriş kurulumu
#   ./install.sh                         kur / güncelle (eksik giriş bilgilerini sorar)
#   ./install.sh --kimlik-degistir gsb   yurt (GSB) bilgilerini yeniden sor
#   ./install.sh --kimlik-degistir cu    okul (CU) bilgilerini yeniden sor
#   ./install.sh --kaldir                her şeyi kaldır
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin/oto-wifi.sh"
CONF_DIR="$HOME/.config/oto-wifi"
APPS="$HOME/.local/share/applications"
DESKTOP="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"

stop_running() {  # $1 = script adı
    local p
    for p in $(pgrep -f "bash .*$1 run" || true); do pkill -P "$p" || true; kill "$p" || true; done
}

# Eski "gsb-wifi" kurulumunu kaldır, TC/şifreyi yeni yere taşı
migrate_old() {
    local old="$HOME/.config/gsb-wifi/credentials"
    stop_running 'gsb-wifi\.sh'
    if [[ -f "$old" && ! -f "$CONF_DIR/gsb" ]]; then
        mv "$old" "$CONF_DIR/gsb"
        echo "Eski GSB giriş bilgileri taşındı."
    fi
    rm -rf "$HOME/.config/gsb-wifi"
    rm -f "$HOME/.local/bin/gsb-wifi.sh" "$APPS"/gsb-wifi*.desktop "$DESKTOP"/gsb-wifi*.desktop
}

if [[ "$1" == "--kaldir" ]]; then
    stop_running 'oto-wifi\.sh'
    rm -f "$BIN" "$APPS"/oto-wifi*.desktop "$DESKTOP"/oto-wifi*.desktop
    rm -rf "$CONF_DIR"
    echo "Kaldırıldı (giriş bilgileri de silindi)."
    exit 0
fi

mkdir -p "$CONF_DIR"
chmod 700 "$CONF_DIR"
migrate_old
install -Dm755 "$DIR/oto-wifi.sh" "$BIN"

ask_creds() {  # $1=profil  $2=açıklama  $3=kullanıcı adı etiketi  $4=değişken öneki
    local f="$CONF_DIR/$1" ans U P
    if [[ -f "$f" && "$CHANGE" != "$1" ]]; then chmod 600 "$f"; return; fi
    if [[ "$CHANGE" != "$1" ]]; then
        read -rp "$2 için otomatik giriş kurulsun mu? [e/H] " ans || ans=""
        [[ "$ans" == [eEyY]* ]] || return 0
    fi
    read -rp "$3: " U || return 0
    read -rsp "Şifre (yazarken görünmez): " P || return 0; echo
    ( umask 077; printf '%s_USER=%q\n%s_PASS=%q\n' "$4" "$U" "$4" "$P" >"$f" )
    echo "$2 bilgileri kaydedildi."
}
CHANGE=""
[[ "$1" == "--kimlik-degistir" ]] && CHANGE="$2"
ask_creds gsb "Yurt WiFi'si (GSBWIFI)" "GSB kullanıcı adı (TC kimlik no)" GSB
ask_creds cu  "Okul WiFi'si (CU-WiFi)" "CU kullanıcı adı"                 CU

mkdir -p "$APPS"
make_entry() {  # $1=dosya adı  $2=görünen ad  $3=komut  $4=simge
    cat >"$APPS/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Exec=$3
Icon=$4
Terminal=false
EOF
    # Masaüstüne de koy ve çift tıklanınca çalışacak şekilde güvenilir işaretle
    if [[ -d "$DESKTOP" ]]; then
        cp "$APPS/$1.desktop" "$DESKTOP/$1.desktop"
        chmod +x "$DESKTOP/$1.desktop"
        gio set "$DESKTOP/$1.desktop" metadata::trusted true 2>/dev/null || true
    fi
}
make_entry oto-wifi      "Oto WiFi Bağlan" "$BIN"      network-wireless
make_entry oto-wifi-stop "Oto WiFi Durdur" "$BIN stop" network-wireless-disconnected

echo "Kuruldu. Masaüstündeki ya da uygulama menüsündeki 'Oto WiFi Bağlan' ile başlat."
