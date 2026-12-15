(function (root, factory) {
  const dashboard = factory();
  if (typeof module === 'object' && module.exports) module.exports = dashboard;
  else root.LanAudioDashboard = dashboard;
})(globalThis, function () {
  'use strict';

  function describeConnection(snapshot, pending = false) {
    const service = snapshot?.service_status;
    const transport = snapshot?.transport_mode === 'usb' ? 'usb' : 'wifi';
    const devices = Number.isFinite(snapshot?.connected_devices)
      ? Math.max(0, Math.floor(snapshot.connected_devices)) : 0;
    const result = (status, tone, action = null) => ({ status, tone, action, transport, devices });
    if (!snapshot) return result('loading', 'busy');
    if (service === 'starting') return result('starting', 'busy');
    if (service === 'stopping') return result('stopping', 'busy');
    if (pending) return result('processing', 'busy');
    if (service === 'error') return result('error', 'error', 'start');
    if (service === 'not_started') return result('idle', 'idle', 'start');
    if (service !== 'running') return result('loading', 'busy');

    const session = snapshot.service_snapshot?.state ?? snapshot.session_status;
    if (session === 'recovering' || session === 'reconfiguring') {
      return result('recovering', 'busy', 'stop');
    }
    if (session === 'handshaking' || session === 'negotiated') {
      return result('connecting', 'busy', 'stop');
    }
    if (devices === 0) return result('waiting', 'ready', 'stop');
    return session === 'streaming'
      ? result('streaming', 'live', 'stop')
      : result('connected', 'ready', 'stop');
  }

  function readBufferSample(snapshot) {
    if (snapshot?.service_status !== 'running' || !(snapshot.connected_devices > 0)) return null;
    // Old service_snapshot.buffered_ms is a lossy fallback: it is often
    // seeded with 0 even when the capture backend reports nothing.
    const value = snapshot.capture_buffer_ms;
    return Number.isFinite(value) && value >= 0 ? value : null;
  }

  // Pollers share one in-flight read. A refresh after a control command queues one
  // new read if a pre-command snapshot is still outstanding.
  function createRefreshGate(read) {
    let inFlight = null;
    let queued = null;

    function refresh({ afterCurrent = false } = {}) {
      if (inFlight) {
        if (!afterCurrent) return inFlight;
        if (!queued) {
          const next = () => {
            queued = null;
            return refresh();
          };
          queued = inFlight.then(next, next);
        }
        return queued;
      }

      const current = Promise.resolve().then(read);
      inFlight = current;
      const release = () => {
        if (inFlight === current) inFlight = null;
      };
      current.then(release, release);
      return current;
    }

    return refresh;
  }

  return Object.freeze({ describeConnection, readBufferSample, createRefreshGate });
});
