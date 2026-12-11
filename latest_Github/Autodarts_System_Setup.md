# Autodarts Webpanel – Systemarchitektur & Pi-Einrichtung

## Überblick

Das Autodarts-Webpanel läuft auf einem Raspberry Pi als eigenständiger AccessPoint. Spieler verbinden sich direkt mit dem Pi-WLAN, das Webpanel ist unter `http://10.77.0.1` erreichbar – **kein Port im Browser nötig**, weil Flask direkt auf Port 80 läuft.

```
Spieler-Gerät  →  WLAN "Autodartsinstall1"  →  Pi (10.77.0.1)
                                                     │
                                              [autodarts-web.py]
                                              Flask root, Port 80
```

Ist der Pi zusätzlich per USB-WLAN-Stick mit dem Heimnetz verbunden, leitet er den Traffic der AP-Clients per NAT weiter.

---

## Netzwerkarchitektur

### Zwei physisch getrennte WLAN-Interfaces

| Interface | Hardware | Rolle |
|-----------|----------|-------|
| `wlan_ap` | Onboard-WLAN (Broadcom brcmfmac) | AccessPoint für Spieler |
| `wlan0` | USB-WLAN-Stick | Client im Heimnetz |

Beide Module sind getrennte Chips → `wlan_ap` kann gleichzeitig AP sein während `wlan0` im Heimnetz eingeloggt ist.

**Warum `wlan_ap` und nicht `wlan0`?**
Die udev-Regel `70-persistent-wlan-names.rules` benennt das Onboard-WLAN beim Boot zuverlässig um:
```
SUBSYSTEM=="net", ACTION=="add", KERNEL=="wlan*", DRIVERS=="brcmfmac", NAME="wlan_ap"
```
Der brcmfmac-Treiber ist auf Pi 3, 4 und 5 immer der Onboard-Chip. Der USB-Stick hat einen anderen Treiber und bleibt `wlan0`.

### Schicht 1 – NM + dnsmasq (AP-Netz + DHCP)

NetworkManager verwaltet den AP über die Verbindung `Autodarts-AP`:
- Modus: `ap`, Band: `bg` (2,4 GHz), Autostart: `yes`
- IP Pi: `10.77.0.1/24`, Methode: `shared`
- `ipv4.method shared` → NM startet automatisch **dnsmasq** als DHCP-Server
- Clients bekommen `10.77.0.x` + Gateway `10.77.0.1`

Das Webpanel ist damit unter `http://10.77.0.1` erreichbar (kein Port, weil Port 80).

### Schicht 2 – nftables NAT (Internet-Weiterleitung)

`webpanel_AP_apply.sh` wird bei jedem Interface-Ereignis aufgerufen und richtet bei Bedarf nftables-Regeln ein:
```
wlan_ap → wlan0 (forward + masquerade)
wlan_ap → eth0  (falls Ethernet vorhanden)
```
Das Script schreibt den Status in `/var/lib/autodarts/ap-internet-status.json` → Webpanel zeigt grünen/roten AP-Status.

### Kanal-Konflikt-Erkennung (Pi 3 spezifisch)

Der Pi 3 ist immer 2,4 GHz für beide Interfaces. `webpanel_AP_apply.sh` enthält einen Kanal-Watcher:
- Liest den aktuellen Kanal von `wlan0` (Heimnetz)
- Passt den AP-Kanal automatisch an um Interferenz zu minimieren
- Kanal 1–5 auf dem Dongle → AP auf 11; Kanal 6–13 → AP auf 1

---

## Dienste

| Service | Typ | Funktion |
|---------|-----|----------|
| `autodarts-web.service` | simple, root | Webpanel (Flask Port 80) |
| `webpanel_AP.service` | oneshot | NAT/Forwarding-Setup beim Boot |
| `NetworkManager.service` | (System) | WLAN-AP + Client verwalten |
| `avahi-daemon.service` | (System) | .local-Auflösung für WLED-Geräte |

**NM-Dispatcher** `/etc/NetworkManager/dispatcher.d/91-webpanel_AP`:
Wird bei `up/dhcp4-change` auf `wlan0` oder `wlan_ap` ausgelöst → startet `webpanel_AP_apply.sh` im Hintergrund.

