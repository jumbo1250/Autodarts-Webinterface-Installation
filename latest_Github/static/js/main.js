/*
 * Copyright (c) 2026 Peter Rottmann
 * All rights reserved.
 * Proprietary and not open source.
 * No use, modification, distribution, publication, sublicensing,
 * or commercial use without prior express written permission.
 * Applies only to parts created by Peter Rottmann.
 * Third-party components remain under their respective licenses.
 * Provided "as is", without warranty.
 */

document.addEventListener('DOMContentLoaded', () => {
  const appUrls = window.app_urls || {};
  const appData = window.app_data || {};

  initPingUi();
  initAdminDetailsAutoOpen();
  initWledUi(appUrls);
  initPiMonitorUi(appData);
  initApClientInternetUi(appUrls);
  initWebpanelUpdateUi(appUrls);
  initWebpanelChannelToggle(appUrls);
  initCalibrationSpider(appUrls);
  initPlayercamPipewireUi();
  initVideoModalUi();
  initApConnectionNotice();
});


/* =========================================================
   1) Kleine Hilfsfunktion für Übersetzungen in JS
   ========================================================= */
function tr(key, fallback, vars) {
  if (typeof window.t === 'function') {
    return window.t(key, fallback, vars);
  }

  let text = (fallback === undefined || fallback === null) ? key : String(fallback);

  if (vars && typeof vars === 'object') {
    Object.keys(vars).forEach(function(varKey) {
      const regex = new RegExp('\\{' + varKey + '\\}', 'g');
      text = text.replace(regex, vars[varKey]);
    });
  }

  return text;
}


/* =========================================================
   2) Admin-Details automatisch öffnen
   ========================================================= */
function initAdminDetailsAutoOpen() {
  try {
    const p = new URLSearchParams(window.location.search);
    if (window.location.hash === '#admin_details' || p.get('admin') === '1' || p.get('adminerr') === '1') {
      const d = document.getElementById('admin_details');
      if (d) d.open = true;
    }
  } catch (e) {}
}


/* =========================================================
   3) Webpanel Update UI
   ========================================================= */
