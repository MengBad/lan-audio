(function () {
  'use strict';
  const key = 'lan_audio_theme';
  const dark = window.matchMedia('(prefers-color-scheme: dark)');
  const normalize = value => {
    if (value === 'system' || value === 'auto') return 'system';
    return value === 'console' || value === 'dark' ? 'console' : 'island';
  };
  const resolve = choice => choice === 'system' ? (dark.matches ? 'console' : 'island') : normalize(choice);
  function onSystemChange(listener) {
    if (dark.addEventListener) dark.addEventListener('change', listener);
    else dark.addListener(listener);
  }
  function load() {
    try { return normalize(window.localStorage.getItem(key)); } catch (_) { return 'island'; }
  }
  function save(value) {
    const selected = normalize(value);
    try { window.localStorage.setItem(key, selected); } catch (_) { /* private storage */ }
    return selected;
  }
  window.LanDashboardTheme = Object.freeze({ load, save, resolve, onSystemChange });
  document.documentElement.dataset.theme = resolve(load());
})();