---

## Benutzer

```
peter:x:1000:1000::/home/peter:/bin/bash
Autodart:x:1000:1000::/home/peter:/bin/bash   ← Alias, gleiche UID
```

Autodarts (der Dart-Dienst) erwartet seinen User „Autodarts" mit UID 1000. Das System hat „peter" als echten Benutzer, der Alias `Autodart` mit gleicher UID 1000 und gleichem Home ermöglicht es Autodarts trotzdem den richtigen Kontext zu finden.

---

## Verzeichnisstruktur

```
/usr/local/bin/
├── autodarts-web.py              Webpanel-Hauptscript
├── autodarts-webpanel-update.sh  Updater
├── autodarts-v2-migration.sh     Autodarts-Installer/Migrator
├── autodarts-tui-wrapper         TUI-Wrapper
├── autodarts-userctl             Benutzer-Steuerung
├── configs/                      Python-Module (webapp/)
├── templates/                    Jinja2 HTML-Templates
├── static/                       CSS/JS/Icons
└── theme/                        Theme-Dateien

/usr/local/lib/autodarts/
├── webpanel_AP_apply.sh          NAT/AP-Script
├── autodarts-reinstall.sh        Neuinstallations-Script
├── autodarts-anydesk.sh          Fernwartungs-Script
└── modificat_AP_Channel.sh       AP-Kanal-Migration

/var/lib/autodarts/               Zustands-Dateien (JSON, Locks)
/home/peter/autodarts-data/       Autodarts-Nutzerdaten
/var/log/                         Log-Dateien (autodarts_*.log)

/etc/udev/rules.d/70-persistent-wlan-names.rules   wlan_ap-Umbenennung
/etc/NetworkManager/conf.d/wifi-powersave-off.conf  PowerSave aus
/etc/NetworkManager/dispatcher.d/91-webpanel_AP     NAT-Trigger
/etc/systemd/system/autodarts-web.service
/etc/systemd/system/webpanel_AP.service
/etc/avahi/avahi-daemon.conf                        WLED .local-Namen
```

---

## Pi-spezifische Konfiguration (Kiosk vs. Headless)

| Modus | Pi-Modell | Besonderheit |
|-------|-----------|--------------|
| **Headless** | Pi 3B/3B+, Pi 4 (Lite) | Kein Display, kein Chromium, kein lightdm. Webpanel per Browser vom Spieler-Gerät aus. |
| **Kiosk (TV-Modus)** | Pi 4/5 mit HDMI | lightdm Autologin `peter`, Session `rpd-x` (X11!), Chromium fullscreen via `autodarts-start.sh` |

**Pi 4 mit Monitor** – Hinweis: Die `is_pi5`-Prüfungen im Webpanel (z.B. Display-Erkennung für AnyDesk) gelten derzeit nur für Pi 5. Für Pi 4 mit Monitor müsste das in einem separaten Schritt angepasst werden.

---

## Ersteinrichtung auf neuem Raspberry Pi (Headless)

### Voraussetzungen

1. **Raspberry Pi OS Bookworm** flashen (Lite für headless empfohlen)
   - Im Pi Imager: Benutzer `peter` anlegen, SSH aktivieren, WLAN für erste Verbindung optional eintragen
2. Pi starten, per SSH verbinden: `ssh peter@raspberrypi.local`

### Setup-Script ausführen

```bash
# Option A: Direkt vom GitHub laden und ausführen
curl -fsSL https://raw.githubusercontent.com/jumbo1250/Autodarts-Webinterface-Installation/main/latest/autodarts-pi3-setup.sh | sudo bash

# Option B: Erst herunterladen, dann AP-Passwort anpassen und ausführen
curl -fsSL https://raw.githubusercontent.com/jumbo1250/Autodarts-Webinterface-Installation/main/latest/autodarts-pi3-setup.sh -o setup.sh
nano setup.sh   # AP_PASSWORD anpassen
sudo bash setup.sh
```

