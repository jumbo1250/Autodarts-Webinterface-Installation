#!/usr/bin/env bash
# BUILD: WEBPANEL-UPDATER-SLIM-20261112-AP-CHANNEL
set -euo pipefail

REPO="jumbo1250/Autodarts-Webinterface-Installation"
GITHUB_RAW="https://raw.githubusercontent.com/${REPO}/main"

# Kanal: "stable" (Standard) oder "beta" (kein Versionscheck, immer aktuell)
CHANNEL="${AUTODARTS_WEBPANEL_CHANNEL:-stable}"
if [[ "$CHANNEL" == "beta" ]]; then
  BASE_URL="${GITHUB_RAW}/Beta"
else
  BASE_URL="${GITHUB_RAW}/latest"
fi

BIN_DIR="/usr/local/bin"
LIB_DIR="/usr/local/lib/autodarts"
DATA_DIR="/home/peter/autodarts-data"
STATE_DIR="/var/lib/autodarts"
LOG_FILE="/var/log/autodarts_webpanel_update.log"
WEB_SERVICE="autodarts-web.service"

mkdir -p "${DATA_DIR}" "${STATE_DIR}"

LOCAL_VER_FILE="${STATE_DIR}/webpanel-version.txt"
FORCE="${FORCE:-0}"
[[ "$CHANNEL" == "beta" ]] && FORCE=1
MODE="${1:-update}"

WEBPANEL_ZIP_NAME="webpanel.zip"
WEBPANEL_ZIP_URL="${BASE_URL}/${WEBPANEL_ZIP_NAME}"

# Dateien die einzeln aktualisiert werden: "RemoteName|LocalPath"
# Fehlt eine Datei im Repo -> wird geskippt (kein Abbruch).
FILES=(
  "autodarts-button-led.py|${BIN_DIR}/autodarts-button-led.py"
  "autodarts-extensions-update.sh|${BIN_DIR}/autodarts-extensions-update.sh"
  "autodarts-caller-auth-reset.sh|${BIN_DIR}/autodarts-caller-auth-reset.sh"
  "version.txt|${LOCAL_VER_FILE}"
  "autodarts-webpanel-update.sh|${BIN_DIR}/autodarts-webpanel-update.sh"
  "autodarts-userctl|${BIN_DIR}/autodarts-userctl"
  "autodarts-tui-wrapper|${BIN_DIR}/autodarts-tui-wrapper"
  "autodarts-v2-migration.sh|${BIN_DIR}/autodarts-v2-migration.sh"
  "modificat_AP_Channel.sh|${LIB_DIR}/modificat_AP_Channel.sh"
  "Install_V4L.sh|${LIB_DIR}/Install_V4L.sh"
  "autodarts-reinstall.sh|${LIB_DIR}/autodarts-reinstall.sh"
  "autodarts-anydesk.sh|${LIB_DIR}/autodarts-anydesk.sh"
  "webpanel_AP_apply.sh|/usr/local/lib/autodarts/webpanel_AP_apply.sh"
  "91-webpanel_AP|/etc/NetworkManager/dispatcher.d/91-webpanel_AP"
)

ts()  { date +"[%Y-%m-%d %H:%M:%S]"; }
log() { echo "$(ts) $*" | tee -a "${LOG_FILE}" >/dev/null; }

normalize_text_file() {
  local f="$1"
  sed -i 's/\r$//' "$f" 2>/dev/null || true
  sed -i '1s/^\xEF\xBB\xBF//' "$f" 2>/dev/null || true
}

is_text_ext() {
  case "$1" in
    *.sh|*.py|*.service|*.txt|*.json|*.yml|*.yaml|*.md|*.conf|*.cfg|*.html|*.css|*.js) return 0 ;;
    *) return 1 ;;
  esac
}

version_gt() {
  local a="${1:-}" b="${2:-}"
  [[ -n "$a" ]] || return 1
  [[ -n "$b" ]] || return 0
  [[ "$a" == "$b" ]] && return 1
  [[ "$(printf '%s\n%s\n' "$a" "$b" | sort -V | tail -n1)" == "$a" ]]
}

backup_path() {
  local path="$1"
  [[ -e "$path" ]] && cp -a "$path" "${path}.bak.$(date +%Y%m%d_%H%M%S)" || true
}

extract_zip_with_python() {
  python3 - "$1" "$2" >>"${LOG_FILE}" 2>&1 <<'PY'
import os, sys, zipfile
os.makedirs(sys.argv[2], exist_ok=True)
with zipfile.ZipFile(sys.argv[1], 'r') as zf:
    zf.extractall(sys.argv[2])
PY
}

