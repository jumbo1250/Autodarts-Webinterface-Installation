#!/usr/bin/env bash
# BUILD: AUTODARTS-REINSTALL-20261205-01
#
# Neuinstallation von Autodarts v2 über das Webpanel.
# Zwei Modi:
#   repair : curl ... --uninstall --headless   (Einstellungen + Kalibrierungen bleiben)
#   purge  : curl ... --purge    --headless   (alles weg: Software, Einstellungen, Kalibrierungen)
# Danach jeweils: Neuinstallation + autodarts-v2-migration.sh
# (legt User-Service, autodarts-tui.service, ttyd, linger neu an bzw. prüft sie).
#
# Der eigentliche Installer läuft IMMER als Autodarts-User (nicht als root).
# Idempotent genug um bei Fehlern erneut gestartet zu werden.
set -uo pipefail

MODE="${1:-repair}"
LOG="${LOG_FILE:-/var/log/autodarts_reinstall.log}"
STATE_DIR="/var/lib/autodarts"
V2_MIGRATION="/usr/local/bin/autodarts-v2-migration.sh"
INSTALLER_URL="https://autodarts.sh"

mkdir -p "${STATE_DIR}"

ts()  { date +"[%F %T]"; }
log() { echo "$(ts) [REINSTALL] $*" | tee -a "${LOG}"; }

case "${MODE}" in
  repair) REMOVE_FLAG="--uninstall" ;;
  purge)  REMOVE_FLAG="--purge" ;;
  *)      log "FEHLER: Unbekannter Modus '${MODE}' (erwarte repair|purge)"; exit 2 ;;
esac

# ─── Autodarts-User ermitteln (gleiche Logik wie v2-migration) ───────────────
detect_ad_user() {
  if [[ -n "${AUTODARTS_USER:-}" ]] && id "${AUTODARTS_USER}" >/dev/null 2>&1; then
    echo "${AUTODARTS_USER}"; return
  fi
  local su
  su="$(systemctl show autodarts.service -p User 2>/dev/null | cut -d= -f2 | tr -d '[:space:]' || true)"
  [[ -n "$su" ]] && id "$su" >/dev/null 2>&1 && { echo "$su"; return; }
  local cf co
  for cf in /home/*/.config/autodarts/config.toml; do
    [[ -f "$cf" ]] || continue
    co="$(stat -c '%U' "$cf" 2>/dev/null || true)"
    [[ -n "$co" ]] && id "$co" >/dev/null 2>&1 && { echo "$co"; return; }
  done
  id peter >/dev/null 2>&1 && { echo "peter"; return; }
  getent passwd | awk -F: '$3>=1000 && $3<65534 {print $1; exit}'
}

AD_USER="$(detect_ad_user)"
if [[ -z "${AD_USER}" ]]; then
  log "FEHLER: Kein Autodarts-User gefunden"; exit 1
fi
AD_UID="$(id -u "${AD_USER}")"
AD_HOME="$(getent passwd "${AD_USER}" | cut -d: -f6)"

log "===== Autodarts Neuinstallation START (Modus: ${MODE}, User: ${AD_USER}) ====="

run_as_user() {
  sudo -u "${AD_USER}" \
    XDG_RUNTIME_DIR="/run/user/${AD_UID}" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${AD_UID}/bus" \
    HOME="${AD_HOME}" \
    "$@"
}

# ─── 1) Laufenden User-Service stoppen (sauberer Uninstall) ──────────────────
log "Stoppe laufenden autodarts User-Service (falls aktiv)"
run_as_user systemctl --user stop autodarts.service 2>>"${LOG}" || true
sleep 2

# ─── 2) Deinstallation (--uninstall oder --purge) ────────────────────────────
log "Deinstalliere Autodarts (${REMOVE_FLAG} --headless) …"
if run_as_user bash -c "curl -fsSL ${INSTALLER_URL} | bash -s -- ${REMOVE_FLAG} --headless" >>"${LOG}" 2>&1; then
  log "OK: Deinstallation (${REMOVE_FLAG}) abgeschlossen"
else
  log "WARN: Deinstallation meldete Fehler (exit=$?) → Neuinstallation wird trotzdem versucht"
fi

# ─── 3) Neuinstallation ──────────────────────────────────────────────────────
log "Installiere Autodarts v2 neu (--headless) …"
if run_as_user bash -c "curl -fsSL ${INSTALLER_URL} | bash -s -- --headless" >>"${LOG}" 2>&1; then
  log "OK: Neuinstallation abgeschlossen"
else
  log "FEHLER: Neuinstallation fehlgeschlagen (exit=$?)"
  exit 1
fi

# ─── 4) v2-Migration: TUI-Service, ttyd, linger ──────────────────────────────
if [[ -x "${V2_MIGRATION}" ]] || [[ -f "${V2_MIGRATION}" ]]; then
  log "Starte v2-Migration (TUI-Service, ttyd, Autostart)"
  if AUTODARTS_USER="${AD_USER}" LOG_FILE="${LOG}" bash "${V2_MIGRATION}" >>"${LOG}" 2>&1; then
    log "OK: v2-Migration abgeschlossen"
  else
    log "WARN: v2-Migration meldete Fehler (exit=$?) → bitte Log prüfen"
  fi
else
  log "WARN: ${V2_MIGRATION} nicht vorhanden → TUI-Service nicht automatisch angelegt"
fi

# ─── 5) User-Service sicherstellen (Migration überspringt dies für neue Versionen) ──
USER_SERVICE_DIR="${AD_HOME}/.config/systemd/user"
USER_SERVICE="${USER_SERVICE_DIR}/autodarts.service"
AD_BINARY="${AD_HOME}/.local/share/autodarts/autodarts"

if [[ ! -f "${USER_SERVICE}" ]]; then
  log "User-Service fehlt nach Reinstall → lege autodarts.service an"
  sudo -u "${AD_USER}" mkdir -p "${USER_SERVICE_DIR}"
  sudo -u "${AD_USER}" bash -c "cat > '${USER_SERVICE}'" <<EOF
[Unit]
Description=Autodarts board
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=notify
NotifyAccess=main
ExecStart=${AD_BINARY} run
Restart=always
RestartSec=5
TimeoutStopSec=15
WatchdogSec=30
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=default.target
EOF
  log "OK: autodarts.service angelegt"
fi

loginctl enable-linger "${AD_USER}" 2>/dev/null || true
run_as_user systemctl --user daemon-reload 2>/dev/null || true
run_as_user systemctl --user enable autodarts.service 2>/dev/null || true
run_as_user systemctl --user start  autodarts.service 2>/dev/null \
  || log "WARN: Service-Start fehlgeschlagen (bitte manuell prüfen)"

log "===== Autodarts Neuinstallation OK (Modus: ${MODE}) ====="
exit 0