Das Script richtet automatisch ein:
- Systempakete (Python Flask, nftables, Avahi, curl)
- Autodart-Benutzer-Alias
- udev-Regel für `wlan_ap`
- NM AP-Verbindung `Autodarts-AP`
- NM-Dispatcher + NAT-Script
- IP-Forwarding
- Avahi (nur wlan_ap)
- Hostname `AutodartsServer`
- Systemd-Services
- Webpanel (Download von GitHub)

### Nach dem Script: Reboot

```bash
sudo reboot
```

### Nach dem Reboot

| Was | Wert |
|-----|------|
| WLAN-Name | `Autodartsinstall1` |
| WLAN-Passwort | *(wie in AP_PASSWORD gesetzt)* |
| Webpanel URL | `http://10.77.0.1` |
| Webpanel URL Heimnetz | `http://AutodartsServer.local` |
| Webpanel Passwort | `admin` (Standard) |

### Autodarts installieren

Im Webpanel unter **Boardmanager → Autodarts installieren** klicken, oder direkt:
```bash
sudo bash /usr/local/bin/autodarts-v2-migration.sh
```

### Heimnetz-WLAN verbinden (USB-Stick)

Im Webpanel unter **Netzwerk → WLAN** den USB-Stick mit dem Heimnetz verbinden. Danach können AP-Clients ebenfalls ins Internet.

---

## Wichtige Einzeldateien für manuelle Einrichtung

Falls das Setup-Script nicht verwendet wird, hier die Dateien die manuell angelegt werden müssen:

### `/etc/udev/rules.d/70-persistent-wlan-names.rules`
```
# Onboard-WLAN (brcmfmac) wird immer als wlan_ap benannt
SUBSYSTEM=="net", ACTION=="add", KERNEL=="wlan*", DRIVERS=="brcmfmac", NAME="wlan_ap"
```

### `/etc/NetworkManager/conf.d/wifi-powersave-off.conf`
```
[connection]
wifi.powersave = 2
```

### NM AP-Verbindung anlegen
```bash
sudo nmcli connection add \
  type wifi ifname wlan_ap con-name Autodarts-AP \
  ssid Autodartsinstall1 \
  802-11-wireless.mode ap 802-11-wireless.band bg 802-11-wireless.channel 1 \
  ipv4.method shared ipv4.addresses 10.77.0.1/24 \
  connection.autoconnect yes \
  wifi-sec.key-mgmt wpa-psk wifi-sec.psk "DEIN-PASSWORT"
```

### `/etc/systemd/system/autodarts-web.service`
```ini
[Unit]
Description=Autodarts Webpanel
After=network.target

[Service]
Type=simple
WorkingDirectory=/usr/local/bin
ExecStart=/usr/bin/python3 /usr/local/bin/autodarts-web.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

### `/etc/systemd/system/webpanel_AP.service`
```ini
[Unit]
Description=Autodarts Webpanel AP NAT/Forwarding Setup
After=network-online.target NetworkManager.service
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/lib/autodarts/webpanel_AP_apply.sh

[Install]
WantedBy=multi-user.target
```

### `/etc/avahi/avahi-daemon.conf` (Änderungen im `[server]`-Block)
```
allow-interfaces=wlan_ap
deny-interfaces=eth0,wlan0
```

---

## Häufige Aktionen

### AP-Passwort ändern
```bash
sudo nmcli connection modify Autodarts-AP wifi-sec.psk "NEUES-PASSWORT"
sudo nmcli connection down Autodarts-AP && sudo nmcli connection up Autodarts-AP
```

### Webpanel manuell updaten
```bash
sudo FORCE=1 bash /usr/local/bin/autodarts-webpanel-update.sh
```

### Status prüfen
```bash
systemctl status autodarts-web.service
systemctl status webpanel_AP.service
cat /var/lib/autodarts/ap-internet-status.json
```

### Webpanel-Log ansehen
```bash
journalctl -u autodarts-web.service -f
```

### Webpanel-Update-Log ansehen
```bash
tail -50 /var/log/autodarts_webpanel_update.log
```

### Autodarts-Dienst-Status (als peter-User)
```bash
systemctl --user -M peter@ status autodarts.service
```
