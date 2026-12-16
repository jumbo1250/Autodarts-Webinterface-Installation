#!/usr/bin/env bash
# =============================================================================
#  Autodarts Webpanel – Raspberry Pi Headless Ersteinrichtung
#  Unterstützt: Pi 3B/3B+, Pi 4 (headless), Pi 5 (headless)
#  Betriebssystem: Raspberry Pi OS Bookworm (32-bit oder 64-bit, Lite empfohlen)
#
#  Aufruf (auf dem Pi):
#    sudo bash autodarts-pi3-setup.sh
#
#  Oder direkt per SSH:
#    curl -fsSL https://raw.githubusercontent.com/jumbo1250/Autodarts-Webinterface-Installation/main/latest/autodarts-pi3-setup.sh | sudo bash
# =============================================================================
set -euo pipefail

# =============================================================================
# KONFIGURATION – hier vor dem Ausführen prüfen / anpassen
# =============================================================================
AUTODARTS_USER="peter"          # Pi-Benutzer (muss bereits existieren)
HOSTNAME_NEW="AutodartsServer"  # Hostname des Pi

AP_SSID="Autodartsinstall1"     # WLAN-Name des Autodarts-AccessPoints
AP_PASSWORD="Autodarts1234"     # WPA2-Passwort des APs (mindestens 8 Zeichen)
AP_IP="10.77.0.1"               # IP des Pi im AP-Netz (Gateway für Clients)
AP_CHANNEL="1"                  # Startkanal (wird automatisch angepasst)
AP_CONN="Autodarts-AP"          # NM-Verbindungsname (nicht ändern)
AP_IF="wlan_ap"                 # Interface-Name (nicht ändern)

REPO_RAW="https://raw.githubusercontent.com/jumbo1250/Autodarts-Webinterface-Installation/main/latest"

# =============================================================================
LIB_DIR="/usr/local/lib/autodarts"
BIN_DIR="/usr/local/bin"
STATE_DIR="/var/lib/autodarts"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
step()  { echo -e "\n${BLUE}══════════════════════════════════════════════${NC}"; echo -e "${GREEN}▶ ${1}${NC}"; }
warn()  { echo -e "  ${YELLOW}⚠  ${1}${NC}"; }
ok()    { echo -e "  ${GREEN}✓  ${1}${NC}"; }
info()  { echo -e "     ${1}"; }
die()   { echo -e "\n${RED}✗ FEHLER: ${1}${NC}" >&2; exit 1; }

