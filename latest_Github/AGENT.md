# AGENT – Entwicklerhinweise für KI-Assistenten

Dieses Dokument beschreibt kritische Eigenheiten und Fallstricke dieses Projekts für KI-Assistenten und neue Entwickler.

## Zwei VERSCHIEDENE Verzeichnisse

```
latest/           → GitHub Distribution (live, Pis laden davon)
latest_Github/    → Lokale Entwicklungsversion (neuere Scripts)
```

**NIEMALS** unkontrolliert zwischen beiden synchronisieren. `latest/` enthält eine andere Version von `autodarts-webpanel-update.sh` als `latest_Github/`.

## Kritische Konfiguration – AP darf NIEMALS fehlen

```bash
nmcli connection add ... ipv6.method disabled
```

Ohne `ipv6.method disabled` versucht NetworkManager IPv6 auf dem AP-Interface zu konfigurieren → AP startet nach Reboot NICHT automatisch.

## webpanel.zip vs. autodarts-web.zip

- `webpanel.zip` → wird vom Update-Script gesucht, liegt auf GitHub in `latest/`
- `autodarts-web.zip` → lokale Entwicklungskopie, komplett anderes File
- Niemals `autodarts-web.zip` als Ersatz für `webpanel.zip` kopieren

## Pi 5 Headless – cmdline.txt Token

```
video=HDMI-A-1:1920x1080@60D
```
Nur für Pi 5 (KMS/VideoCore VII). Nicht auf Pi 4 anwenden.  
Beim Deaktivieren (AUS) auf Pi 5: `raspi-config B2` wird **absichtlich NICHT** aufgerufen – der Pi 5 hat kein Desktop-Environment.

## Pi 4 Headless AUS – raspi-config B2 Warnung

Auf einigen Pi 4 Systemen setzt `raspi-config nonint do_boot_behaviour B2` **nicht** `graphical.target`. Deshalb wird `systemctl set-default graphical.target` explizit aufgerufen.

## Flask läuft als root

`autodarts-web.service` hat kein `User=`. Port 80 binding ohne authbind.  
`sys.path.insert(0, .../configs)` in Zeile 15 von `autodarts-web.py` → `from webapp.config import *` funktioniert aus `/usr/local/bin/configs/webapp/`.

## Pi-Modell-Erkennung

```python
is_pi5_model()  # "Raspberry Pi 5" in /proc/device-tree/model
is_pi4_model()  # "Raspberry Pi 4" in /proc/device-tree/model
```
Beide können gleichzeitig False sein (Pi 3, unbekannte Hardware) → Code muss das behandeln.

## Alias-User "Autodarts"

Existiert auf bestehenden Systemen als `/etc/passwd`-Eintrag mit UID 1000 (gleich wie `peter`), gleiche Home `/home/peter`. Wird beim Aktivieren des Monitor-Modus automatisch angelegt falls fehlend (`useradd -o`).

## USB auf Pi 4 mit 3 Kameras

Kameras `0bdc:2710` (SiGma Micro) antworten nicht auf viele UVC-GET_INFO-Queries (5 Sek. Timeout je Query). Das blockiert den USB-Bus beim Boot. Fix:
- `usbcore.autosuspend=-1` in `cmdline.txt`
- `usb_max_current_enable=1` in `config.txt`
- Dongle/WiFi auf Port 1 stecken (enumeriert vor Kameras)

## Service-Namen

| Was | Service-Name |
|-----|-------------|
| Webpanel | `autodarts-web.service` |
| GPIO Button | `gpio-autodarts-button.service` |
| AP-Internet | `webpanel_AP.service` |

## Update-Script Versionen

Das echte `autodarts-webpanel-update.sh` aus `latest/` hat Build-Tag `WEBPANEL-UPDATER-AUTHRESET-FILESONLY-20260806-06` und lädt `fix_ap_internet_sharing_v3.sh` nach jedem Update. Die Version in `latest_Github/` ist eine neue Entwicklungsversion mit anderem Aufbau.

## i18n-Pattern

```python
t("key.sub", "Fallback {var}", var=value)
```
Keys in `static/lang/lang_de.json` und `static/lang/lang_en.json`. Immer beide Files pflegen.

## Versionierung forcieren

```bash
# Update erzwingen + Release-Popup zurücksetzen
echo "0.0" > /usr/local/bin/version.txt
rm -f /usr/local/bin/release-info-shown.json
sudo FORCE=1 bash /usr/local/bin/autodarts-webpanel-update.sh
```