extract_zip() {
  if command -v unzip >/dev/null 2>&1; then
    unzip -oq "$1" -d "$2" >>"${LOG_FILE}" 2>&1 && return 0
  fi
  if command -v python3 >/dev/null 2>&1; then
    extract_zip_with_python "$1" "$2" && return 0
  fi
  log "ERROR: Weder unzip noch python3 verfügbar"
  return 1
}

install_webpanel_from_zip() {
  local zip_file="$1" extract_dir="$2/webpanel_zip" ts_now
  ts_now="$(date +%Y%m%d_%H%M%S)"

  log "Installiere Webpanel aus ${WEBPANEL_ZIP_NAME}"
  rm -rf "$extract_dir"; mkdir -p "$extract_dir"

  if ! extract_zip "$zip_file" "$extract_dir"; then
    log "ERROR: ${WEBPANEL_ZIP_NAME} konnte nicht entpackt werden"; return 1
  fi
  if [[ ! -f "${extract_dir}/autodarts-web.py" ]]; then
    log "ERROR: ${WEBPANEL_ZIP_NAME} enthält keine autodarts-web.py"; return 1
  fi

  mkdir -p "${BIN_DIR}"
  [[ -f "${BIN_DIR}/autodarts-web.py" ]] && cp -a "${BIN_DIR}/autodarts-web.py" "${BIN_DIR}/autodarts-web.py.bak.${ts_now}" || true
  install -m 644 "${extract_dir}/autodarts-web.py" "${BIN_DIR}/autodarts-web.py"
  chmod 777 "${BIN_DIR}/autodarts-web.py" || true

  if [[ -f "${extract_dir}/Release_info.md" ]]; then
    install -m 644 "${extract_dir}/Release_info.md" "${BIN_DIR}/Release_info.md"
    rm -f "/var/lib/autodarts/release-info-shown.json" 2>/dev/null || true
    log "OK: Release_info.md installiert"
  fi

  for dir_name in templates static theme configs; do
    if [[ -d "${extract_dir}/${dir_name}" ]]; then
      [[ -e "${BIN_DIR}/${dir_name}" ]] && { cp -a "${BIN_DIR}/${dir_name}" "${BIN_DIR}/${dir_name}.bak.${ts_now}" || true; rm -rf "${BIN_DIR:?}/${dir_name}"; }
      mkdir -p "${BIN_DIR}/${dir_name}"
      cp -a "${extract_dir}/${dir_name}/." "${BIN_DIR}/${dir_name}/"
      chmod -R 777 "${BIN_DIR}/${dir_name}" || true
      log "OK: ${dir_name}/ aus ZIP installiert"
    fi
  done
}

run_v2_migration_if_downloaded() {
  local remote_name="autodarts-v2-migration.sh"
  local script="${BIN_DIR}/${remote_name}"
  local userctl="${BIN_DIR}/autodarts-userctl"

  if [[ -z "${DOWNLOADED[${remote_name}]+x}" ]]; then
    log "INFO: V2-Migrations-Script nicht geladen -> skip"
    return 0
  fi
  if [[ ! -f "$script" ]]; then
    log "WARN: V2-Migrations-Script fehlt lokal -> skip"
    return 0
  fi

  chmod 755 "$script" 2>/dev/null || true
  [[ -f "$userctl" ]] && chmod 755 "$userctl" 2>/dev/null || true

  log "Starte Autodarts V2 Migration"
  if LOG_FILE="${LOG_FILE}" bash "$script" >>"${LOG_FILE}" 2>&1; then
    log "OK: Autodarts V2 Migration abgeschlossen"
  else
    log "WARN: V2 Migration meldete Fehler (exit=$?) -> Update läuft weiter"
  fi
}

# AP-Kanal-Migration (sicher bei laufender Partie: nur das gespeicherte Profil).
run_ap_channel_mod_if_downloaded() {
  local remote_name="modificat_AP_Channel.sh"
  local script="${LIB_DIR}/${remote_name}"

  if [[ -z "${DOWNLOADED[${remote_name}]+x}" ]]; then
    log "INFO: AP-Kanal-Modifikation nicht geladen -> skip"
    return 0
  fi
  if [[ ! -f "${script}" ]]; then
    log "WARN: AP-Kanal-Modifikation nicht vorhanden -> skip"
    return 0
  fi

  log "Starte AP-Kanal-Modifikation (gespeichertes Profil; kein AP-Neustart)"
  if AP_CONN="Autodarts-AP" bash "${script}" >>"${LOG_FILE}" 2>&1; then
    log "OK: AP-Kanal-Modifikation abgeschlossen"
  else
    log "WARN: AP-Kanal-Modifikation fehlgeschlagen (exit=$?) -> Update laeuft weiter"
  fi
}

