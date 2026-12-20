#!/usr/bin/env bash
# BUILD: INSTALL-V4L-20261220-01
# Stellt v4l-utils (v4l2-ctl) bereit und gibt dem Kamera-nutzenden User Zugriff.
#
# Kontext:
#  - Das Webpanel ruft "v4l2-ctl" ueber den PATH auf (configs/webapp/modules/camera.py),
#    nicht ueber einen absoluten Pfad -> das Paket muss installiert sein.
#  - autodarts-web.service laeuft als root; der /dev/video*-Zugriff fuer die eigentliche
#    Kamera-Erfassung laeuft aber ueber den User-Service "peter" -> peter braucht die
#    video-Gruppe. ("Autodart" ist nur ein UID-1000-Alias auf peter.)
#
# Idempotent und bewusst NICHT fatal: einzelne Fehler setzen nur den Returncode,
# brechen aber nicht ab, damit der Updater alle Schritte durchlaeuft.

TARGET_USER="peter"
RC=0

log() { echo "$(date +'[%Y-%m-%d %H:%M:%S]') [Install_V4L] $*"; }

# 1) v4l-utils installieren, falls fehlend ---------------------------------------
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

# 2) Symlink /usr/local/bin/v4l2-ctl -> /usr/bin/v4l2-ctl (best effort) ----------
#    Redundant fuer den PATH (v4l2-ctl liegt in /usr/bin), aber als Absicherung
#    fuer Aufrufer mit abweichendem PATH. Nicht fatal.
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

# 3) User in video-Gruppe aufnehmen ---------------------------------------------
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

# 4) Verifikation (ueber PATH, Symlink nicht vorausgesetzt) ----------------------
log "Pruefe v4l2-ctl Version..."
if command -v v4l2-ctl >/dev/null 2>&1; then
  v4l2-ctl --version 2>&1 | while IFS= read -r line; do log "  ${line}"; done
  log "OK: v4l2-ctl verfuegbar."
else
  log "ERROR: v4l2-ctl nicht im PATH gefunden."
  RC=1
fi

[ "${RC}" -eq 0 ] && log "===== Install_V4L abgeschlossen =====" \
                  || log "===== Install_V4L mit Fehlern (rc=${RC}) ====="
exit "${RC}"
