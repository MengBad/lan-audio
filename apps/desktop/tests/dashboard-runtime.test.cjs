const test = require('node:test');
const assert = require('node:assert/strict');
const { describeConnection, readBufferSample, createRefreshGate } = require('../web/dashboard-runtime.js');

function snapshot(service, session, devices, extra = {}) {
  return { service_status: service, connected_devices: devices, capture_buffer_ms: 26,
    service_snapshot: { state: session, metrics: { buffered_ms: 0 } }, ...extra };
}

test('discovery, handshaking and restart never masquerade as streaming', () => {
  for (const [service, session, devices, expected, action] of [
    ['not_started', 'disconnected', 0, 'idle', 'start'],
    ['starting', 'disconnected', 0, 'starting', null],
    ['running', 'disconnected', 0, 'waiting', 'stop'],
    ['running', 'negotiated', 0, 'connecting', 'stop'],
    ['running', 'recovering', 1, 'recovering', 'stop'],
    ['running', 'disconnected', 1, 'connected', 'stop'],
    ['running', 'streaming', 1, 'streaming', 'stop'],
    ['stopping', 'streaming', 1, 'stopping', null],
    ['error', 'streaming', 0, 'error', 'start'],
  ]) {
    const view = describeConnection(snapshot(service, session, devices));
    assert.equal(view.status, expected);
    assert.equal(view.action, action);
  }
  assert.equal(describeConnection(snapshot('running', 'streaming', 2, { transport_mode: 'usb' })).transport, 'usb');
  assert.equal(describeConnection(snapshot('running', 'streaming', 1), true).action, null);
  assert.equal(describeConnection(null).status, 'loading');
});

test('only reported nonnegative capture buffer data with an active receiver becomes a sample', () => {
  assert.equal(readBufferSample(snapshot('running', 'streaming', 1)), 26);
  assert.equal(readBufferSample(snapshot('running', 'streaming', 0)), null);
  assert.equal(readBufferSample(snapshot('not_started', 'streaming', 1)), null);
  for (const value of [undefined, NaN, Infinity, -1, '20']) {
    assert.equal(readBufferSample(snapshot('running', 'streaming', 1, {
      capture_buffer_ms: value,
    })), null);
  }
  assert.equal(readBufferSample(snapshot('running', 'streaming', 1, {
    capture_buffer_ms: 0,
  })), 0);
});

test('periodic refresh shares the read; control refresh schedules a single new snapshot', async () => {
  const readers = [];
  const refresh = createRefreshGate(() => new Promise(resolve => readers.push(resolve)));
  const first = refresh();
  assert.strictEqual(refresh(), first);
  const after = refresh({ afterCurrent: true });
  assert.strictEqual(refresh({ afterCurrent: true }), after);
  await Promise.resolve();
  assert.equal(readers.length, 1);
  readers[0]('old');
  assert.equal(await first, 'old');
  await Promise.resolve();
  assert.equal(readers.length, 2);
  readers[1]('new');
  assert.equal(await after, 'new');
});

test('gate recovers after a failed read and honors a queued refresh', async () => {
  let calls = 0;
  const refresh = createRefreshGate(async () => {
    if (++calls === 1) throw Error('read failed');
    return calls;
  });
  const first = refresh();
  const after = refresh({ afterCurrent: true });
  await assert.rejects(first, /read failed/);
  assert.equal(await after, 2);
  assert.equal(await refresh(), 3);
});
