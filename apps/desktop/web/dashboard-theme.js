(function () {
  'use strict';
  const key = 'lan_audio_theme';
  const normalize = value => value === 'console' || value === 'dark' ? 'console' : 'island';
  function load() {
    try { return normalize(window.localStorage.getItem(key)); } catch (_) { return 'island'; }
  }
  function save(value) {
    const selected = normalize(value);
    try { window.localStorage.setItem(key, selected); } catch (_) { /* private storage */ }
    return selected;
  }
  window.LanDashboardTheme = Object.freeze({ load, save });
  document.documentElement.dataset.theme = load();
})();