function initWebpanelUpdateUi(appUrls) {
  const form = document.getElementById('webpanelUpdateForm');
  const btn = document.getElementById('webpanelUpdateBtn');
  const statusEl = document.getElementById('webpanelUpdateStatus');
  const installedEl = document.getElementById('webpanelInstalledVersion');
  const latestEl = document.getElementById('webpanelLatestVersion');
  const startUrl = appUrls.api_webpanel_update;
  const statusUrl = appUrls.api_webpanel_update_status;
  const resetBtn = document.getElementById('webpanelUpdateResetBtn');
  const resetUrl = appUrls.api_webpanel_update_reset;

  if (!form || !btn || !startUrl || !statusUrl) return;

  // Marks that JavaScript owns submission. Without JS, the form keeps its old
  // normal POST fallback (including confirmation).
  form.dataset.ajaxReady = '1';

  let polling = false;
  let pollTimer = null;
  const originalButtonHtml = btn.innerHTML;
  const initialInstalled = String(form.dataset.installedVersion || '').trim();
  const targetVersion = String(form.dataset.latestVersion || '').trim();

  function showStatus(text, isError) {
    if (!statusEl) return;
    statusEl.style.display = 'block';
    statusEl.textContent = text || '';
    statusEl.style.fontWeight = '700';
    statusEl.style.color = isError ? '#ff8f8f' : '';
  }

  function setRunningUi() {
    btn.disabled = true;
    btn.classList.add('btn-disabled');
    btn.innerHTML = '<span>' + tr('quick_admin.webpanel_update_running', 'Update läuft…') + '</span>';
    showStatus(tr('quick_admin.webpanel_update_progress', 'Update wird installiert. Das Webpanel startet dabei kurz neu…'), false);
  }

  // Reset-Button nur zeigen, wenn der Server ein verwaistes Update meldet (stale).
  function updateResetVisibility(data) {
    if (!resetBtn || !resetUrl) return;
    resetBtn.style.display = (data && data.stale) ? 'inline-block' : 'none';
    if (data && data.stale) {
      showStatus(tr('quick_admin.webpanel_update_stale',
        'Das letzte Update scheint abgebrochen worden zu sein (z. B. durch Stromausfall). Mit „Update-Status zurücksetzen" wieder freigeben.'), true);
    }
  }

  function setCurrentUi(installed, latest) {
    if (installedEl && installed) installedEl.textContent = installed;
    if (latestEl && latest) latestEl.textContent = latest;
    btn.disabled = true;
    btn.classList.add('btn-disabled');
    btn.innerHTML = '<span>' + tr('quick_admin.webpanel_current_btn', 'Webpanel aktuell') + '</span>';
    showStatus(tr('quick_admin.webpanel_update_done', 'Update fertig. Das neue Webpanel läuft bereits.'), false);
  }

  function restoreButton() {
    btn.innerHTML = originalButtonHtml;
    btn.disabled = false;
    btn.classList.remove('btn-disabled');
  }

  async function pollStatus() {
    if (!polling) return;

    try {
      const r = await fetch(statusUrl + '?_=' + Date.now(), { cache: 'no-store' });
      if (!r.ok) throw new Error('HTTP ' + r.status);
      const data = await r.json();

      const installed = String(data.installed || '').trim();
      const latest = String(data.latest || targetVersion || '').trim();
      if (installedEl && installed) installedEl.textContent = installed;
      if (latestEl && latest) latestEl.textContent = latest;

      const reachedTarget = !!installed && !!latest && installed === latest;
      const versionChanged = !!installed && !!initialInstalled && installed !== initialInstalled;
      const updaterSucceeded = data.result_code !== null && data.result_code !== undefined && Number(data.result_code) === 0;
      const finished = !data.running && (reachedTarget || (updaterSucceeded && versionChanged) || (!latest && versionChanged) || data.update_available === false);

      if (!data.running && data.result_code !== null && data.result_code !== undefined && Number(data.result_code) !== 0 && !reachedTarget) {
        polling = false;
        if (pollTimer) clearTimeout(pollTimer);
        restoreButton();
        showStatus(tr('quick_admin.webpanel_update_failed_finished', 'Update fehlgeschlagen. Bitte Webpanel-Update-Log prüfen.'), true);
        return;
      }

      if (finished) {
        polling = false;
        if (pollTimer) clearTimeout(pollTimer);
        setCurrentUi(installed, latest);

        try {
          sessionStorage.setItem('webpanelUpdateJustFinished', JSON.stringify({
            installed: installed || '',
            latest: latest || ''
          }));
        } catch (e) {}

        // Give the newly started service a brief moment, then reload once automatically.
        setTimeout(() => window.location.reload(), 1200);
        return;
      }

      if (data.running) {
        setRunningUi();
        updateResetVisibility(data);
      } else {
        if (resetBtn) resetBtn.style.display = 'none';
        showStatus(tr('quick_admin.webpanel_update_reconnect', 'Webpanel startet neu… Verbindung wird wiederhergestellt.'), false);
      }
    } catch (e) {
      // A short connection loss is expected while systemd restarts the webpanel service.
      showStatus(tr('quick_admin.webpanel_update_reconnect', 'Webpanel startet neu… Verbindung wird wiederhergestellt.'), false);
    }

    pollTimer = setTimeout(pollStatus, 1500);
  }

  let showedJustFinished = false;
  try {
    const justFinishedRaw = sessionStorage.getItem('webpanelUpdateJustFinished');
    if (justFinishedRaw) {
      sessionStorage.removeItem('webpanelUpdateJustFinished');
      const justFinished = JSON.parse(justFinishedRaw);
      setCurrentUi(
        String(justFinished.installed || initialInstalled || '').trim(),
        String(justFinished.latest || targetVersion || '').trim()
      );
      showedJustFinished = true;
    }
  } catch (e) {}

  // If the user refreshes the page while an update is running, resume the progress UI
  // instead of offering a second clickable update button.
  if (!showedJustFinished) {
    fetch(statusUrl + '?_=' + Date.now(), { cache: 'no-store' })
      .then((r) => r.ok ? r.json() : null)
      .then((data) => {
        if (!data || data.running !== true || polling) return;
        updateResetVisibility(data);
        polling = true;
        setRunningUi();
        pollStatus();
      })
      .catch(() => {});
  }

  form.addEventListener('submit', async (ev) => {
    // Replace the old normal form submit with a one-shot AJAX start + reconnect polling.
    ev.preventDefault();
    if (polling || btn.disabled) return;

    const confirmText = form.getAttribute('data-confirm') || tr(
      'confirm.webpanel_update',
      'Webpanel jetzt aktualisieren?\nHinweis: Der Webpanel-Service startet danach neu.'
    );
    if (!window.confirm(confirmText)) return;

    polling = true;
    setRunningUi();

    try {
      const r = await fetch(startUrl, {
        method: 'POST',
        cache: 'no-store',
        headers: { 'X-Requested-With': 'fetch' }
      });
      const data = await r.json().catch(() => ({}));

      if (!r.ok && !data.running) {
        throw new Error(data.message || tr('quick_admin.webpanel_update_failed', 'Update konnte nicht gestartet werden.'));
      }

      if (data.already_current) {
        polling = false;
        setCurrentUi(data.installed || initialInstalled, data.latest || targetVersion);
        return;
      }
    } catch (e) {
      // If the service restarted extremely quickly, the start request itself can be interrupted.
      // Poll once before treating that as a real error.
      try {
        const sr = await fetch(statusUrl + '?_=' + Date.now(), { cache: 'no-store' });
        const sd = await sr.json();
        if (!sd.running && sd.update_available !== false) throw e;
      } catch (statusErr) {
        polling = false;
        restoreButton();
        showStatus((e && e.message) ? e.message : tr('quick_admin.webpanel_update_failed', 'Update konnte nicht gestartet werden.'), true);
        return;
      }
    }

    pollStatus();
  });

  // Reset eines verwaisten Update-Locks (Button ist normalerweise versteckt,
  // erscheint nur bei data.stale === true).
  if (resetBtn && resetUrl) {
    resetBtn.addEventListener('click', async () => {
      const confirmText = tr('confirm.webpanel_update_reset',
        'Update-Status wirklich zurücksetzen?\nNur verwenden, wenn ein Update hängen geblieben ist.');
      if (!window.confirm(confirmText)) return;

      resetBtn.disabled = true;
      resetBtn.classList.add('btn-disabled');
      try {
        const r = await fetch(resetUrl, {
          method: 'POST',
          cache: 'no-store',
          headers: { 'X-Requested-With': 'fetch' }
        });
        const data = await r.json().catch(() => ({}));
        if (!r.ok || !data.ok) {
          resetBtn.disabled = false;
          resetBtn.classList.remove('btn-disabled');
          showStatus(data.message || tr('quick_admin.webpanel_update_reset_failed', 'Reset nicht möglich.'), true);
          return;
        }
        // Erfolg → Seite neu laden, Button ist danach wieder frei.
        showStatus(data.message || tr('quick_admin.webpanel_update_reset_done', 'Zurückgesetzt. Seite wird neu geladen…'), false);
        setTimeout(() => window.location.reload(), 900);
      } catch (e) {
        resetBtn.disabled = false;
        resetBtn.classList.remove('btn-disabled');
        showStatus(tr('quick_admin.webpanel_update_reset_failed', 'Reset nicht möglich.'), true);
      }
    });
  }
}


/* =========================================================
   4) WLED UI
   ========================================================= */
