#!/usr/bin/env bash
# BUILD: INSTALL-V4L-MJPG-20261220-01
# Stellt Kamera-Werkzeuge bereit:
#   A) v4l-utils (v4l2-ctl) + video-Gruppe fuer peter
#   B) mjpg_streamer (aus Quellen, jacksonliam) inkl. Plugin-Pfad
#
# Ein Setup fuer Pi 3 / 4 / 5 (jede Architektur) - kein Modell-Sonderfall.
# Kontext:
#  - Webpanel ruft "v4l2-ctl" UND "mjpg_streamer -i input_uvc.so -o output_http.so"
#    ueber den PATH / bloße Plugin-Namen auf (configs/webapp/...), nicht ueber
#    absolute Pfade. => Binary muss im PATH sein, Plugins via ldconfig auffindbar.
#  - autodarts-web.service laeuft als root; der /dev/video*-Zugriff der eigentlichen
#    Kamera-Erfassung laeuft ueber den User-Service "peter" => peter in video-Gruppe.
#
# BEWUSST idempotent und NICHT fatal: fuer Neuinstallationen UND Backup-Altinstallationen.
# mjpg_streamer wird NUR gebaut, wenn es fehlt (sonst kein Minuten-Build bei jedem Update).

TARGET_USER="peter"
MJPG_REPO="https://github.com/jacksonliam/mjpg-streamer.git"
MJPG_PLUGIN_DIR="/usr/local/lib/mjpg-streamer"
RC=0

log() { echo "$(date +'[%Y-%m-%d %H:%M:%S]') [Install_V4L] $*"; }

# ============================================================================
# A) v4l-utils
# ============================================================================
log "Pruefe v4l-utils..."
if dpkg -s v4l-utils 2>/dev/null | grep -q '^Status: install ok installed$' \
   && [ -x /usr/bin/v4l2-ctl ]; then
  log "OK: v4l-utils bereits installiert."
else
  log "Installiere v4l-utils..."
  if sudo apt-get update && sudo apt-get install -y v4l-utils; then
    log "OK: v4l-utils installiert."
  else
    log "ERROR: v4l-utils konnte nicht installiert werden."
    RC=1
  fi
fi

# Symlink /usr/local/bin/v4l2-ctl -> /usr/bin/v4l2-ctl (best effort, nicht fatal)
log "Pruefe v4l2-ctl Symlink..."
if [ "$(readlink -f /usr/local/bin/v4l2-ctl 2>/dev/null)" = "/usr/bin/v4l2-ctl" ]; then
  log "OK: Symlink bereits korrekt."
elif [ -e /usr/local/bin/v4l2-ctl ] && [ ! -L /usr/local/bin/v4l2-ctl ]; then
  log "WARN: /usr/local/bin/v4l2-ctl existiert und ist kein Symlink -> unveraendert."
else
  if sudo mkdir -p /usr/local/bin && sudo ln -sfn /usr/bin/v4l2-ctl /usr/local/bin/v4l2-ctl; then
    log "OK: Symlink angelegt/korrigiert."
  else
    log "WARN: Symlink konnte nicht angelegt werden."
  fi
fi

# User in video-Gruppe aufnehmen
log "Pruefe video-Gruppe fuer '${TARGET_USER}'..."
if id "${TARGET_USER}" >/dev/null 2>&1; then
  if id -nG "${TARGET_USER}" | grep -qw video; then
    log "OK: '${TARGET_USER}' ist bereits in der video-Gruppe."
  elif sudo usermod -aG video "${TARGET_USER}"; then
    log "OK: '${TARGET_USER}' zur video-Gruppe hinzugefuegt (Re-Login/Reboot noetig)."
  else
    log "WARN: '${TARGET_USER}' konnte nicht zur video-Gruppe hinzugefuegt werden."
  fi
else
  log "WARN: User '${TARGET_USER}' existiert nicht -> video-Gruppe uebersprungen."
fi

# Verifikation v4l2-ctl (ueber PATH, Symlink nicht vorausgesetzt)
log "Pruefe v4l2-ctl Version..."
if command -v v4l2-ctl >/dev/null 2>&1; then
  v4l2-ctl --version 2>&1 | while IFS= read -r line; do log "  ${line}"; done
  log "OK: v4l2-ctl verfuegbar."
else
  log "ERROR: v4l2-ctl nicht im PATH gefunden."
  RC=1
fi

# ============================================================================
# B) mjpg_streamer (aus Quellen) - nur wenn fehlend
# ============================================================================
mjpg_present() {
  command -v mjpg_streamer >/dev/null 2>&1 \
    && [ -f "${MJPG_PLUGIN_DIR}/input_uvc.so" ] \
    && [ -f "${MJPG_PLUGIN_DIR}/output_http.so" ]
}

register_mjpg_ldconfig() {
  # Plugins werden mit bloßem Namen (input_uvc.so) via dlopen geladen ->
  # Plugin-Verzeichnis muss im Linker-Suchpfad stehen. Idempotent.
  if [ -d "${MJPG_PLUGIN_DIR}" ]; then
    local conf="/etc/ld.so.conf.d/mjpg-streamer.conf"
    if [ "$(cat "${conf}" 2>/dev/null)" != "${MJPG_PLUGIN_DIR}" ]; then
      echo "${MJPG_PLUGIN_DIR}" | sudo tee "${conf}" >/dev/null
      log "OK: Plugin-Pfad in ${conf} registriert."
    fi
    sudo ldconfig || true
  fi
}

log "Pruefe mjpg_streamer..."
if mjpg_present; then
  log "OK: mjpg_streamer bereits vorhanden -> kein Build."
  register_mjpg_ldconfig
else
  log "mjpg_streamer fehlt -> baue aus Quellen (einmalig, dauert ein paar Minuten)..."

  if sudo apt-get update \
     && sudo apt-get install -y build-essential cmake git libjpeg-dev; then
    log "OK: Build-Abhaengigkeiten installiert."

    BUILD_DIR="$(mktemp -d)"
    if sudo git clone --depth 1 "${MJPG_REPO}" "${BUILD_DIR}/mjpg-streamer" >/dev/null 2>&1; then
      if ( cd "${BUILD_DIR}/mjpg-streamer/mjpg-streamer-experimental" \
           && sudo make \
           && sudo make install ); then
        register_mjpg_ldconfig
        if mjpg_present; then
          log "OK: mjpg_streamer gebaut und installiert."
        else
          log "ERROR: mjpg_streamer nach Build nicht auffindbar (Binary/Plugins fehlen)."
          RC=1
        fi
      else
        log "ERROR: mjpg_streamer Build/Install fehlgeschlagen."
        RC=1
      fi
    else
      log "ERROR: mjpg_streamer Quellen konnten nicht geklont werden (Internet?)."
      RC=1
    fi

    sudo rm -rf "${BUILD_DIR}" 2>/dev/null || true
  else
    log "ERROR: Build-Abhaengigkeiten konnten nicht installiert werden."
    RC=1
  fi
fi

# ============================================================================
[ "${RC}" -eq 0 ] && log "===== Install_V4L (v4l-utils + mjpg_streamer) abgeschlossen =====" \
                  || log "===== Install_V4L mit Fehlern (rc=${RC}) ====="
exit "${RC}"
