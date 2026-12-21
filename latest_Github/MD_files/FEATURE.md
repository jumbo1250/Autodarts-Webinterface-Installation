# Feature-Übersicht – Autodarts Webpanel

> ⚠️ **Entwicklung nur im Ordner `latest_Github/`.** VS Code / KI-Assistenten dürfen niemals in `latest/` oder anderen Ordnern Dateien ändern. Details: AGENT.md.

## Pi-Modell-Kompatibilität

| Feature | Pi 3 | Pi 4 | Pi 5 |
|---------|------|------|------|
| Webpanel (Browser) | ✓ | ✓ | ✓ |
| AP-Modus | ✓ | ✓ | ✓ |
| WiFi-Verwaltung | ✓ | ✓ | ✓ |
| Kamera-Konfiguration | ✓ | ✓ | ✓ |
| Headless-Modus toggle | — | — | ✓ |
| Display-Modus (X11/Wayland) | — | — | ✓ |
| GPIO Button + LED | ✓ | ✓ | ✓ |
| WLED-Integration | ✓ | ✓ | ✓ |
| Autodarts Extensions | ✓ | ✓ | ✓ |
| Caller (Audio) | ✓ | ✓ | ✓ |
| OTA-Update | ✓ | ✓ | ✓ |

## Netzwerk & Konnektivität

- **AP-Modus**: Pi agiert als WLAN-AccessPoint (`Autodartsinstall1`)
- **Internet-Sharing**: NAT via nftables, Clients bekommen Internet über Pi
- **WiFi-Verwaltung**: Heimnetz verbinden/trennen, Scan, Passwort-Eingabe
- **Ethernet-Fallback**: eth0 als Uplink wenn WLAN nicht verfügbar
- **Hostname-Verwaltung**: Hostname direkt im Webpanel ändern
- **AP-Kanal**: Automatische Kanalwahl (Konfliktvermeidung mit Uplink)

## Kamera & Erkennung

- **Kamera-Übersicht**: Alle /dev/video* anzeigen
- **Cam-Fokus**: Fokus manuell einstellen per Browser
- **Cam-View**: Live-Vorschau der Kameras
- **Board-Cam**: Spielfeld-Kamera-Konfiguration
- **UVC-Kompatibilität**: Quirk-Unterstützung für non-compliant Kameras

## Autodarts-Integration

- **Service-Steuerung**: autodarts starten/stoppen/neustarten
- **Extensions V2**: Installer für Autodarts-Erweiterungen
- **Caller Auth Reset**: Authentifizierung zurücksetzen
- **Autodarts-Update**: Update direkt aus dem Webpanel anstoßen
- **Caller (Audio)**: Audio-Konfiguration für Sprachausgabe

## System & Hardware

- **GPIO Button + LED**: Taster für Restart/Shutdown/AP-Toggle, LED-Statusanzeige
- **Headless-Modus (nur Pi 5)**: Monitor deaktivieren/aktivieren per Klick (Pi 3/4 laufen ohnehin headless)
- **Display-Modi (Pi 5)**: Zwischen X11 und Wayland wechseln
- **OS-Update**: System-Update aus dem Webpanel
- **UFW-Firewall**: Firewall-Regeln verwalten
- **Admin-Journal**: Systemlogs im Browser

## UI & Themes

- **Themes**: Verschiedene Farbthemen auswählbar
- **Theme-Store**: Themes aus Store laden
- **Sprachunterstützung**: Deutsch und Englisch (i18n)
- **WLED-Presets**: WLED-Beleuchtung steuern und Presets verwalten
- **Schnellkonfiguration**: Erstkonfiguration Schritt für Schritt

## Update & Wartung

- **OTA-Update**: Webpanel automatisch aktualisieren
- **Versionsanzeige**: Aktuelle Version + Changelog
- **Release-Popup**: Neuigkeiten bei jedem Major-Update
- **Beta-Kanal**: Zugang zu Beta-Versionen
- **Reinstall**: Komplette Neuinstallation

## Installer / Setup

- **autodarts-pi3-setup.sh**: Vollautomatisches Setup für frischen Pi (Pi 3/4/5)
  - NetworkManager AP-Verbindung
  - udev-Regel für wlan_ap
  - Avahi-Konfiguration
  - Alle Systemdienste
  - Webpanel-Erstinstallation

## Geplant / In Arbeit

- Weitere Blueprint-Auslagerungen aus autodarts-web.py

## Verworfen

- **Pi 4 Monitor-/Kiosk-Modus**: Entfernt – verursachte USB-Port-Probleme (fälschlich gesetzter Pi‑5-Parameter `usb_max_current_enable`). Nicht erneut einbauen.