function initWledUi(appUrls) {
  const statusUrl = appUrls.api_wled_status;
  if (!statusUrl) return;

  function setStatus(slot, state) {
    const el = document.getElementById('wled_status_' + slot);
    if (!el) return;

    if (state === 'off') {
      el.innerHTML = '<span class="dot dot-gray"></span>' + tr('common.off', 'AUS');
      return;
    }

    if (state === 'checking') {
      el.innerHTML = '<span class="dot dot-gray"></span>' + tr('led.checking', 'Prüfe…');
      return;
    }

    if (state === 'ok') {
      el.innerHTML = '<span class="dot dot-green"></span>' + tr('wled.status_reachable', 'Erreichbar');
      return;
    }

    if (state === 'bad') {
      el.innerHTML = '<span class="dot dot-red"></span>' + tr('wled.status_unreachable', 'Nicht erreichbar');
      return;
    }

    el.innerHTML = '<span class="dot dot-gray"></span>—';
  }

  function storeReachableTargets(data) {
    const reachable = [];

    (data.bands || []).forEach((b) => {
      if (!b.enabled || b.online !== true) return;

      const slot = Number(b.slot || 0);
      const hostInput = document.getElementById('wled_host_' + slot);
      const host = hostInput ? String(hostInput.value || '').trim() : '';
      if (!host) return;

      reachable.push({
        slot,
        host,
        label: tr('wled.target_label', 'LED Band {slot} – {host}', {
          slot: slot,
          host: host
        })
      });
    });

    try {
      localStorage.setItem('reachableWledTargets', JSON.stringify(reachable));
    } catch (e) {}
  }

  function setPlainBadge(id, ok, goodText, badText, neutralText) {
    const el = document.getElementById(id);
    if (!el) return;
    if (ok === true) {
      el.innerHTML = '<span class="dot dot-green"></span>' + goodText;
      return;
    }
    if (ok === false) {
      el.innerHTML = '<span class="dot dot-red"></span>' + badText;
      return;
    }
    el.innerHTML = '<span class="dot dot-gray"></span>' + (neutralText || '—');
  }

  function updateCallerWledStatus(data) {
    const authState = data.caller_wled_auth_state || 'unknown';
    const authText = data.caller_wled_auth_active
      ? tr('caller_wled.active', 'Aktiv')
      : tr('caller_wled.inactive_with_state', 'Inaktiv ({state})', { state: authState });

    setPlainBadge(
      'callerWledAuthBadge',
      data.caller_wled_auth_active === true,
      authText,
      authText,
      tr('common.unknown', 'Unbekannt')
    );

    setPlainBadge(
      'callerWledKeyBadge',
      data.caller_wled_token_exists === true,
      tr('caller_wled.key_present', 'Vorhanden'),
      tr('caller_wled.key_missing', 'Fehlt'),
      tr('common.unknown', 'Unbekannt')
    );

    const callerSvcBadge = document.getElementById('callerServiceBadge');
    if (callerSvcBadge) {
      if (data.caller_enabled === false) {
        callerSvcBadge.innerHTML = '<span class="dot dot-gray"></span>' + tr('caller.disabled_short', 'Deaktiviert');
      } else {
        setPlainBadge(
          'callerServiceBadge',
          data.caller_service_active === true,
          tr('caller_wled.service_running', 'Läuft'),
          tr('caller_wled.service_stopped', 'Gestoppt'),
          tr('common.unknown', 'Unbekannt')
        );
      }
    }

    setPlainBadge(
      'callerWledWledServiceBadge',
      data.wled_service_active === true,
      tr('caller_wled.service_running', 'Läuft'),
      tr('caller_wled.service_stopped', 'Gestoppt'),
      tr('common.unknown', 'Unbekannt')
    );

    const wledDot = document.getElementById('wledServiceDot');
    if (wledDot) {
      wledDot.className = 'dot ' + (data.wled_service_active === true ? 'dot-green' : data.wled_service_active === false ? 'dot-red' : 'dot-gray');
    }

    const callerToggleBtn = document.getElementById('callerToggleBtn');
    if (callerToggleBtn && !callerToggleBtn.classList.contains('btn-disabled')) {
      const span = callerToggleBtn.querySelector('span');
      if (span) {
        span.textContent = data.caller_enabled === false
          ? tr('caller.status_off', 'Caller AUS')
          : tr('caller.status_on', 'Caller AN');
      }
      callerToggleBtn.dataset.enabled = data.caller_enabled === false ? '0' : '1';
      callerToggleBtn.classList.toggle('caller-on',  data.caller_enabled !== false);
      callerToggleBtn.classList.toggle('caller-off', data.caller_enabled === false);
    }

    const btn = document.getElementById('callerWledLedRestartBtn');
    if (btn && !btn.classList.contains('btn-disabled')) {
      btn.disabled = (data.caller_enabled === false) || data.caller_wled_auth_active !== true;
      btn.title = data.caller_enabled === false
        ? tr('caller_wled.led_restart_caller_disabled', 'Caller ist deaktiviert. Bitte zuerst den Caller aktivieren.')
        : (data.caller_wled_auth_active === true
          ? tr('caller_wled.led_restart_title', 'Startet nur den LED-Teil neu. Der Caller wird nicht neu gestartet.')
          : tr('caller_wled.led_restart_auth_needed', 'Caller/WLED Anmeldung ist nicht aktiv. Bitte zuerst auf Port 8079 anmelden bzw. Start prüfen.'));
    }
  }

  async function refresh() {
    try {
      const r = await fetch(statusUrl, { cache: 'no-store' });
      const data = await r.json();

      updateCallerWledStatus(data);

      (data.bands || []).forEach((b) => {
        if (!b.enabled) return setStatus(b.slot, 'off');
        if (b.online === true) return setStatus(b.slot, 'ok');
        if (b.online === false) return setStatus(b.slot, 'bad');
        setStatus(b.slot, 'checking');
      });

      storeReachableTargets(data);
    } catch (e) {}
  }

  refresh();

  const callerToggleBtn = document.getElementById('callerToggleBtn');
  const callerToggleMsg = document.getElementById('callerWledRestartMsg');
  if (callerToggleBtn && appUrls.api_caller_toggle) {
    callerToggleBtn.addEventListener('click', async () => {
      if (callerToggleBtn.disabled || callerToggleBtn.classList.contains('btn-disabled')) return;
      const currentlyEnabled = callerToggleBtn.dataset.enabled !== '0';
      const nextEnabled = !currentlyEnabled;
      const question = nextEnabled
        ? tr('caller.enable_confirm', 'Caller wieder aktivieren?')
        : tr('caller.disable_confirm', 'Caller wirklich deaktivieren? WLED/LED wird ebenfalls gestoppt.');
      if (!confirm(question)) return;

      callerToggleBtn.disabled = true;
      const oldHtml = callerToggleBtn.innerHTML;
      callerToggleBtn.innerHTML = nextEnabled
        ? tr('caller.enabling', 'Caller wird aktiviert…')
        : tr('caller.disabling', 'Caller wird deaktiviert…');
      if (callerToggleMsg) callerToggleMsg.textContent = '';

      try {
        const r = await fetch(appUrls.api_caller_toggle, {
          method: 'POST',
          cache: 'no-store',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({enabled: nextEnabled})
        });
        const j = await r.json().catch(() => ({ok:false, msg:''}));
        if (!r.ok || !j.ok) throw new Error(j.msg || tr('caller.toggle_failed_short', 'Caller-Schalter fehlgeschlagen.'));
        if (callerToggleMsg) callerToggleMsg.textContent = j.msg || '';
      } catch (e) {
        if (callerToggleMsg) callerToggleMsg.textContent = e.message || String(e);
      } finally {
        callerToggleBtn.innerHTML = oldHtml;
        callerToggleBtn.disabled = false;
        setTimeout(refresh, 750);
      }
    });
  }

  const ledRestartBtn = document.getElementById('callerWledLedRestartBtn');
  const ledRestartMsg = document.getElementById('callerWledRestartMsg');
  if (ledRestartBtn && appUrls.api_caller_wled_led_restart) {
    ledRestartBtn.addEventListener('click', async () => {
      if (ledRestartBtn.disabled || ledRestartBtn.classList.contains('btn-disabled')) return;

      ledRestartBtn.disabled = true;
      const oldHtml = ledRestartBtn.innerHTML;
      ledRestartBtn.innerHTML = tr('caller_wled.led_restart_running', 'LED startet neu…');
      if (ledRestartMsg) {
        ledRestartMsg.textContent = tr('caller_wled.led_restart_hint', 'WLED wird gestoppt und danach sauber neu gestartet. Der Caller wird nicht neu gestartet.');
      }

      try {
        const r = await fetch(appUrls.api_caller_wled_led_restart, { method: 'POST', cache: 'no-store' });
        const j = await r.json().catch(() => ({ ok: false, msg: '' }));
        if (!r.ok || !j.ok) {
          throw new Error(j.msg || tr('caller_wled.led_restart_failed', 'LED-Neustart fehlgeschlagen.'));
        }
        if (ledRestartMsg) ledRestartMsg.textContent = j.msg || tr('caller_wled.led_restart_ok', 'LED wurde neu gestartet.');
      } catch (e) {
        if (ledRestartMsg) ledRestartMsg.textContent = e.message || String(e);
      } finally {
        ledRestartBtn.innerHTML = oldHtml;
        ledRestartBtn.disabled = false;
        setTimeout(refresh, 750);
      }
    });
  }

  const presetsBtn = document.getElementById('openPresetsBtn');
  if (presetsBtn) {
    presetsBtn.addEventListener('click', async (ev) => {
      if (presetsBtn.classList.contains('btn-disabled') || presetsBtn.getAttribute('aria-disabled') === 'true') {
        ev.preventDefault();
        return;
      }

      try {
        const r = await fetch(statusUrl, { cache: 'no-store' });
        const data = await r.json();
        storeReachableTargets(data);
      } catch (e) {}
    });
  }

  document.querySelectorAll('a[id^="wled_cfgbtn_"]').forEach((a) => {
    a.addEventListener('click', (ev) => {
      if (a.classList.contains('btn-disabled') || a.getAttribute('aria-disabled') === 'true') {
        ev.preventDefault();
      }
    });
  });

  document.querySelectorAll('input[type=checkbox][name^=wled_enabled_]').forEach((cb) => {
    cb.addEventListener('change', async () => {
      const slot = (cb.name || '').split('_').pop();
      if (!slot) return;

      setStatus(slot, cb.checked ? 'checking' : 'off');

      const cfgBtn = document.getElementById('wled_cfgbtn_' + slot);
      if (cfgBtn) {
        if (cb.checked) {
          cfgBtn.classList.remove('btn-disabled');
          cfgBtn.removeAttribute('aria-disabled');
        } else {
          cfgBtn.classList.add('btn-disabled');
          cfgBtn.setAttribute('aria-disabled', 'true');
        }
      }

      cb.disabled = true;

      try {
        const body = new URLSearchParams();
        body.set('enabled', cb.checked ? '1' : '0');

        const r = await fetch('/wled/set-enabled/' + slot, { method: 'POST', body });
        const j = await r.json().catch(() => ({ ok: false, msg: '' }));

        if (!j.ok) {
          cb.checked = !cb.checked;
          setStatus(slot, cb.checked ? 'checking' : 'off');

          if (cfgBtn) {
            if (cb.checked) {
              cfgBtn.classList.remove('btn-disabled');
              cfgBtn.removeAttribute('aria-disabled');
            } else {
              cfgBtn.classList.add('btn-disabled');
              cfgBtn.setAttribute('aria-disabled', 'true');
            }
          }
        }
      } catch (e) {
        cb.checked = !cb.checked;
        setStatus(slot, cb.checked ? 'checking' : 'off');

        if (cfgBtn) {
          if (cb.checked) {
            cfgBtn.classList.remove('btn-disabled');
            cfgBtn.removeAttribute('aria-disabled');
          } else {
            cfgBtn.classList.add('btn-disabled');
            cfgBtn.setAttribute('aria-disabled', 'true');
          }
        }
      } finally {
        cb.disabled = false;
        setTimeout(refresh, 250);
      }
    });
  });
}


