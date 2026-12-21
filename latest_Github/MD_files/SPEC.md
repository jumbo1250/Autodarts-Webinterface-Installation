# Technische Spezifikation – Autodarts Webpanel

> ⚠️ **NUR im Ordner `latest_Github/` bearbeiten.** VS Code / KI-Assistenten dürfen niemals in `latest/` oder anderen Ordnern Dateien ändern. Details: siehe AGENT.md.

## Architektur

```
Browser ──HTTP──> Flask (Port 80, root) ──> autodarts-web.py
                                       ──> configs/webapp/blueprints/
                                       ──> configs/webapp/modules/
```

Flask läuft ohne `User=` direkt als root (Port 80 ohne authbind).  
`sys.path.insert(0, .../configs)` ermöglicht `from webapp.config import *`.

## Hauptdateien

| Datei | Zweck |
|-------|-------|
| `autodarts-web.py` | Flask-App, ~10.000 Zeilen, alle Routes + Hilfsfunktionen |
| `configs/webapp/config.py` | Konstanten, Pfade, Feature-Flags |
| `configs/webapp/blueprints/` | Aufgeteilte Blueprint-Module (camera, wifi, audio …) |
| `configs/webapp/modules/` | Business-Logik je Bereich |
| `autodarts-button-led.py` | GPIO: Taster (BCM 17) + LED (BCM 27), Restart/Shutdown/AP-Toggle |
| `autodarts-webpanel-update.sh` | Update-Script (lädt Files von GitHub, installiert Service) |
| `webpanel_AP_apply.sh` | AP-Internet-Sharing: nftables NAT + NM-Dispatcher |
| `autodarts-pi3-setup.sh` | Einmal-Ersteinrichtung für frischen Pi |

## Systemdienste

| Service | Typ | Beschreibung |
|---------|-----|-------------|
| `autodarts-web.service` | simple, root | Flask Webpanel Port 80 |
| `gpio-autodarts-button.service` | simple, root | GPIO Button + LED |
| `webpanel_AP.service` | oneshot | AP-Internet-Sharing beim Boot |

## Netzwerk-Architektur (AP-Modus)

### Layer 1 – NetworkManager
```
NM-Connection: Autodarts-AP
  type: wifi, mode: ap, band: bg
  ipv4.method: shared          → startet dnsmasq (DHCP/DNS für Clients)
  ipv4.addresses: 10.77.0.1/24
  ipv6.method: disabled        → PFLICHT, sonst blockiert NM den Autostart
  wifi-sec: WPA2-PSK
```

### Layer 2 – nftables NAT (`webpanel_AP_apply.sh`)
```
wlan_ap → wlan0/eth0: forward + masquerade
pick_best_ap_channel(): Uplink ch 1-5 → AP ch 11, ch 6-13 → AP ch 1
```

### udev-Regel (Pi 3/4/5 universell)
```
DRIVERS=="brcmfmac" → NAME="wlan_ap"
```
Kein MAC-Matching nötig – gilt für alle Pi-Modelle.

## Benutzer

| User | UID | Home | Zweck |
|------|-----|------|-------|
| `peter` | 1000 | /home/peter | Haupt-Linux-User |
| `Autodart` | 1000 | /home/peter | Alias-User (eigenes Passwort), gleiches Home + UID |

`Autodart` (ohne „s", Passwort `Autodarts1234`) wird vom Updater automatisch angelegt falls nicht vorhanden – reiner UID-Alias auf `peter`.

## Pi-Modell-Erkennung

```python
get_pi_model_name()   # liest /proc/device-tree/model
is_pi5_model(model)   # "Raspberry Pi 5" in model
```
(`is_pi4_model` existiert nicht mehr – der Pi‑4-Sonderweg wurde entfernt.)

## Headless-Modus (nur Pi 5)

Der Webpanel-Headless-Toggle (`apply_pi5_headless_mode()`) ist **ausschließlich für den Pi 5**. Pi 3/4 laufen ohnehin headless und haben keinen Toggle.

### Pi 5
- **AN:** `video=HDMI-A-1:1920x1080@60D` in `/boot/firmware/cmdline.txt` + `raspi-config B4`
- **AUS:** Token entfernen (raspi-config B2 wird NICHT aufgerufen – Pi 5 läuft als reiner Web-Server ohne Desktop)

### Pi 4 Monitor-Modus – ENTFERNT
Der frühere Pi‑4 Monitor-/Headless-Toggle inkl. automatischer USB-Fixes wurde **entfernt**. Grund: Der gesetzte Parameter `usb_max_current_enable=1` ist ein Pi‑5-Key, der auf dem Pi 4 USB-Port-Probleme verursachte. Nicht erneut einbauen (korrekter Pi‑4-Key wäre `max_usb_current=1`).

## Update-Flow

```
autodarts-webpanel-update.sh
  ├── Versionsprüfung (version.txt)
  ├── Download FILES[] von GitHub raw
  ├── webpanel.zip entpacken → /usr/local/bin/
  └── run_ap_internet_fix_if_present() → fix_ap_internet_sharing_v3.sh
```

## Wichtige Pfade

| Pfad | Inhalt |
|------|--------|
| `/usr/local/bin/` | Alle Webpanel-Dateien |
| `/usr/local/bin/configs/webapp/` | Blueprints & Config |
| `/etc/systemd/system/autodarts-web.service` | Service-Definition |
| `/etc/systemd/system/gpio-autodarts-button.service` | GPIO-Service |
| `/etc/NetworkManager/system-connections/Autodarts-AP.nmconnection` | AP-Verbindung |
| `/var/log/autodarts_webpanel_update.log` | Update-Log |
| `/boot/firmware/cmdline.txt` | Kernel-Parameter (Pi 5 Headless-Token) |
| `/boot/firmware/config.txt` | Hardware-Konfiguration |
