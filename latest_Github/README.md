# Autodarts Webpanel

Ein Flask-basiertes Webinterface für [Autodarts](https://autodarts.io) auf Raspberry Pi. Ermöglicht die komplette Verwaltung des Pi über den Browser – ohne Monitor, Tastatur oder SSH.

> ## ⚠️ NUR im Ordner `latest_Github/` bearbeiten!
>
> **VS Code / KI-Assistenten dürfen ausschließlich im Ordner `latest_Github/` Dateien ändern.**
> **NIEMALS** in `latest/` oder anderen Ordnern etwas modifizieren.
>
> - `latest_Github/` → aktive Entwicklungsversion (hier wird gearbeitet)
> - `latest/` → GitHub-Distribution, von der die Pis live laden (nur bewusstes Release, nicht automatisch anfassen)

## Unterstützte Hardware

| Modell | Headless | Monitor/Kiosk | AP-Modus | Getestet |
|--------|----------|---------------|----------|----------|
| Raspberry Pi 3 | ✓ | — | ✓ | ✓ |
| Raspberry Pi 4 | ✓ | — | ✓ | ✓ |
| Raspberry Pi 5 | ✓ (Toggle) | — | ✓ | ✓ |

> **Hinweis:** Der frühere **Pi‑4 Monitor-Modus** wurde entfernt – er verursachte in der Praxis USB-Port-Probleme (fälschlich gesetzter Pi‑5-Parameter `usb_max_current_enable`). Der Headless-Toggle im Webpanel ist **nur für den Pi 5**. Pi 3/4 laufen ohnehin headless.

## Schnellstart (frischer Pi)

```bash
curl -fsSL https://raw.githubusercontent.com/jumbo1250/Autodarts-Webinterface-Installation/main/latest/autodarts-pi3-setup.sh | sudo bash
sudo reboot
```

Nach dem Reboot erscheint WLAN `Autodartsinstall1` (Passwort: `Autodarts1234`).  
Webpanel erreichbar unter: **http://10.77.0.1**

## Manuelles Update

```bash
sudo FORCE=1 bash /usr/local/bin/autodarts-webpanel-update.sh
```

## Verzeichnisse

```
/usr/local/bin/
├── autodarts-web.py          # Hauptanwendung (Flask)
├── autodarts-button-led.py   # GPIO Button + LED Service
├── autodarts-webpanel-update.sh
└── configs/webapp/           # Blueprints & Config
```

## Dienste

```bash
systemctl status autodarts-web.service
systemctl status gpio-autodarts-button.service
systemctl status webpanel_AP.service
```

## Logs

```bash
# Webpanel-Update
tail -f /var/log/autodarts_webpanel_update.log

# Webpanel-Service
journalctl -u autodarts-web.service -f
```

## Netzwerk nach Setup

```
Pi (10.77.0.1)
├── wlan_ap  → Autodarts-AP (Clients: 10.77.0.x)
├── wlan0    → Heimnetz (USB-WLAN-Dongle)
└── eth0     → Ethernet (optional)
```

## Standard-Zugangsdaten

| Was | Wert |
|-----|------|
| AP SSID | `Autodartsinstall1` |
| AP Passwort | `Autodarts1234` |
| Linux User | `Autodarts` / `peter` |
| Linux Passwort | `Autodarts1234` |
| Webpanel URL (AP) | http://10.77.0.1 |