/* =========================================================
   4) Pi Monitor UI
   ========================================================= */
function initPiMonitorUi(appData) {
  const statusEl = document.getElementById('piMonStatusText');
  const startBtn = document.getElementById('piMonStartBtn');
  const stopBtn = document.getElementById('piMonStopBtn');
  const intervalSel = document.getElementById('piMonInterval');
  const durationSel = document.getElementById('piMonDuration');

  if (!statusEl || !startBtn || !stopBtn || !intervalSel || !durationSel) {
    return;
  }

  let pollTimer = null;

  function fmtSeconds(s) {
    s = Math.max(0, Number(s || 0));
    const m = Math.floor(s / 60);
    const r = s % 60;
    if (m <= 0) return r + 's';
    return m + 'm ' + r + 's';
  }

  function setRunningUI(st) {
    const running = !!(st && st.running);

    if (running) {
      startBtn.classList.add('btn-disabled');
      startBtn.disabled = true;
      stopBtn.style.display = 'inline-block';

      const rem = fmtSeconds(st.remaining_sec || 0);
      statusEl.textContent =
        (st.msg || tr('pi_monitor.running', 'Läuft…')) +
        (st.remaining_sec != null ? (' · ' + tr('pi_monitor.remaining', 'Rest:') + ' ' + rem) : '');
    } else {
      startBtn.classList.remove('btn-disabled');
      startBtn.disabled = false;
      stopBtn.style.display = 'none';
      statusEl.textContent = (st && st.msg) ? st.msg : tr('pi_monitor.not_active', 'Nicht aktiv.');
    }
  }

  async function fetchStatus() {
    try {
      const rs = await fetch('/api/pi_monitor/status');
      const st = await rs.json();

      if (st && st.ok === false) {
        setRunningUI({
          running: false,
          msg: st.msg || tr('common.error', 'Fehler')
        });
        return null;
      }

      setRunningUI(st);
      return st;
    } catch (e) {
      setRunningUI({
        running: false,
        msg: tr('pi_monitor.status_unreachable', 'Status nicht erreichbar: {error}', {
          error: String(e)
        })
      });
      return null;
    }
  }

  function startPolling() {
    if (pollTimer) return;

    pollTimer = setInterval(async () => {
      const st = await fetchStatus();
      if (!st || !st.running) {
        clearInterval(pollTimer);
        pollTimer = null;
      }
    }, 5000);
  }

  startBtn.addEventListener('click', async () => {
    if (startBtn.disabled) return;

    startBtn.classList.add('btn-disabled');
    startBtn.disabled = true;
    statusEl.textContent = tr('overlay.starting', 'Starte…');

    const interval_s = parseInt(intervalSel.value, 10);
    const duration_min = parseInt(durationSel.value, 10);

    try {
      const rs = await fetch('/api/pi_monitor/start', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ interval_s, duration_min })
      });

      const st = await rs.json();

      if (!st.ok) {
        setRunningUI({
          running: false,
          msg: st.msg || tr('pi_monitor.start_failed', 'Start fehlgeschlagen.')
        });
        return;
      }

      setRunningUI(st);
      startPolling();
    } catch (e) {
      setRunningUI({
        running: false,
        msg: tr('pi_monitor.start_failed_error', 'Start fehlgeschlagen: {error}', {
          error: String(e)
        })
      });
    }
  });

  stopBtn.addEventListener('click', async () => {
    stopBtn.classList.add('btn-disabled');
    stopBtn.disabled = true;

    try {
      await fetch('/api/pi_monitor/stop', { method: 'POST' });
      stopBtn.classList.remove('btn-disabled');
      stopBtn.disabled = false;
      await fetchStatus();
    } catch (e) {
      stopBtn.classList.remove('btn-disabled');
      stopBtn.disabled = false;
      statusEl.textContent = tr('pi_monitor.stop_failed', 'Stop fehlgeschlagen: {error}', {
        error: String(e)
      });
    }
  });

  const initial = appData.pi_mon_status || null;
  setRunningUI(initial);
  if (initial && initial.running) startPolling();
}


