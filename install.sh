#!/usr/bin/env bash
# Kurulum:   ./install.sh
# TC/şifre:  ./install.sh --kimlik-degistir
# Kaldırma:  ./install.sh --kaldir
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin/gsb-wifi.sh"
CONF_DIR="$HOME/.config/gsb-wifi"
APPS="$HOME/.local/share/applications"
DESKTOP="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"

if [[ "$1" == "--kaldir" ]]; then
    "$BIN" stop 2>/dev/null || true
    rm -f "$BIN" "$APPS"/gsb-wifi*.desktop "$DESKTOP"/gsb-wifi*.desktop
    rm -rf "$CONF_DIR"
    echo "Kaldırıldı (TC/şifre dosyası da silindi)."
    exit 0
fi

install -Dm755 "$DIR/gsb-wifi.sh" "$BIN"

mkdir -p "$CONF_DIR"
chmod 700 "$CONF_DIR"
if [[ ! -f "$CONF_DIR/credentials" || "$1" == "--kimlik-degistir" ]]; then
    read -rp "GSB kullanıcı adı (TC kimlik no): " U
    read -rsp "GSB şifresi (yazarken görünmez): " P; echo
    ( umask 077; printf 'GSB_USER=%q\nGSB_PASS=%q\n' "$U" "$P" >"$CONF_DIR/credentials" )
fi
chmod 600 "$CONF_DIR/credentials"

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
make_entry gsb-wifi      "GSB WiFi Bağlan" "$BIN"      network-wireless
make_entry gsb-wifi-stop "GSB WiFi Durdur" "$BIN stop" network-wireless-disconnected

echo "Kuruldu. Masaüstündeki ya da uygulama menüsündeki 'GSB WiFi Bağlan' ile başlat."
