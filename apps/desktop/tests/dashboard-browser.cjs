const assert = require('node:assert/strict');
const { pathToFileURL } = require('node:url');
const { resolve } = require('node:path');
const { chromium } = require('playwright');

const app = pathToFileURL(resolve(__dirname, '../web/index.html')).href;

async function check() {
  const browser = await chromium.launch({
    headless: true,
    executablePath: process.env.LAN_AUDIO_CHROMIUM || undefined,
  });
  try {
    const page = await browser.newPage({ viewport: { width: 400, height: 580 }, locale: 'en-US' });
    const errors = [];
    page.on('pageerror', error => errors.push(String(error)));
    await page.addInitScript(() => {
      const fixture = window.fixture = {
        hidden: false, calls: [], status: 'not_started', session: 'disconnected', devices: 0,
      };
      Object.defineProperty(document, 'hidden', { get: () => fixture.hidden, configurable: true });
      const snapshot = () => ({
        service_status: fixture.status,
        service_snapshot: { state: fixture.session, mode: 'balanced', data_plane: 'v2_header',
          effective_codec: 'opus', metrics: { buffered_ms: 28, rtt_ms: 7 } },
        audio_source: 'windows_loopback',
        codec_selection: 'opus',
        data_plane_format: 'v2_header',
        connected_devices: fixture.devices,
        capture_buffer_ms: fixture.devices ? 28 : null,
        recent_clients: fixture.devices ? ['Demo Android'] : [],
        local_ip: '192.0.2.42', ws_port: 7877, udp_port: 7879, connect_address: '192.0.2.42:7877',
        transport_mode: 'wifi', version: '1.23', protocol_version: 2, rollback_available: true,
        android_volume_pct: 55, metrics: { tx_packets: fixture.devices ? 1000 : 0,
          capture_device_name: '<b>Fixture only</b>' },
        logs: ['[0] Fixture diagnostic event'],
      });
      window.__TAURI__ = { core: { invoke: async (command, payload) => {
        fixture.calls.push(command);
        if (command === 'get_desktop_snapshot') return snapshot();
        if (command === 'issue_report_context') return ['Windows sender', '2.0.1'];
        if (command === 'open_issue_report') {
          fixture.issuePayload = payload;
          if (fixture.failIssue) throw Error('Fixture opener failed');
          return;
        }
        if (command === 'list_adb_devices') return [];
        if (command === 'get_connection_qr_svg') {
          // Deliberately not a scannable code: this fixture never connects.
          return '<svg viewBox="0 0 16 16" role="img"><path d="M1 1h4v4H1zM10 1h4v4h-4zM1 10h4v4H1zM7 7h3v3H7zM12 10h3v3h-3zM5 12h2v3H5zM2 7h2v2H2z" fill="white"/></svg>';
        }
        if (command === 'start_service') { fixture.status = 'running'; return snapshot(); }
        if (command === 'stop_service') {
          fixture.status = 'not_started'; fixture.session = 'disconnected'; fixture.devices = 0;
          return snapshot();
        }
        throw Error('Unexpected fixture call: ' + command);
      } } };
    });
    await page.goto(app);

    const heading = page.locator('#statusHeadline');
    const verifyHeading = value => page.waitForFunction(s => document.getElementById('statusHeadline').textContent === s, value);
    await verifyHeading('Ready to send audio');
    const themeId = () => page.locator('html').getAttribute('data-theme');
    assert.equal(await themeId(), 'island');
    const contrast = async () => page.evaluate(() => {
      const main = getComputedStyle(document.querySelector('.hero-card'));
      const ink = getComputedStyle(document.querySelector('.station-headline')).color;
      const luminance = rgb => {
        const values = rgb.match(/[0-9.]+/g).slice(0, 3).map(x => Number(x) / 255)
          .map(x => x <= .04045 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4));
        return values[0] * .2126 + values[1] * .7152 + values[2] * .0722;
      };
      const [dark, light] = [luminance(main.backgroundColor), luminance(ink)].sort((a,b) => a-b);
      return (light + .05) / (dark + .05);
    });
    for (const theme of ['island', 'console']) {
      await page.selectOption('#themeToggle', theme);
      assert.equal(await themeId(), theme);
      await page.setViewportSize({ width: 360, height: 660 });
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
      assert.ok(await contrast() >= 4.5);
    }
    await page.reload();
    await verifyHeading('Ready to send audio');
    assert.equal(await themeId(), 'console');
    await page.selectOption('#themeToggle', 'system');
    await page.emulateMedia({ colorScheme: 'dark' });
    await page.waitForFunction(() => document.documentElement.dataset.theme === 'console');
    await page.emulateMedia({ colorScheme: 'light' });
    await page.waitForFunction(() => document.documentElement.dataset.theme === 'island');
    await page.selectOption('#themeToggle', 'console');
    assert.equal(await themeId(), 'console');
    await page.reload();
    await verifyHeading('Ready to send audio');
    assert.equal(await themeId(), 'console');
    await page.selectOption('#themeToggle', 'system');
    await page.reload();
    await verifyHeading('Ready to send audio');
    assert.equal(await page.locator('#themeToggle').inputValue(), 'system');
    assert.equal(await themeId(), 'island');
    for (const [old, expected] of [['dark','console'], ['light','island'], ['auto','island'], ['system','island'], ['bad','island']]) {
      await page.evaluate(value => localStorage.setItem('lan_audio_theme', value), old);
      await page.reload();
      await verifyHeading('Ready to send audio');
      assert.equal(await themeId(), expected);
    }
    await page.setViewportSize({ width: 520, height: 650 });

    assert.equal(await page.locator('#settingsDetails').getAttribute('open'), null);
    assert.equal(await page.locator('#logPane').textContent(), '');
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
    const report = page.getByRole('button', { name: 'Report a problem' });
    const preview = page.getByRole('dialog', { name: 'Preview public issue' });
    await report.click();
    assert.match(await preview.innerText(), /Windows sender · v2.0.1/);
    assert.doesNotMatch(await preview.innerText(), /192\.0\.2\.42|Fixture diagnostic event/);
    await preview.getByLabel('Issue category').selectOption('AUDIO');
    await preview.getByRole('button', { name: 'Cancel' }).click();
    assert.equal(await preview.isHidden(), true);
    assert.equal(await page.evaluate(() => fixture.issuePayload), undefined);
    await report.click();
    await preview.getByLabel('Issue category').selectOption('DISCOVERY');
    await page.evaluate(() => { fixture.failIssue = true; });
    await preview.getByRole('button', { name: 'Continue to GitHub' }).click();
    await preview.getByRole('alert').waitFor();
    await page.evaluate(() => { fixture.failIssue = false; });
    await preview.getByRole('button', { name: 'Continue to GitHub' }).click();
    await preview.waitFor({ state: 'hidden' });
    assert.deepEqual(await page.evaluate(() => fixture.issuePayload), { category: 'DISCOVERY' });
    const primary = page.getByRole('button', { name: 'Start Streaming' });
    assert.equal(await primary.isEnabled(), true);
    if (process.env.LAN_AUDIO_SCREENSHOT) {
      await page.screenshot({ path: resolve(process.env.LAN_AUDIO_SCREENSHOT, 'lan-audio-vnext-desktop-idle.png') });
    }
    await primary.click();
    await verifyHeading('Waiting for your phone');
    assert.equal(await page.locator('#latencyCard').isHidden(), true);
    assert.equal(await page.locator('#qrPanel').isVisible(), true);
    await page.evaluate(() => { fixture.session = 'recovering'; fixture.devices = 1; });
    await verifyHeading('Restoring the connection');
    await page.evaluate(() => { fixture.session = 'streaming'; });
    await verifyHeading('Streaming audio');
    assert.equal(await page.locator('#latencyValue').textContent(), '28 ms');
    assert.equal(await page.locator('#latencyTitle').textContent(), 'Capture Buffer');
    assert.match(await page.locator('#receiverCount').textContent(), /1/);

    await page.selectOption('#langSelect', 'zh');
    await verifyHeading('正在推流');
    await page.selectOption('#langSelect', 'en');
    await verifyHeading('Streaming audio');
    await page.emulateMedia({ reducedMotion: 'reduce' });
    assert.equal(await page.locator('#qrPanel').evaluate(el => getComputedStyle(el).animationName), 'none');
    const cssMotion = await page.locator('#primaryActionBtn').evaluate(el => getComputedStyle(el).transitionDuration);
    assert.equal(cssMotion, '0s');
    if (process.env.LAN_AUDIO_SCREENSHOT) {
      assert.equal(await page.locator('#primaryActionBtn').evaluate(el => getComputedStyle(el).borderTopWidth), '2px');
      for (const theme of ['island', 'console']) {
        await page.selectOption('#themeToggle', theme);
        await page.screenshot({ path: resolve(process.env.LAN_AUDIO_SCREENSHOT, `desktop-${theme}-streaming.png`) });
      }
    }

    await page.locator('#logsSummary').click();
    await page.waitForFunction(() => !!document.querySelector('#logPane .log-line'));
    const log = await page.locator('#logPane .log-line').elementHandle();
    await page.locator('#debugSummary').click();
    await page.waitForFunction(() => document.getElementById('debugState').textContent.includes('<b>Fixture only</b>'));
    assert.equal(await page.locator('#debugState b').count(), 0);
    await page.waitForFunction(() => fixture.calls.filter(c => c === 'get_desktop_snapshot').length >= 5);
    assert.equal(await log.evaluate(element => element.isConnected), true);
    await page.evaluate(() => {
      fixture.hidden = true;
      document.dispatchEvent(new Event('visibilitychange'));
    });
    const count = await page.evaluate(() => fixture.calls.filter(c => c === 'get_desktop_snapshot').length);
    await page.waitForTimeout(2200);
    assert.equal(await page.evaluate(() => fixture.calls.filter(c => c === 'get_desktop_snapshot').length), count);
    await page.evaluate(() => {
      fixture.hidden = false;
      document.dispatchEvent(new Event('visibilitychange'));
    });
    await page.waitForFunction(previous => fixture.calls.filter(c => c === 'get_desktop_snapshot').length > previous, count);
    await page.getByRole('button', { name: 'Stop Streaming' }).click();
    await verifyHeading('Ready to send audio');
    assert.equal(await page.locator('#qrPanel').isHidden(), true);
    assert.equal(await heading.isVisible(), true);
    assert.deepEqual(errors, []);
  } finally {
    await browser.close();
  }
}

check().then(() => console.log('Desktop Chromium smoke passed (synthetic Tauri snapshots only)')).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
