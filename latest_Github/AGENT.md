# AGENT – Entwicklerhinweise für KI-Assistenten

Dieses Dokument beschreibt kritische Eigenheiten und Fallstricke dieses Projekts für KI-Assistenten und neue Entwickler.

## ⚠️ NUR in `latest_Github/` arbeiten – HARTE REGEL

```
latest/           → GitHub Distribution (live, Pis laden davon)
latest_Github/    → Lokale Entwicklungsversion (neuere Scripts)  ← HIER ARBEITEN
```

**VS Code / KI-Assistenten dürfen ausschließlich Dateien in `latest_Github/` ändern.**
**NIEMALS** in `latest/` oder anderen Ordnern etwas modifizieren, verschieben oder löschen.

`latest/` wird nur bei einem bewussten, manuellen Release aktualisiert – nicht als Nebeneffekt einer Code-Änderung. **NIEMALS** unkontrolliert zwischen beiden synchronisieren. `latest/` enthält eine andere Version von `autodarts-webpanel-update.sh` als `latest_Github/`.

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

## Pi 4 Monitor-Modus – ENTFERNT (nicht wieder einbauen)

Der frühere Pi‑4 Monitor-/Headless-Toggle wurde bewusst entfernt. Er schrieb beim Umschalten `usb_max_current_enable=1` in die `config.txt` – das ist ein **Raspberry‑Pi‑5-Parameter**, den der Pi 4 nicht kennt, und verursachte in der Praxis USB-Port-Probleme (siehe Hardware-Betrieb mit Monitor). Der Headless-Toggle ist jetzt **Pi‑5-only** (`apply_pi5_headless_mode()` prüft `is_pi5_model()`). `is_pi4_model` und `_apply_pi4_usb_fixes` existieren nicht mehr.

**Nicht erneut hinzufügen.** Falls echte Pi‑4-USB-Stromanpassung je nötig wäre, ist der korrekte Key `max_usb_current=1`, NICHT `usb_max_current_enable`.

## Flask läuft als root

`autodarts-web.service` hat kein `User=`. Port 80 binding ohne authbind.  
`sys.path.insert(0, .../configs)` in Zeile 15 von `autodarts-web.py` → `from webapp.config import *` funktioniert aus `/usr/local/bin/configs/webapp/`.

## Pi-Modell-Erkennung

```python
is_pi5_model()  # "Raspberry Pi 5" in /proc/device-tree/model
```
Kann False sein (Pi 3/4, unbekannte Hardware) → Code muss das behandeln. `is_pi4_model` gibt es nicht mehr.

## Alias-User "Autodart"

Heißt **`Autodart`** (ohne „s"!), Passwort `Autodarts1234`. Reiner **UID-Alias**: zweiter `/etc/passwd`-Eintrag mit UID 1000 (gleich wie `peter`), gleiche Home `/home/peter` – KEIN echter Account (kein `useradd`). Der Kernel identifiziert User per UID → `Autodart` ist effektiv `peter`, hat aber eigenen Namen + eigenes Passwort (eigener `/etc/shadow`-Eintrag). Der Updater (`autodarts-webpanel-update.sh` → `ensure_autodarts_alias_user()`) legt ihn bei Bedarf an und setzt das Passwort nur, falls noch keins existiert.

## USB auf Pi 4 mit 3 Kameras

Kameras `0bdc:2710` (SiGma Micro) antworten nicht auf viele UVC-GET_INFO-Queries (5 Sek. Timeout je Query). Das blockiert den USB-Bus beim Boot. Hardware-Empfehlung:
- Dongle/WiFi auf Port 1 stecken (enumeriert vor Kameras)

> ⚠️ **Nicht per Boot-Parameter „fixen".** Das frühere automatische Setzen von `usb_max_current_enable=1` (Pi‑5-Key!) in der `config.txt` verursachte am Pi 4 USB-Port-Probleme und wurde entfernt. Falls überhaupt nötig, ist der korrekte Pi‑4-Key `max_usb_current=1` – aber nur bewusst und getestet, nicht automatisch über das Webpanel.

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