# =============================================================================
# 0 – Voraussetzungen
# =============================================================================
step "Prüfe Voraussetzungen"
[[ "$(id -u)" == "0" ]]                      || die "Muss als root/sudo ausgeführt werden."
id "${AUTODARTS_USER}" &>/dev/null           || die "Benutzer '${AUTODARTS_USER}' existiert nicht. Zuerst mit dem Raspberry Pi Imager anlegen."
command -v nmcli >/dev/null 2>&1             || die "NetworkManager (nmcli) nicht gefunden. Raspberry Pi OS Bookworm wird erwartet."
command -v python3 >/dev/null 2>&1           || die "python3 nicht gefunden."
[[ ${#AP_PASSWORD} -ge 8 ]]                  || die "AP_PASSWORD muss mindestens 8 Zeichen haben."
ok "Alle Voraussetzungen erfüllt"

AUTODARTS_USER_HOME="$(getent passwd "${AUTODARTS_USER}" | cut -d: -f6)"
info "Benutzer-Home: ${AUTODARTS_USER_HOME}"

# =============================================================================
# 1 – Systempakete
# =============================================================================
step "Installiere Systempakete"
apt-get update -qq
apt-get install -y --no-install-recommends \
  python3 python3-flask python3-requests \
  nftables iw \
  curl wget unzip \
  avahi-daemon libnss-mdns \
  2>/dev/null
ok "Pakete installiert"

# =============================================================================
# 2 – Verzeichnisstruktur
# =============================================================================
step "Verzeichnisse anlegen"
mkdir -p "${LIB_DIR}" "${BIN_DIR}" "${STATE_DIR}"
mkdir -p "${AUTODARTS_USER_HOME}/autodarts-data"
chmod 777 "${BIN_DIR}" "${STATE_DIR}" "${AUTODARTS_USER_HOME}/autodarts-data"
ok "Verzeichnisse angelegt"

# =============================================================================
# 3 – Autodart-Alias-Benutzer (gleiche UID wie peter, gleiches Home)
#     Autodarts läuft als dieser Alias-User, damit Dienste den richtigen
#     UID-Kontext haben ohne root zu sein.
# =============================================================================
step "Autodart-Benutzer-Alias einrichten"
AD_UID="$(id -u "${AUTODARTS_USER}")"
AD_GID="$(id -g "${AUTODARTS_USER}")"

if getent passwd "Autodart" &>/dev/null; then
  ok "Autodart-Alias bereits vorhanden (UID ${AD_UID})"
else
  echo "Autodart:x:${AD_UID}:${AD_GID}::${AUTODARTS_USER_HOME}:/bin/bash" >> /etc/passwd
  ok "Autodart-Alias angelegt (UID ${AD_UID}, Home ${AUTODARTS_USER_HOME})"
fi

# =============================================================================
# 4 – udev-Regel: Onboard-WLAN → wlan_ap
#     Raspberry Pi Onboard-WLAN nutzt immer den brcmfmac-Treiber.
#     Diese Regel benennt es zuverlässig in wlan_ap um – unabhängig
#     von Modell oder MAC-Adresse. Wirkt ab dem nächsten Reboot.
# =============================================================================
step "udev-Regel: Onboard-WLAN → wlan_ap"
UDEV_FILE="/etc/udev/rules.d/70-persistent-wlan-names.rules"
if [[ -f "${UDEV_FILE}" ]]; then
  ok "udev-Regel bereits vorhanden"
else
  cat > "${UDEV_FILE}" <<'EOF'
# Onboard-WLAN (brcmfmac) wird immer als wlan_ap benannt (AP-Interface)
SUBSYSTEM=="net", ACTION=="add", KERNEL=="wlan*", DRIVERS=="brcmfmac", NAME="wlan_ap"
EOF
  udevadm control --reload-rules
  ok "udev-Regel angelegt (wirkt nach Reboot)"
fi

# =============================================================================
# 5 – NetworkManager: WiFi PowerSave deaktivieren
#     Verhindert, dass der AP-Chip in den Schlafmodus geht und
#     Clients kurz ihre Verbindung verlieren.
# =============================================================================
step "WiFi PowerSave deaktivieren"
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/wifi-powersave-off.conf <<'EOF'
[connection]
wifi.powersave = 2
EOF
ok "WiFi PowerSave deaktiviert (global)"

# =============================================================================
# 6 – NM-Verbindung: Autodarts-AP anlegen
# =============================================================================
step "NM AP-Verbindung anlegen (SSID: ${AP_SSID})"
if nmcli connection show "${AP_CONN}" &>/dev/null; then
  ok "AP-Verbindung '${AP_CONN}' bereits vorhanden"
else
  nmcli connection add \
    type wifi \
    ifname "${AP_IF}" \
    con-name "${AP_CONN}" \
    ssid "${AP_SSID}" \
    802-11-wireless.mode ap \
    802-11-wireless.band bg \
    802-11-wireless.channel "${AP_CHANNEL}" \
    ipv4.method shared \
    ipv4.addresses "${AP_IP}/24" \
    ipv6.method disabled \
    connection.autoconnect yes \
    wifi-sec.key-mgmt wpa-psk \
    wifi-sec.psk "${AP_PASSWORD}" >/dev/null
  ok "AP-Verbindung '${AP_CONN}' angelegt"
  info "SSID: ${AP_SSID}  |  Passwort: ${AP_PASSWORD}  |  IP: ${AP_IP}"
fi

# =============================================================================
# 7 – NM-Dispatcher: 91-webpanel_AP (NAT-Trigger beim Interface-Wechsel)
# =============================================================================
step "NM-Dispatcher 91-webpanel_AP installieren"
DISPATCHER_DIR="/etc/NetworkManager/dispatcher.d"
mkdir -p "${DISPATCHER_DIR}"
curl -fsSL "${REPO_RAW}/91-webpanel_AP" -o "${DISPATCHER_DIR}/91-webpanel_AP"
chmod 755 "${DISPATCHER_DIR}/91-webpanel_AP"
ok "91-webpanel_AP installiert"

# =============================================================================
# 8 – webpanel_AP_apply.sh (NAT/Forwarding + Kanal-Watcher)
# =============================================================================
step "webpanel_AP_apply.sh installieren"
curl -fsSL "${REPO_RAW}/webpanel_AP_apply.sh" -o "${LIB_DIR}/webpanel_AP_apply.sh"
chmod 755 "${LIB_DIR}/webpanel_AP_apply.sh"
ok "webpanel_AP_apply.sh installiert"

# =============================================================================
# 9 – systemd: webpanel_AP.service (NAT-Setup beim Boot)
# =============================================================================
step "webpanel_AP.service anlegen"
cat > /etc/systemd/system/webpanel_AP.service <<EOF
[Unit]
Description=Autodarts Webpanel AP NAT/Forwarding Setup
After=network-online.target NetworkManager.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${LIB_DIR}/webpanel_AP_apply.sh

[Install]
WantedBy=multi-user.target
EOF
ok "webpanel_AP.service angelegt"

# =============================================================================
# 10 – ip_forward persistent aktivieren (für NAT-Weiterleitung)
# =============================================================================
step "IP-Forwarding aktivieren"
SYSCTL_FILE="/etc/sysctl.d/99-autodarts.conf"
grep -q "net.ipv4.ip_forward" "${SYSCTL_FILE}" 2>/dev/null || \
  echo "net.ipv4.ip_forward=1" > "${SYSCTL_FILE}"
sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
ok "IP-Forwarding aktiviert"

# =============================================================================
# 11 – Avahi konfigurieren
#      Avahi soll nur auf wlan_ap hören → WLED-Geräte im AP-Netz
#      bekommen korrekte .local-Namensauflösung.
#      eth0 und wlan0 werden explizit ausgeschlossen.
# =============================================================================
step "Avahi konfigurieren (wlan_ap only)"
AVAHI_CONF="/etc/avahi/avahi-daemon.conf"
if [[ -f "${AVAHI_CONF}" ]]; then
  python3 - "${AVAHI_CONF}" <<'PY'
import re, sys
path = sys.argv[1]
with open(path) as f:
    content = f.read()
# Bestehende allow/deny-Zeilen ersetzen
content = re.sub(r'^#?\s*allow-interfaces=.*$', 'allow-interfaces=wlan_ap', content, flags=re.M)
content = re.sub(r'^#?\s*deny-interfaces=.*$',  'deny-interfaces=eth0,wlan0', content, flags=re.M)
# Falls noch nicht vorhanden: im [server]-Block einfügen
if 'allow-interfaces' not in content:
    content = content.replace('[server]',
        '[server]\nallow-interfaces=wlan_ap\ndeny-interfaces=eth0,wlan0', 1)
with open(path, 'w') as f:
    f.write(content)
print("OK")
PY
  ok "Avahi konfiguriert (allow: wlan_ap / deny: eth0, wlan0)"
else
  warn "avahi-daemon.conf nicht gefunden – Avahi ggf. manuell konfigurieren"
fi

# =============================================================================
# 12 – Hostname setzen + cloud-init sperren
# =============================================================================
step "Hostname setzen: ${HOSTNAME_NEW}"
hostnamectl set-hostname "${HOSTNAME_NEW}"

# cloud-init verhindert dass der Hostname nach Reboot zurückgesetzt wird
if [[ -d /etc/cloud ]]; then
  mkdir -p /etc/cloud/cloud.cfg.d
  CLOUDINIT_FILE="/etc/cloud/cloud.cfg.d/99-autodarts.cfg"
  grep -q "preserve_hostname" "${CLOUDINIT_FILE}" 2>/dev/null || \
    echo "preserve_hostname: true" > "${CLOUDINIT_FILE}"
  ok "cloud-init preserve_hostname gesetzt"
fi
ok "Hostname gesetzt: ${HOSTNAME_NEW}"

# =============================================================================
# 13 – Alte NM-Verbindungen aufräumen
#      Pi OS Bookworm legt manchmal "Preconfigured connection …"-Verbindungen
#      an die mit wlan_ap / wlan0 kollidieren können.
# =============================================================================
step "Veraltete NM-Verbindungen aufräumen"
while IFS= read -r conn; do
  [[ -z "${conn}" ]] && continue
  nmcli connection delete id "${conn}" >/dev/null 2>&1 && \
    info "entfernt: ${conn}" || true
done < <(nmcli -t -f NAME connection show 2>/dev/null | grep -Ei "^Preconfigured" || true)
ok "NM-Verbindungen aufgeräumt"

# =============================================================================
# 14 – autodarts-web.service anlegen
#      Läuft absichtlich als root (kein User=) damit Flask Port 80 binden kann.
# =============================================================================
step "autodarts-web.service anlegen"
cat > /etc/systemd/system/autodarts-web.service <<EOF
[Unit]
Description=Autodarts Webpanel
After=network.target

[Service]
Type=simple
WorkingDirectory=${BIN_DIR}
ExecStart=/usr/bin/python3 ${BIN_DIR}/autodarts-web.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
ok "autodarts-web.service angelegt (Port 80, root)"

# =============================================================================
# 14b – gpio-autodarts-button.service anlegen
#       GPIO-Zugriff erfordert root
# =============================================================================
step "gpio-autodarts-button.service anlegen"
cat > /etc/systemd/system/gpio-autodarts-button.service <<EOF
[Unit]
Description=GPIO Button for Autodarts (Restart / Shutdown / AP-Toggle)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 ${BIN_DIR}/autodarts-button-led.py
Restart=always

[Install]
WantedBy=multi-user.target
EOF
ok "gpio-autodarts-button.service angelegt"

# =============================================================================
# 15 – Webpanel von GitHub installieren
# =============================================================================
step "Webpanel-Installer laden und ausführen (FORCE=1)"
UPDATER="${BIN_DIR}/autodarts-webpanel-update.sh"
curl -fsSL "${REPO_RAW}/autodarts-webpanel-update.sh" -o "${UPDATER}"
chmod 755 "${UPDATER}"
ok "autodarts-webpanel-update.sh geladen"

echo ""
info "Starte Webpanel-Installation (kann 1-2 Minuten dauern) ..."
if FORCE=1 bash "${UPDATER}"; then
  ok "Webpanel installiert"
else
  warn "Webpanel-Update meldete Fehler – prüfe /var/log/autodarts_webpanel_update.log"
fi

# Ebenfalls den Runner laden (wird vom Webpanel für Updates verwendet)
RUNNER="${BIN_DIR}/autodarts-webpanel-update-runner.sh"
curl -fsSL "${REPO_RAW}/autodarts-webpanel-update-runner.sh" -o "${RUNNER}" 2>/dev/null && \
  chmod 755 "${RUNNER}" || true

# =============================================================================
# 16 – Dienste aktivieren
# =============================================================================
step "Dienste aktivieren"
systemctl daemon-reload
systemctl enable webpanel_AP.service autodarts-web.service gpio-autodarts-button.service

# webpanel_AP jetzt starten versuchen (wird vor Reboot ggf. fehlschlagen
# weil wlan_ap noch nicht umbenannt ist – das ist normal)
systemctl start webpanel_AP.service 2>/dev/null && \
  ok "webpanel_AP.service gestartet" || \
  warn "webpanel_AP.service konnte noch nicht starten (normal vor Reboot – wlan_ap existiert erst nach Reboot)"

# autodarts-web.service starten
systemctl start autodarts-web.service 2>/dev/null && \
  ok "autodarts-web.service gestartet" || \
  warn "autodarts-web.service konnte nicht starten – prüfe nach Reboot"

# gpio-autodarts-button.service starten
systemctl start gpio-autodarts-button.service 2>/dev/null && \
  ok "gpio-autodarts-button.service gestartet" || \
  warn "gpio-autodarts-button.service konnte nicht starten – GPIO verfügbar?"

# =============================================================================
# 17 – Abschluss
# =============================================================================
echo ""
echo -e "${GREEN}"
echo "======================================================================"
echo " SETUP ABGESCHLOSSEN"
echo "======================================================================"
echo -e "${NC}"
echo " Nächster Schritt: Pi neu starten"
echo ""
echo "   sudo reboot"
echo ""
echo " Nach dem Reboot:"
echo ""
echo "   WLAN-AP     ${AP_SSID}"
echo "   Passwort    ${AP_PASSWORD}"
echo ""
echo "   Webpanel im AP-Netz:   http://${AP_IP}"
echo "   Webpanel im Heimnetz:  http://${HOSTNAME_NEW}.local"
echo ""
echo " USB-WLAN-Stick (wlan0) → Heimnetz verbinden:"
echo "   Im Webpanel unter 'Netzwerk' → WLAN-Verbindung eintragen"
echo ""
echo " Autodarts installieren:"
echo "   Im Webpanel unter 'Boardmanager' → 'Autodarts installieren'"
echo "   (alternativ: sudo bash ${BIN_DIR}/autodarts-v2-migration.sh)"
echo ""
echo "======================================================================"