/* =========================================================
   5) Ping UI
   ========================================================= */
function initPingUi() {
  const btn = document.getElementById('pingBtn');
  const overlay = document.getElementById('pingOverlay');
  const txt = document.getElementById('pingOverlayText');
  const bar = document.getElementById('pingOverlayBar');
  const out = document.getElementById('pingOverlayOut');
  const titleEl = document.getElementById('pingOverlayTitle');
  const againBtn = document.getElementById('pingOverlayAgain');
  const closeBtn = document.getElementById('pingOverlayClose');

  if (!btn || !overlay || !txt || !bar || !out || !titleEl) {
    return;
  }

  let pingTimer = null;
  let pingRunning = false;
  let pollTries = 0;

  function showOverlay() {
    overlay.style.display = 'flex';
  }

  function hideOverlay(force = false) {
    if (pingRunning && !force) return;
    overlay.style.display = 'none';
  }

  function setProgress(done, total) {
    const pct = total ? Math.max(0, Math.min(100, Math.round((done / total) * 100))) : 0;
    bar.style.width = pct + '%';
  }

  function setBusy(isBusy) {
    pingRunning = isBusy;

    btn.classList.toggle('btn-disabled', isBusy);
    btn.disabled = isBusy;

    if (againBtn) {
      againBtn.classList.toggle('btn-disabled', isBusy);
      againBtn.disabled = isBusy;
    }

    if (closeBtn) {
      closeBtn.classList.toggle('btn-disabled', isBusy);
      closeBtn.disabled = isBusy;
    }
  }

  function resetUi() {
    titleEl.textContent = tr('ping.running_title', 'Verbindungstest läuft…');
    txt.textContent = tr('overlay.starting', 'Starte…');
    out.textContent = '—';
    setProgress(0, 30);
  }

  function stopPolling() {
    if (pingTimer) {
      clearInterval(pingTimer);
      pingTimer = null;
    }
  }

  function classifyPingQuality(s, total, recv) {
    const sent = Number(s.count || total || 30);
    const rec = Number(recv || 0);

    if (!sent || sent <= 0) {
      return { level: 'unknown', label: tr('common.unknown', 'Unbekannt'), loss: null };
    }

    const lost = Math.max(0, sent - rec);
    const loss = Math.round((lost * 1000) / sent) / 10;

    const minMs = (s.min_ms != null) ? Number(s.min_ms) : null;
    const maxMs = (s.max_ms != null) ? Number(s.max_ms) : null;
    const avgMs = (s.avg_ms != null) ? Number(s.avg_ms) : null;

    if (minMs === null || maxMs === null || avgMs === null) {
      if (loss === 0) return { level: 'gut', label: tr('ping.quality_good', 'Gute Verbindung'), loss };
      if (loss < 3) return { level: 'grenzwertig', label: tr('ping.quality_ok', 'Könnte funktionieren'), loss };
      return { level: 'nicht_spielbar', label: tr('ping.quality_bad', 'Nicht mehr spielbar'), loss };
    }

    if (loss === 0 && avgMs <= 30 && maxMs <= 60) {
      return { level: 'super', label: tr('ping.quality_super', 'Super Verbindung'), loss };
    }
    if (loss < 1 && avgMs <= 60 && maxMs <= 120) {
      return { level: 'gut', label: tr('ping.quality_good', 'Gute Verbindung'), loss };
    }
    if (loss < 3 && avgMs <= 120 && maxMs <= 300) {
      return { level: 'grenzwertig', label: tr('ping.quality_ok', 'Könnte funktionieren'), loss };
    }
    return { level: 'nicht_spielbar', label: tr('ping.quality_bad', 'Nicht mehr spielbar'), loss };
  }

  async function startPing() {
    if (pingRunning) return;

    resetUi();
    showOverlay();
    setBusy(true);
    pollTries = 0;

    try {
      const r = await fetch('/wifi/ping/start', {
        method: 'POST',
        cache: 'no-store'
      });

      const j = await r.json().catch(() => ({
        ok: false,
        msg: tr('ping.invalid_response', 'Ungültige Antwort')
      }));

      if (!j.ok) {
        titleEl.textContent = tr('ping.failed_title', 'Verbindungstest fehlgeschlagen');
        txt.textContent = j.msg || tr('ping.could_not_start', 'Ping konnte nicht gestartet werden.');
        out.textContent = j.msg || tr('common.error', 'Fehler');
        setBusy(false);
        return;
      }

      const jobId = j.job_id;
      const total = 30;

      pingTimer = setInterval(async () => {
        pollTries += 1;

        try {
          const rs = await fetch('/wifi/ping/status/' + jobId, { cache: 'no-store' });
          const s = await rs.json().catch(() => ({
            ok: false,
            msg: tr('ping.invalid_response', 'Ungültige Antwort')
          }));

          if (!s.ok) {
            stopPolling();
            titleEl.textContent = tr('ping.failed_title', 'Verbindungstest fehlgeschlagen');
            txt.textContent = s.msg || tr('ping.status_error', 'Fehler beim Status.');
            out.textContent = s.msg || tr('common.error', 'Fehler');
            setBusy(false);
            return;
          }

          const prog = Number(s.progress || 0);
          const recv = Number(s.received || 0);

          txt.textContent = tr('ping.progress', '{prog} von {total} Paketen… (empfangen: {recv})', {
            prog: prog,
            total: total,
            recv: recv
          });

          setProgress(prog, total);

          if (s.done) {
            stopPolling();

            const sent = Number(s.count || total);
            const q = classifyPingQuality(s, total, recv);

            let result = tr('ping.result_received', '{recv} von {sent} Paketen wurden erfolgreich empfangen.', {
              recv: recv,
              sent: sent
            });

            if (q.loss != null) {
              result += '\n' + tr('ping.packet_loss', 'Paketverlust: {loss}%', {
                loss: q.loss
              });
            }

            if (s.min_ms != null && s.max_ms != null && s.avg_ms != null) {
              result += '\n' + tr('ping.stats', 'Schnellstes: {min} ms · Langsamstes: {max} ms · Durchschnitt: {avg} ms', {
                min: s.min_ms,
                max: s.max_ms,
                avg: s.avg_ms
              });
            }

            if (s.error) {
              result += '\n' + tr('ping.note', 'Hinweis: {error}', {
                error: s.error
              });
            }

            const via = (s && s.iface_label) ? (String(s.iface_label) + '\n') : '';

            out.textContent = q && q.label
              ? via + tr('ping.quality_result', 'Verbindungsqualität: {label}', { label: q.label }) + '\n' + result
              : via + result;

            titleEl.textContent = tr('ping.completed_title', 'Verbindungstest abgeschlossen');
            txt.textContent = tr('ping.completed_text', 'TEST erfolgreich durchgeführt. Ergebnis: {label}', {
              label: q && q.label ? q.label : tr('common.unknown', 'Unbekannt')
            });

            setProgress(total, total);
            setBusy(false);
          }
        } catch (e) {
          if (pollTries > 120) {
            stopPolling();
            titleEl.textContent = tr('ping.aborted_title', 'Verbindungstest abgebrochen');
            txt.textContent = tr('ping.timeout', 'Timeout.');
            out.textContent = tr('ping.timeout_result', 'Verbindungstest abgebrochen (Timeout).');
            setBusy(false);
          }
        }
      }, 600);
    } catch (e) {
      stopPolling();
      titleEl.textContent = tr('ping.failed_title', 'Verbindungstest fehlgeschlagen');
      txt.textContent = tr('ping.failed_short', 'Fehlgeschlagen.');
      out.textContent = tr('ping.failed_message', 'Verbindungstest fehlgeschlagen.');
      setBusy(false);
    }
  }

  document.addEventListener('keydown', (ev) => {
    if (ev && ev.key === 'Escape') {
      hideOverlay();
    }
  });

  btn.addEventListener('click', startPing);

  if (againBtn) {
    againBtn.addEventListener('click', startPing);
  }

  if (closeBtn) {
    closeBtn.addEventListener('click', () => hideOverlay());
  }
}


