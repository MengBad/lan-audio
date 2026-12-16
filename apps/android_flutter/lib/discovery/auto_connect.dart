class DiscoveryCandidate {
  const DiscoveryCandidate({
    required this.id,
    required this.host,
    required this.source,
  });

  final String id;
  final String host;
  final String source;
}

/// Prefer the previous host when unambiguous. On a clean start, connect only
/// when a single advertising sender is available; a subnet probe alone does
/// not authorize a new first-time auto-connection.
String? chooseAutoConnectId(
  Iterable<DiscoveryCandidate> candidates, {
  required String? recentHost,
}) {
  if (recentHost != null) {
    final matches = candidates.where(
      (candidate) => candidate.host == recentHost,
    );
    return matches.length == 1 ? matches.single.id : null;
  }
  final advertised = candidates.where(
    (candidate) => candidate.source == 'mdns' || candidate.source == 'udp',
  );
  return advertised.length == 1 ? advertised.single.id : null;
}
