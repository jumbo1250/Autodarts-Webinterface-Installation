#!/usr/bin/env bash
# BUILD: AUTODARTS-ANYDESK-20261205-01
#
# Fernwartung über AnyDesk (nur sinnvoll mit Monitor + X11 / "Alter TV Modus").
# Modus:
#   ensure : AnyDesk installieren (falls nötig), Dienst starten,
#            festes Passwort setzen, ID auslesen und nach ANYDESK_ID_FILE schreiben.
#
# Wird als root ausgeführt (systemd-run via Webpanel).
set -uo pipefail

MODE="${1:-ensure}"
LOG="${LOG_FILE:-/var/log/autodarts_anydesk.log}"
STATE_DIR="/var/lib/autodarts"
ID_FILE="${STATE_DIR}/anydesk-id.txt"
PASSWORD="${ANYDESK_PASSWORD:-1111}"

KEYRING="/etc/apt/keyrings/keys.anydesk.com.asc"
SOURCES="/etc/apt/sources.list.d/anydesk-stable.list"

mkdir -p "${STATE_DIR}"

ts()  { date +"[%F %T]"; }
log() { echo "$(ts) [ANYDESK] $*" | tee -a "${LOG}"; }

anydesk_bin() { command -v anydesk 2>/dev/null || echo "/usr/bin/anydesk"; }

install_anydesk() {
  if command -v anydesk >/dev/null 2>&1; then
    log "INFO: AnyDesk bereits installiert ($(anydesk --version 2>/dev/null | head -n1 || echo '?'))"
    return 0
  fi

  log "Installiere AnyDesk (offizielles Repo) …"
  export DEBIAN_FRONTEND=noninteractive

  apt-get install -y ca-certificates curl apt-transport-https >>"${LOG}" 2>&1 || true

  install -m 0755 -d /etc/apt/keyrings
  if ! curl -fsSL --max-time 30 https://keys.anydesk.com/repos/DEB-GPG-KEY -o "${KEYRING}"; then
    log "FEHLER: AnyDesk GPG-Key konnte nicht geladen werden"
    return 1
  fi
  chmod a+r "${KEYRING}"

  echo "deb [signed-by=${KEYRING}] https://deb.anydesk.com all main" > "${SOURCES}"

  if ! apt-get update >>"${LOG}" 2>&1; then
    log "WARN: apt-get update meldete Fehler → versuche Installation trotzdem"
  fi

  if ! apt-get install -y anydesk >>"${LOG}" 2>&1; then
    log "FEHLER: 'apt-get install anydesk' fehlgeschlagen (ggf. kein passendes arm64-Paket im Repo)"
    return 1
  fi

  command -v anydesk >/dev/null 2>&1 || { log "FEHLER: AnyDesk nach Installation nicht gefunden"; return 1; }
  log "OK: AnyDesk installiert ($(anydesk --version 2>/dev/null | head -n1 || echo '?'))"
  return 0
}

ensure_service() {
  # Das System-AnyDesk (anydesk.service) nimmt eingehende Verbindungen an
  # und erfasst die aktive X11-Session.
  systemctl enable anydesk.service >>"${LOG}" 2>&1 || true
  systemctl start  anydesk.service >>"${LOG}" 2>&1 || true
  sleep 2
}

set_password() {
  local bin; bin="$(anydesk_bin)"
  if printf '%s\n' "${PASSWORD}" | "${bin}" --set-password >>"${LOG}" 2>&1; then
    log "OK: Unattended-Passwort gesetzt"
  else
    log "WARN: Passwort setzen meldete Fehler (Fernwartung evtl. nur mit 'Annehmen' am Gerät)"
  fi
}

read_id() {
  local bin id i; bin="$(anydesk_bin)"
  for i in $(seq 1 15); do
    id="$("${bin}" --get-id 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ -n "${id}" ]]; then
      printf '%s\n' "${id}" > "${ID_FILE}"
      chmod 644 "${ID_FILE}" 2>/dev/null || true
      log "OK: AnyDesk-ID = ${id}"
      return 0
    fi
    sleep 1
  done
  log "FEHLER: AnyDesk-ID konnte nicht ausgelesen werden"
  return 1
}

case "${MODE}" in
  ensure)
    log "===== Fernwartung START (ensure) ====="
    : > "${ID_FILE}" 2>/dev/null || true
    if ! install_anydesk; then
      log "===== Fernwartung FEHLER (Installation) ====="
      exit 1
    fi
    ensure_service
    set_password
    if ! read_id; then
      log "===== Fernwartung FEHLER (keine ID) ====="
      exit 1
    fi
    log "===== Fernwartung OK ====="
    exit 0
    ;;
  *)
    log "FEHLER: Unbekannter Modus '${MODE}'"
    exit 2
    ;;
esac