/* =========================================================
   6) WLAN Signal abrufen
   ========================================================= */
async function fetchWifiSignal() {
  const out = document.getElementById('wifiSignalOut');
  const btn = document.getElementById('wifiSignalBtn');
  const appUrls = window.app_urls || {};
  const wifiSignalUrl = appUrls.api_wifi_signal;

  if (!wifiSignalUrl) {
    if (out) out.textContent = tr('common.not_available_short', 'n/a');
    return;
  }

  if (btn) {
    btn.classList.add('btn-disabled');
    btn.disabled = true;
  }

  try {
    const r = await fetch(wifiSignalUrl, { cache: 'no-store' });
    const j = await r.json();

    if (out) {
      out.textContent = (j && j.signal !== null && j.signal !== undefined)
        ? (String(j.signal) + '%')
        : tr('common.not_available_short', 'n/a');
    }
  } catch (e) {
    if (out) out.textContent = tr('common.not_available_short', 'n/a');
  } finally {
    if (btn) {
      btn.classList.remove('btn-disabled');
      btn.disabled = false;
    }
  }
}

window.fetchWifiSignal = fetchWifiSignal;


/* =========================================================
   7) AP-Internet für verbundene Geräte
   ========================================================= */
function initApClientInternetUi(appUrls) {
  const statusUrl = appUrls.api_ap_client_internet_status;
  const card = document.getElementById('apClientInternetCard');
  const dot = document.getElementById('apClientInternetDot');
  const textEl = document.getElementById('apClientInternetText');
  const hintEl = document.getElementById('apClientInternetHint');
  if (!statusUrl || !card || !dot || !textEl || !hintEl) return;

function applyState(ok, note) {
  card.classList.remove('ap-internet-green', 'ap-internet-red');
  dot.classList.remove('dot-green', 'dot-red', 'dot-gray');

  if (ok) {
    card.classList.add('ap-internet-green');
    dot.classList.add('dot-green');
    textEl.textContent = note || tr('ap_internet.clients_online', 'AP clients have internet access');
    hintEl.textContent = tr('ap_internet.hint_online', 'Green = devices connected to the Raspberry Pi access point can access the internet.');
  } else {
    card.classList.add('ap-internet-red');
    dot.classList.add('dot-red');
    textEl.textContent = note || tr('ap_internet.clients_offline', 'AP clients currently have no internet access');
    hintEl.textContent = tr('ap_internet.hint_offline', 'Red = devices connected to the Raspberry Pi access point currently cannot access the internet.');
  }
}

  async function refresh() {
    try {
      const r = await fetch(statusUrl, { cache: 'no-store' });
      const j = await r.json();
      applyState(!!(j && j.client_internet), j && j.note ? String(j.note) : '');
    } catch (e) {
      applyState(false, 'Status konnte nicht gelesen werden.');
    }
  }

  refresh();
  window.setInterval(refresh, 10000);
}


/* =========================================================
   8) Playercam / PipeWire helper
   ========================================================= */
function initPlayercamPipewireUi() {
  const btn = document.getElementById('playercamPipewireBtn');
  if (!btn) return;

  function fallbackCopy(text) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', 'readonly');
    ta.style.position = 'fixed';
    ta.style.left = '-9999px';
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand('copy');
    } catch (e) {}
    document.body.removeChild(ta);
  }

  btn.addEventListener('click', () => {
    const flagUrl = btn.getAttribute('data-flag-url') || 'chrome://flags/#enable-webrtc-pipewire-camera';

    try {
      if (navigator.clipboard && window.isSecureContext) {
        navigator.clipboard.writeText(flagUrl).catch(() => fallbackCopy(flagUrl));
      } else {
        fallbackCopy(flagUrl);
      }
    } catch (e) {
      fallbackCopy(flagUrl);
    }

    try {
      window.open(flagUrl, '_blank', 'noopener,noreferrer');
    } catch (e) {}

    window.alert(tr(
      'playercam.flag_copied_alert',
      'Chrome may block direct opening of chrome://flags. The address was copied. Paste it into the Chrome address bar, set “PipeWire Camera support” to Disabled and restart Chrome.'
    ));
  });
}