# v4l-utils bereitstellen (v4l2-ctl) + video-Gruppe fuer peter. Idempotent.
run_v4l_install_if_downloaded() {
  local remote_name="Install_V4L.sh"
  local script="${LIB_DIR}/${remote_name}"

  if [[ -z "${DOWNLOADED[${remote_name}]+x}" ]]; then
    log "INFO: Install_V4L nicht geladen -> skip"
    return 0
  fi
  if [[ ! -f "${script}" ]]; then
    log "WARN: Install_V4L nicht vorhanden -> skip"
    return 0
  fi

  log "Starte Install_V4L (v4l-utils / v4l2-ctl)"
  if bash "${script}" >>"${LOG_FILE}" 2>&1; then
    log "OK: Install_V4L abgeschlossen"
  else
    log "WARN: Install_V4L meldete Fehler (exit=$?) -> Update laeuft weiter"
  fi
}

# UID-Alias "Autodart" (KEIN echter zweiter Account): zweiter /etc/passwd-Eintrag
# mit GLEICHER UID/GID/Home wie peter. Der Kernel identifiziert User per UID ->
# 'Autodart' ist damit effektiv peter (gleiche Dateien/Rechte), hat aber einen
# eigenen Namen und ein eigenes Passwort (eigener /etc/shadow-Eintrag).
# Wird angelegt falls fehlend – z.B. auf Images, wo der Alias beim Setup vergessen
# wurde. Laeuft bei jedem Update-Lauf, auch wenn kein Paket-Update noetig ist.
ensure_autodarts_alias_user() {
  local alias_user="Autodart"
  local alias_pass="Autodarts1234"
  local base_user="peter"

  if ! getent passwd "${base_user}" >/dev/null 2>&1; then
    log "WARN: Basis-User '${base_user}' fehlt -> Alias '${alias_user}' nicht angelegt"
    return 0
  fi

  local base_uid base_gid base_home
  base_uid="$(id -u "${base_user}")"
  base_gid="$(id -g "${base_user}")"
  base_home="$(getent passwd "${base_user}" | cut -d: -f6)"
  [[ -n "${base_home}" ]] || base_home="/home/${base_user}"

  # 1) /etc/passwd-Alias anlegen, falls fehlend (gleiche UID/GID/Home wie peter).
  if getent passwd "${alias_user}" >/dev/null 2>&1; then
    log "Alias '${alias_user}' bereits in /etc/passwd vorhanden"
  else
    echo "${alias_user}:x:${base_uid}:${base_gid}::${base_home}:/bin/bash" >> /etc/passwd
    log "OK: Alias '${alias_user}' -> UID ${base_uid} (= ${base_user}), Home ${base_home}"
  fi

  # 2) Passwort NUR setzen, wenn noch keins existiert (kein gueltiger Hash in /etc/shadow).
  #    So wird der Setup-Alias ohne Passwort nachgezogen, ein vom User geaendertes
  #    Passwort aber nicht ueberschrieben.
  local shadow_pw=""
  if [[ -f /etc/shadow ]]; then
    shadow_pw="$(grep "^${alias_user}:" /etc/shadow | cut -d: -f2 || true)"
  fi
  case "${shadow_pw}" in
    ""|"!"|"!!"|"*")
      if [[ -f /etc/shadow ]] && ! grep -q "^${alias_user}:" /etc/shadow; then
        echo "${alias_user}:!:$(( $(date +%s) / 86400 )):0:99999:7:::" >> /etc/shadow
      fi
      if command -v chpasswd >/dev/null 2>&1 && echo "${alias_user}:${alias_pass}" | chpasswd >>"${LOG_FILE}" 2>&1; then
        log "OK: Passwort fuer '${alias_user}' gesetzt"
      else
        log "WARN: Passwort fuer '${alias_user}' konnte nicht gesetzt werden"
      fi
      ;;
    *)
      log "Alias '${alias_user}' hat bereits ein Passwort -> unveraendert"
      ;;
  esac
}

# --- MAIN ---
# Hinweis: Die Revisionskette wird vom Runner (autodarts-webpanel-update-runner.sh) gesteuert.
# Dieses Script installiert nur den aktuellen Stand aus latest/.

LOCK="/run/autodarts-webpanel-update.lock"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK"
  flock -n 9 || { log "Update läuft bereits (lock: $LOCK)."; echo "BUSY"; exit 0; }
fi

log "===== Webpanel Update START ====="

# Alias-User sicherstellen – vor dem Versionscheck, damit es auch auf
# bereits aktuellen Systemen (UP_TO_DATE) nachgeholt wird.
ensure_autodarts_alias_user

REMOTE_VER="$(curl -sSL "${BASE_URL}/version.txt" 2>/dev/null | tr -d '\r\n' || true)"
LOCAL_VER="$(cat "${LOCAL_VER_FILE}" 2>/dev/null | tr -d '\r\n' || true)"
log "Local:  ${LOCAL_VER:-unknown}"
log "Remote: ${REMOTE_VER:-unknown}"

