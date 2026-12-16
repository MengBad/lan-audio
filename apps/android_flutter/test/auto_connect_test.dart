import 'package:flutter_test/flutter_test.dart';

import '../lib/discovery/auto_connect.dart';

void main() {
  const nearby = DiscoveryCandidate(
    id: 'nearby',
    host: '192.0.2.1',
    source: 'mdns',
  );
  const second = DiscoveryCandidate(
    id: 'second',
    host: '192.0.2.2',
    source: 'udp',
  );
  const probe = DiscoveryCandidate(
    id: 'probe',
    host: '192.0.2.3',
    source: 'probe',
  );
  const sameHost = DiscoveryCandidate(
    id: 'other-port',
    host: '192.0.2.1',
    source: 'mdns',
  );

  test('clean start chooses the sole advertiser', () {
    expect(chooseAutoConnectId([nearby, probe], recentHost: null), 'nearby');
  });

  test('clean start waits for a choice with multiple advertised senders', () {
    expect(chooseAutoConnectId([nearby, second], recentHost: null), isNull);
    expect(chooseAutoConnectId([probe], recentHost: null), isNull);
  });

  test('history selects only its unambiguous matching host', () {
    expect(
      chooseAutoConnectId([nearby, second], recentHost: nearby.host),
      'nearby',
    );
    expect(chooseAutoConnectId([second], recentHost: nearby.host), isNull);
    expect(
      chooseAutoConnectId([nearby, sameHost], recentHost: nearby.host),
      isNull,
    );
  });
}