/* =========================================================
   9) Video Modal ohne Bootstrap
   ========================================================= */
function initVideoModalUi() {
  const overlay = document.getElementById('videoModalOverlay');
  const content = document.getElementById('videoModalContent');
  const closeBtn = document.getElementById('videoModalClose');

  if (!overlay || !content || !closeBtn) return;

  function isYoutubeUrl(url) {
    return /youtube\.com|youtu\.be/.test(String(url || ''));
  }

  function openVideoModal(videoUrl) {
    if (!videoUrl) return;

    content.innerHTML = '';

    if (isYoutubeUrl(videoUrl)) {
      const iframe = document.createElement('iframe');

      iframe.src = videoUrl;
      iframe.className = 'video-modal-iframe';
      iframe.allow = 'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share';
      iframe.allowFullscreen = true;
      iframe.referrerPolicy = 'strict-origin-when-cross-origin';

      content.appendChild(iframe);
    } else {
      const video = document.createElement('video');

      video.className = 'video-modal-player';
      video.src = videoUrl;
      video.controls = true;
      video.playsInline = true;
      video.autoplay = true;

      content.appendChild(video);

      try {
        video.play().catch(() => {});
      } catch (e) {}
    }

    overlay.classList.add('is-open');
    overlay.setAttribute('aria-hidden', 'false');
    document.body.classList.add('video-modal-open');
  }

  function closeVideoModal() {
    const video = content.querySelector('video');

    if (video) {
      try {
        video.pause();
        video.removeAttribute('src');
        video.load();
      } catch (e) {}
    }

    content.innerHTML = '';

    overlay.classList.remove('is-open');
    overlay.setAttribute('aria-hidden', 'true');
    document.body.classList.remove('video-modal-open');
  }

  document.addEventListener('click', (ev) => {
    const btn = ev.target.closest('.show_video');
    if (!btn) return;

    ev.preventDefault();

    const videoUrl = btn.getAttribute('data-video-url');
    openVideoModal(videoUrl);
  });

  closeBtn.addEventListener('click', closeVideoModal);

  overlay.addEventListener('click', (ev) => {
    if (ev.target === overlay) {
      closeVideoModal();
    }
  });

  document.addEventListener('keydown', (ev) => {
    if (ev.key === 'Escape' && overlay.classList.contains('is-open')) {
      closeVideoModal();
    }
  });

  window.openVideoModal = openVideoModal;
  window.closeVideoModal = closeVideoModal;
}


/* =========================================================
   AP-Verbindungs-Hinweis nur einmal pro Browser-Session
   ========================================================= */
function initApConnectionNotice() {
  const notice = document.getElementById('apConnectionNotice');
  const okBtn = document.getElementById('apConnectionNoticeOk');
  if (!notice || !okBtn) return;

  const hostname = window.location.hostname;
  const isLocalhost = hostname === '127.0.0.1' || hostname === 'localhost' || hostname === '::1';

  const apStorageKey     = 'autodarts_ap_connection_notice_ok_v2';
  const updateStorageKey = 'autodarts_wp_update_notice_session';
  const updateAvailable  = notice.dataset.updateAvailable === 'true';
  const updateVersion    = (notice.dataset.updateVersion  || '').trim();
  const updateInstalled  = (notice.dataset.updateInstalled || '').trim();

  const showAp     = !isLocalhost && (() => { try { return window.sessionStorage.getItem(apStorageKey) !== '1'; } catch(e){ return true; } })();
  const showUpdate = updateAvailable && (() => { try { return window.sessionStorage.getItem(updateStorageKey) !== '1'; } catch(e){ return true; } })();

  if (!showAp && !showUpdate) return;

  if (showAp) {
    const sec = document.getElementById('apNoticeSection');
    if (sec) sec.hidden = false;
  }
  if (showUpdate) {
    const sec = document.getElementById('apUpdateSection');
    const body = document.getElementById('apUpdateBody');
    if (sec) sec.hidden = false;
    if (body) {
      const installed = updateInstalled || '?';
      const latest    = updateVersion;
      body.textContent = `Dein Webpanel (${installed}) kann auf Version ${latest} aktualisiert werden. Bitte update das Webpanel bei Gelegenheit über den Admin-Bereich.`;
    }
  }

  const storageKey = apStorageKey;

  let lockedScrollY = 0;

  function lockPageScroll() {
    lockedScrollY = window.scrollY || document.documentElement.scrollTop || 0;
    document.body.classList.add('ap-connection-notice-open');
    document.body.style.position = 'fixed';
    document.body.style.top = '-' + lockedScrollY + 'px';
    document.body.style.left = '0';
    document.body.style.right = '0';
    document.body.style.width = '100%';
  }

  function unlockPageScroll() {
    document.body.classList.remove('ap-connection-notice-open');
    document.body.style.position = '';
    document.body.style.top = '';
    document.body.style.left = '';
    document.body.style.right = '';
    document.body.style.width = '';
    window.scrollTo(0, lockedScrollY || 0);
  }

  function closeNotice() {
    try { window.sessionStorage.setItem(apStorageKey, '1'); } catch (e) {}
    if (showUpdate) { try { window.sessionStorage.setItem(updateStorageKey, '1'); } catch (e) {} }
    notice.classList.remove('is-visible');
    notice.hidden = true;
    notice.setAttribute('aria-hidden', 'true');
    unlockPageScroll();
  }

  // Wichtig: Der Hinweis darf nicht durch Scrollen oder Klick daneben verschwinden.
  // Nur der OK-Button gibt die Seite wieder frei.
  notice.addEventListener('wheel', function(ev) {
    if (!ev.target.closest('.ap-connection-card')) ev.preventDefault();
  }, { passive: false });

  notice.addEventListener('touchmove', function(ev) {
    if (!ev.target.closest('.ap-connection-card')) ev.preventDefault();
  }, { passive: false });

  lockPageScroll();
  notice.hidden = false;
  notice.setAttribute('aria-hidden', 'false');
  window.requestAnimationFrame(() => notice.classList.add('is-visible'));

  okBtn.addEventListener('click', closeNotice);

  try { okBtn.focus({ preventScroll: true }); } catch (e) { try { okBtn.focus(); } catch (_e) {} }
}


/* =========================================================
   Webpanel Update-Kanal Toggle (Stable / Beta)
   ========================================================= */