if [[ -z "${REMOTE_VER}" ]]; then
  log "ERROR: Remote version.txt konnte nicht gelesen werden"; exit 1
fi

if [[ "${FORCE}" != "1" ]] && [[ -n "${LOCAL_VER}" ]] && ! version_gt "${REMOTE_VER}" "${LOCAL_VER}"; then
  log "Kein Update nötig (lokal aktuell oder neuer)."
  echo "UP_TO_DATE"; exit 0
fi

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "${TMP_DIR}"; }
trap cleanup EXIT

declare -A DOWNLOADED=()
UPDATED_ANY=0

# 1) Einzeldateien laden
for entry in "${FILES[@]}"; do
  IFS="|" read -r src dst <<< "${entry}"
  out="${TMP_DIR}/${src}"
  rm -f "${out}" 2>/dev/null || true
  log "Download: ${src}"
  http_code="$(curl -sSL --retry 2 --connect-timeout 5 --max-time 60 -o "${out}" -w "%{http_code}" "${BASE_URL}/${src}" || true)"

  case "${http_code}" in
    200)
      if [[ ! -s "${out}" ]]; then log "WARN: ${src} leer -> skip"; rm -f "${out}"; continue; fi
      is_text_ext "${src}" && normalize_text_file "${out}"
      DOWNLOADED["${src}"]=1
      log "OK: ${src} geladen"
      ;;
    404) log "MISSING: ${src} nicht im Repo -> skip"; rm -f "${out}" ;;
    *)   log "WARN: ${src} HTTP=${http_code} -> skip"; rm -f "${out}" ;;
  esac
done

# 2) webpanel.zip laden und installieren
WEBPANEL_ZIP_FILE="${TMP_DIR}/${WEBPANEL_ZIP_NAME}"
log "Prüfe ${WEBPANEL_ZIP_NAME}..."
ZIP_HTTP="$(curl -sSL --retry 2 --connect-timeout 5 --max-time 120 -o "${WEBPANEL_ZIP_FILE}" -w "%{http_code}" "${WEBPANEL_ZIP_URL}" || true)"

case "${ZIP_HTTP}" in
  200)
    if [[ -s "${WEBPANEL_ZIP_FILE}" ]]; then
      if install_webpanel_from_zip "${WEBPANEL_ZIP_FILE}" "${TMP_DIR}"; then
        UPDATED_ANY=1; log "OK: ${WEBPANEL_ZIP_NAME} installiert"
      else
        log "ERROR: Installation aus ${WEBPANEL_ZIP_NAME} fehlgeschlagen"; exit 1
      fi
    else
      log "WARN: ${WEBPANEL_ZIP_NAME} leer -> skip"
    fi
    ;;
  404) log "INFO: ${WEBPANEL_ZIP_NAME} nicht im Repo -> skip" ;;
  *)   log "WARN: ${WEBPANEL_ZIP_NAME} HTTP=${ZIP_HTTP} -> skip" ;;
esac

# 3) Einzeldateien ersetzen
for entry in "${FILES[@]}"; do
  IFS="|" read -r src dst <<< "${entry}"
  [[ -z "${DOWNLOADED[${src}]+x}" ]] && continue
  mkdir -p "$(dirname "${dst}")"
  backup_path "${dst}"
  if [[ "${src}" == "modificat_AP_Channel.sh" || "${src}" == "autodarts-reinstall.sh" || "${src}" == "autodarts-anydesk.sh" || "${src}" == "Install_V4L.sh" ]]; then
    # Root-Script niemals world-writable installieren.
    install -m 755 "${TMP_DIR}/${src}" "${dst}"
  else
    install -m 644 "${TMP_DIR}/${src}" "${dst}"
    chmod 777 "${dst}" || true
  fi
  UPDATED_ANY=1
done

chmod 777 "${BIN_DIR}" "${DATA_DIR}" "${STATE_DIR}" 2>/dev/null || true
# NM-Dispatcher dürfen nicht world-writable sein (NM verweigert sonst die Ausführung)
find /etc/NetworkManager/dispatcher.d/ -maxdepth 1 -type f -exec chmod 755 {} + 2>/dev/null || true

run_v2_migration_if_downloaded
run_ap_channel_mod_if_downloaded
run_v4l_install_if_downloaded

if [[ "${UPDATED_ANY}" != "1" ]]; then
  log "Kein Updatepaket installiert."
  echo "NOTHING_UPDATED"; exit 0
fi

log "Restart ${WEB_SERVICE}"
systemctl restart "${WEB_SERVICE}" || { log "ERROR: systemctl restart failed"; exit 1; }

log "===== Webpanel Update OK ====="
echo "OK"
