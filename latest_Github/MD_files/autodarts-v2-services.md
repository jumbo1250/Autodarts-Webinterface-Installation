# Autodarts v2 – Dienste aus der Migration (Nachbau-Doku)

Diese Doku beschreibt **welche systemd-Units** das Migrationsscript
[`autodarts-v2-migration.sh`](../autodarts-v2-migration.sh) anlegt und **wie sie
aufgebaut** sind – als Vorlage, um dasselbe in einem anderen Code nachzubauen.

Es werden zwei Units erzeugt:

| Unit | Typ | Zweck | Port |
|------|-----|-------|------|
| `autodarts.service` | **User**-Service (`systemctl --user`) | das eigentliche Autodarts-v2-Board | 3180 (API) |
| `autodarts-tui.service` | **System**-Service | ttyd, der die Autodarts-TUI im Browser bereitstellt | 7681 |

---

## 0. Rahmenbedingungen / Variablen

```bash
PORT_V2=3180            # Autodarts-API
PORT_TTYD=7681          # ttyd (Browser-TUI)
STATE_DIR="/var/lib/autodarts"
TUI_SERVICE="/etc/systemd/system/autodarts-tui.service"
```

**Autodarts-User wird dynamisch ermittelt** (nicht hart „peter"), Reihenfolge:
1. `$AUTODARTS_USER` (env)
2. `User=` aus dem alten Legacy-`autodarts.service`
3. Besitzer von `/home/*/.config/autodarts/config.toml`
4. `peter`
5. Erster regulärer User mit UID ≥ 1000

Daraus abgeleitet:
```bash
AD_USER   # z. B. peter
AD_UID    # id -u $AD_USER
AD_HOME   # getent passwd … Feld 6
USER_SERVICE_DIR="${AD_HOME}/.config/systemd/user"
USER_SERVICE="${USER_SERVICE_DIR}/autodarts.service"
CONFIG_DIR="${AD_HOME}/.config/autodarts"
```

**Befehle als User ausführen** (wichtig für `systemctl --user`!) – es müssen
`XDG_RUNTIME_DIR` und `DBUS_SESSION_BUS_ADDRESS` gesetzt sein:
```bash
run_as_user() {
  sudo -u "$AD_USER" \
    XDG_RUNTIME_DIR="/run/user/${AD_UID}" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${AD_UID}/bus" \
    HOME="${AD_HOME}" \
    "$@"
}
```

---

## 1. `autodarts.service` (User-Service)

**Pfad:** `${AD_HOME}/.config/systemd/user/autodarts.service`
**Installer:** `curl -fsSL https://autodarts.sh | bash -s -- --headless` (immer headless)
**Binary:** `${AD_HOME}/.local/share/autodarts/autodarts`

```ini
[Unit]
Description=Autodarts board
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=notify
NotifyAccess=main
ExecStart=<AD_HOME>/.local/share/autodarts/autodarts run
Restart=always
RestartSec=5
TimeoutStopSec=15
WatchdogSec=30
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=default.target
```

**Fallstricke / wichtige Punkte:**
- **Kein `StateDirectory=`** verwenden! `~/.local/state/autodarts` ist auf manchen
  Pis ein Symlink, und systemd verweigert Symlinks als `StateDirectory` → Start
  scheitert mit **Exit 238 / STATE_DIRECTORY**. Autodarts findet seinen State
  ohnehin selbst via XDG. Das Script entfernt `StateDirectory=` sogar aus
  bestehenden Units nachträglich per `sed`.
- **`Type=notify` + `NotifyAccess=main`**: Autodarts meldet sich bei systemd als
  „ready", deshalb Watchdog möglich (`WatchdogSec=30`).
- **Linger aktivieren**, sonst läuft der User-Service nicht ohne aktive Login-Session:
  ```bash
  loginctl enable-linger "$AD_USER"
  ```
- Aktivieren/Starten:
  ```bash
  run_as_user systemctl --user daemon-reload
  run_as_user systemctl --user enable  autodarts.service
  run_as_user systemctl --user start   autodarts.service
  ```
- **API-Verifikation** nach dem Start: bis zu 30 s auf Port 3180 warten
  (`service_active && api_reachable`).

**Alte v1-Reste werden entfernt:**
```bash
systemctl stop    autodarts.service              # alter System-Service
systemctl disable --now autodartsupdater.service
rm -f  /etc/systemd/system/autodarts.service
rm -f  /etc/systemd/system/autodartsupdater.service
rm -rf /etc/systemd/system/autodartsupdater.service.d
systemctl daemon-reload
```
(Vorher Backup nach `${STATE_DIR}/…` kopiert.)

---

## 2. `autodarts-tui.service` (System-Service, ttyd)

**Pfad:** `/etc/systemd/system/autodarts-tui.service`
Stellt die Autodarts-TUI über **ttyd** im Browser bereit (Port 7681). Wird u. a.
in der Schnellkonfiguration als iframe eingebettet.

```ini
[Unit]
Description=Autodarts v2 Browser TUI
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=<AD_USER>
Environment=HOME=<AD_HOME>
WorkingDirectory=<AD_HOME>
ExecStart=<ttyd> -W -p 7681 -i 0.0.0.0 /usr/local/bin/autodarts-tui-wrapper
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

**ttyd-Flags:** `-W` = Schreibzugriff erlauben, `-p 7681` Port, `-i 0.0.0.0` an
alle Interfaces binden. **Kein `-m 1`** (Max-Clients 1) – das verursacht
Reconnect-Probleme bei schnellem Tab-Wechsel; das Script entfernt `-m 1`
nachträglich.

**ttyd-Installation:** zuerst `apt-get install -y ttyd`, Fallback Binary-Download
von GitHub (`tsl0922/ttyd`) passend zur Architektur (`aarch64`/`armhf`/`x86_64`).

### 2a. Der Wrapper `/usr/local/bin/autodarts-tui-wrapper`

ttyd startet **nicht** `autodarts` direkt, sondern diesen Wrapper. Grund: Beim
Schließen des Browser-Tabs soll der TUI-Prozess sauber enden (Terminal-Reset,
Maus-Tracking aus, Prozess killen):

```bash
#!/usr/bin/env bash
AD_BIN="${HOME}/.local/bin/autodarts"
pkill -u "$(id -un)" -f "${AD_BIN} -H 127.0.0.1" 2>/dev/null || true
sleep 0.3
_reset_terminal() {
    printf '\033[?1000l\033[?1002l\033[?1003l\033[?1006l\033[?1015l' 2>/dev/null || true
    printf '\033[?25h' 2>/dev/null || true   # Cursor wieder sichtbar
}
_cleanup() {
    kill -TERM "$AD_PID" 2>/dev/null || true
    sleep 0.5
    kill -KILL "$AD_PID" 2>/dev/null || true
    _reset_terminal
}
trap '_cleanup' HUP TERM INT EXIT
_reset_terminal
"$AD_BIN" -H 127.0.0.1 <&0 >&1 2>&2 &
AD_PID=$!
wait "$AD_PID"
```

Wichtig: Die TUI wird mit **`-H 127.0.0.1`** gestartet (verbindet sich mit dem
lokalen Board). Der Wrapper muss im ExecStart stehen, nicht der direkte
`autodarts`-Aufruf.

Aktivieren:
```bash
systemctl daemon-reload
systemctl enable autodarts-tui.service
systemctl start  autodarts-tui.service
```

---

## 3. Nebenwirkung: `darts-caller.service` Drop-in bereinigen

Falls vorhanden, wird das Drop-in
`/etc/systemd/system/darts-caller.service.d/boot-stabilize.conf` bereinigt: Die
`[Unit]`-Abhängigkeit auf den **alten System**-`autodarts.service` muss weg (v2
läuft als User-Service). `ExecStartPre=/bin/sleep 12` und `RestartSec` bleiben:

```ini
[Service]
ExecStartPre=/bin/sleep 12
# (RestartSec etc. bleiben)
```
Danach `systemctl daemon-reload` + ggf. `restart darts-caller.service`.

---

## 4. Checkliste für den Nachbau in anderem Code

1. Autodarts-User + UID + HOME dynamisch ermitteln (nicht hart „peter").
2. `run_as_user`-Helper mit `XDG_RUNTIME_DIR` + `DBUS_SESSION_BUS_ADDRESS` bauen.
3. `loginctl enable-linger $USER` **vor** dem User-Service.
4. User-Service `~/.config/systemd/user/autodarts.service` schreiben
   – **ohne** `StateDirectory=`, mit `Type=notify`.
5. ttyd installieren, Wrapper nach `/usr/local/bin/autodarts-tui-wrapper`,
   System-Service `autodarts-tui.service` (Port 7681, `-W -i 0.0.0.0`, **kein `-m 1`**).
6. Alte v1-Units entfernen (vorher Backup).
7. Idempotent halten: bestehende Units patchen statt blind überschreiben.