function initWebpanelChannelToggle(appUrls) {
  const toggle = document.getElementById('webpanelBetaToggle');
  const label = document.getElementById('webpanelBetaLabel');
  const status = document.getElementById('webpanelChannelStatus');
  const url = appUrls && appUrls.api_webpanel_channel;

  if (!toggle || !url) return;

  toggle.addEventListener('change', async function () {
    const isBeta = toggle.checked;
    const channel = isBeta ? 'beta' : 'stable';

    toggle.disabled = true;
    if (status) status.textContent = tr('admin.webpanel_channel_saving', 'Wird gespeichert…');

    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
        body: JSON.stringify({ channel })
      });
      const data = await res.json();
      if (data && data.ok) {
        if (label) {
          label.style.color = isBeta ? '#ffb347' : '#aaa';
          label.textContent = isBeta
            ? tr('admin.webpanel_channel_beta', 'Beta')
            : tr('admin.webpanel_channel_stable', 'Stable');
        }
        if (status) { status.textContent = data.message || ''; status.style.color = '#6be26b'; }
      } else {
        toggle.checked = !isBeta;
        if (status) { status.textContent = (data && data.message) || tr('admin.webpanel_channel_error', 'Fehler beim Speichern.'); status.style.color = '#ff6b6b'; }
      }
    } catch (e) {
      toggle.checked = !isBeta;
      if (status) { status.textContent = tr('admin.webpanel_channel_error', 'Fehler beim Speichern.'); status.style.color = '#ff6b6b'; }
    } finally {
      toggle.disabled = false;
    }
  });
}

/* =========================================================
   Kalibrierungs-Spinne (Dartscheiben-Konfigurator)
   ========================================================= */
function initCalibrationSpider(appUrls) {
  const toggleBtn = document.getElementById('calibrationSpiderToggle');
  const mtimeEl   = document.getElementById('calibrationMtimeDisplay');
  const dartsUrl  = appUrls && appUrls.darts_url;
  const mtimeUrl  = appUrls && appUrls.api_calibration_mtime;

  if (!toggleBtn || !dartsUrl) return;

  const NS = 'http://www.w3.org/2000/svg';
  let spiderVisible = false;
  let calibData     = null;
  let geomData      = null;

  // Letzte Kalibrierungs-Zeit laden
  if (mtimeUrl && mtimeEl) {
    fetch(mtimeUrl)
      .then(r => r.json())
      .then(d => {
        if (d.exists && d.display) {
          mtimeEl.textContent = tr('account.spider_last_cal', 'Letzte Kalibrierung:') + ' ' + d.display;
        }
      })
      .catch(() => {});
  }

  function drawSpider(camId) {
    const svg = document.getElementById('cam-spider-' + camId);
    if (!svg) return;
    const camGeo  = geomData && geomData.cams && geomData.cams[camId];
    const camData = calibData && calibData[String(camId)];
    if (!camData) return;

    const w = camGeo ? camGeo.width  : 1280;
    const h = camGeo ? camGeo.height : 720;
    svg.setAttribute('viewBox', '0 0 ' + w + ' ' + h);
    svg.innerHTML = '';

    const rings = [
      { pts: camData.doubleOuterPoints, stroke: '#00ff88' },
      { pts: camData.doubleInnerPoints, stroke: '#00ff88' },
      { pts: camData.trebleOuterPoints, stroke: '#ffaa00' },
      { pts: camData.trebleInnerPoints, stroke: '#ffaa00' },
    ];
    for (const ring of rings) {
      if (!ring.pts || !ring.pts.length) continue;
      const poly = document.createElementNS(NS, 'polygon');
      poly.setAttribute('points', ring.pts.map(p => p.join(',')).join(' '));
      poly.setAttribute('fill', 'none');
      poly.setAttribute('stroke', ring.stroke);
      poly.setAttribute('stroke-width', '2');
      poly.setAttribute('opacity', '0.9');
      svg.appendChild(poly);
    }

    if (camData.bull && camData.doubleOuterPoints) {
      const [bx, by] = camData.bull;
      for (const [px, py] of camData.doubleOuterPoints) {
        const line = document.createElementNS(NS, 'line');
        line.setAttribute('x1', bx); line.setAttribute('y1', by);
        line.setAttribute('x2', px); line.setAttribute('y2', py);
        line.setAttribute('stroke', '#ffffff');
        line.setAttribute('stroke-width', '1');
        line.setAttribute('opacity', '0.35');
        svg.appendChild(line);
      }
      const dot = document.createElementNS(NS, 'circle');
      dot.setAttribute('cx', bx); dot.setAttribute('cy', by);
      dot.setAttribute('r', '6');
      dot.setAttribute('fill', '#ff4444');
      dot.setAttribute('opacity', '0.9');
      svg.appendChild(dot);
    }
  }

  function updateCamStatus() {
    if (!geomData || !geomData.cams) return;
    for (let i = 0; i < 3; i++) {
      const el  = document.getElementById('cam-status-' + i);
      if (!el) continue;
      const cam = geomData.cams[i];
      if (!cam) { el.textContent = ''; continue; }
      if (cam.calibrating) {
        el.textContent = 'Kalibrierung läuft…'; el.style.color = '#ffaa00';
      } else if (cam.fit_failed) {
        el.textContent = '✗ Fehler'; el.style.color = '#ff6b6b';
      } else if (cam.calibrated) {
        el.textContent = '✓ kalibriert'; el.style.color = '#6be26b';
      } else {
        el.textContent = 'nicht kalibriert'; el.style.color = '#888';
      }
    }
  }

  toggleBtn.addEventListener('click', async function () {
    if (!calibData) {
      toggleBtn.disabled = true;
      toggleBtn.querySelector('[data-key]') && (toggleBtn.querySelector('[data-key]').textContent = 'Lade…');
      try {
        const [geomRes, ellipsesRes] = await Promise.all([
          fetch(dartsUrl + '/api/config/calibration/geometry'),
          fetch(dartsUrl + '/api/config/calibration/ellipses')
        ]);
        geomData  = await geomRes.json();
        calibData = await ellipsesRes.json();
        updateCamStatus();
        for (let i = 0; i < 3; i++) drawSpider(i);
      } catch (e) {
        toggleBtn.disabled = false;
        toggleBtn.querySelector('[data-key]') && (toggleBtn.querySelector('[data-key]').textContent = 'Fehler beim Laden');
        return;
      }
      toggleBtn.disabled = false;
    }

    spiderVisible = !spiderVisible;
    document.querySelectorAll('.cam-spider').forEach(svg => {
      svg.style.display = spiderVisible ? 'block' : 'none';
    });
    const label = toggleBtn.querySelector('[data-key]');
    if (label) {
      label.setAttribute('data-key', spiderVisible ? 'account.spider_hide' : 'account.spider_show');
      label.textContent = spiderVisible
        ? tr('account.spider_hide', 'Kalibrierung ausblenden')
        : tr('account.spider_show', 'Kalibrierung anzeigen');
    }
  });
}
