import 'package:flutter/material.dart';

import '../../connect_history.dart';
import '../tokens/lan_themes.dart';
import 'more_page.dart';

/// Connection UI; discovery, transport and playback stay owned by the app.
class ConnectPage extends StatelessWidget {
  const ConnectPage({
    super.key,
    required this.isZh,
    required this.connectMode,
    required this.onConnectModeChanged,
    required this.isConnecting,
    required this.probeRunning,
    required this.nsdDiscoveryRunning,
    required this.discoveryTimedOut,
    required this.manualHostController,
    required this.servers,
    required this.selectedServerId,
    required this.onServerSelected,
    required this.isRecentHost,
    required this.onConnectSelected,
    required this.onConnectManual,
    required this.onConnectUsb,
    required this.onScanLan,
    required this.wsConnected,
    required this.connectHistory,
  });

  final bool isZh;
  final int connectMode;
  final ValueChanged<int> onConnectModeChanged;
  final bool isConnecting;
  final bool probeRunning;
  final bool nsdDiscoveryRunning;
  final bool discoveryTimedOut;
  final TextEditingController manualHostController;
  final List<MoreServerData> servers;
  final String? selectedServerId;
  final ValueChanged<String> onServerSelected;
  final bool Function(String host) isRecentHost;
  final VoidCallback onConnectSelected;
  final VoidCallback onConnectManual;
  final VoidCallback onConnectUsb;
  final VoidCallback onScanLan;
  final bool wsConnected;
  final List<ConnectHistoryEntry> connectHistory;

  String _t(String zh, String en) => isZh ? zh : en;

  MoreServerData? get _selected {
    for (final server in servers) {
      if (server.serverId == selectedServerId) return server;
    }
    return null;
  }

  bool get _canStart => !isConnecting && !wsConnected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.lan;
    final shape = context.lanShape;
    final modes = <(IconData, String)>[
      (Icons.radar, _t('自动发现', 'Auto discovery')),
      (Icons.edit_outlined, _t('手动输入', 'Manual IP')),
      (Icons.usb, _t('USB 连接', 'USB')),
    ];
    return Scaffold(
      backgroundColor: tokens.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          key: const Key('lan_connection_scroll'),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 610),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Panel(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.hub_outlined,
                          color: tokens.accent,
                          size: 27,
                        ),
                        const SizedBox(height: 10),
                        Semantics(
                          header: true,
                          child: Text(
                            _t('连接到服务器', 'Connect to a sender'),
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: tokens.text,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _t(
                            '先让两台设备接入同一网络，也可以使用 USB。',
                            'Keep both devices on the same network, or connect over USB.',
                          ),
                          style: TextStyle(color: tokens.text2, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (var index = 0; index < modes.length; index++)
                        ChoiceChip(
                          key: ValueKey('lan_method_$index'),
                          avatar: Icon(
                            modes[index].$1,
                            size: 17,
                            color: connectMode == index
                                ? tokens.onPrimary
                                : tokens.primary,
                          ),
                          label: Text(modes[index].$2),
                          labelStyle: TextStyle(
                            color: connectMode == index
                                ? tokens.onPrimary
                                : tokens.text,
                          ),
                          selected: connectMode == index,
                          selectedColor: tokens.primary,
                          backgroundColor: tokens.surface,
                          side: BorderSide(
                            color: connectMode == index
                                ? tokens.primary
                                : tokens.border,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(shape.buttonRadius),
                          ),
                          showCheckmark: false,
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          onSelected: (_) => onConnectModeChanged(index),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (wsConnected || isConnecting) ...[
                    _connectionState(context),
                    const SizedBox(height: 12),
                  ],
                  if (connectMode == 1)
                    _manual(context)
                  else if (connectMode == 2)
                    _usb(context)
                  else
                    _nearby(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _connectionState(BuildContext context) {
    final tokens = context.lan;
    return Semantics(
      liveRegion: true,
      child: _Panel(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isConnecting ? Icons.sync : Icons.check_circle_outline,
              color: tokens.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isConnecting
                    ? _t('正在建立连接…', 'Connecting…')
                    : _t(
                        '已有活动连接。可在「播放」页查看或断开。',
                        'A connection is active. Use Play to view it or disconnect.',
                      ),
                style: TextStyle(color: tokens.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nearby(BuildContext context) {
    final tokens = context.lan;
    final selected = _selected;
    final scanning =
        probeRunning || (nsdDiscoveryRunning && !discoveryTimedOut);
    final busy = isConnecting || probeRunning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            _t('附近的发送端', 'Nearby senders'),
            style: _sectionStyle(context),
          ),
        ),
        const SizedBox(height: 8),
        if (servers.isEmpty)
          Semantics(
            key: const Key('lan_discovery_status'),
            liveRegion: true,
            child: _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    scanning ? Icons.radar : Icons.wifi_find,
                    color: tokens.accent,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    scanning
                        ? _t('正在查找局域网服务器', 'Looking for LAN servers')
                        : _t('未发现局域网服务器', 'No LAN servers found'),
                    key: const Key('lan_discovery_status_title'),
                    style: _sectionStyle(context),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    scanning
                        ? _t(
                            '找到发送端后，可以在这里选中并连接。',
                            'Available senders appear here when discovered.',
                          )
                        : _t(
                            '确认电脑端正在推流，且没有连到隔离的访客网络。也可输入 IP 或用 USB。',
                            'Check that the sender is running and neither device is on an isolated guest network. You can enter its IP or use USB instead.',
                          ),
                    style: TextStyle(color: tokens.text2, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        for (final server in servers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _SenderRow(
              key: ValueKey('lan_server_${server.serverId}'),
              name: server.serverName,
              detail: [
                '${server.host}:${server.wsPort}',
                if (_sourceLabel(server.discoverySource) case final source?) source,
              ].join(' · '),
              trailingText: isRecentHost(server.host)
                  ? _t('最近使用', 'Recent')
                  : null,
              selected: server.serverId == selectedServerId,
              onTap: isConnecting
                  ? null
                  : () => onServerSelected(server.serverId),
            ),
          ),
        if (servers.isNotEmpty && !wsConnected) ...[
          const SizedBox(height: 8),
          _primary(
            context,
            key: const Key('lan_connect_selected'),
            label: isConnecting
                ? _t('正在连接…', 'Connecting…')
                : selected == null
                ? _t('连接所选设备', 'Connect to selected sender')
                : _t(
                    '连接 ${selected.serverName}',
                    'Connect to ${selected.serverName}',
                  ),
            onPressed: _canStart && selected != null ? onConnectSelected : null,
          ),
        ],
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const Key('lan_scan_button'),
            onPressed: busy ? null : onScanLan,
            icon: const Icon(Icons.refresh),
            label: Text(_t('刷新局域网发现', 'Refresh LAN discovery')),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: tokens.accent,
              side: BorderSide(color: tokens.borderStrong),
            ),
          ),
        ),
        if (servers.isEmpty)
          Wrap(
            spacing: 6,
            children: [
              TextButton(
                key: const Key('lan_manual_fallback'),
                onPressed: () => onConnectModeChanged(1),
                child: Text(_t('手动输入 IP', 'Enter IP address')),
              ),
              TextButton(
                key: const Key('lan_usb_fallback'),
                onPressed: () => onConnectModeChanged(2),
                child: Text(_t('改用 USB', 'Use USB instead')),
              ),
            ],
          ),
        if (connectHistory.isNotEmpty) ...[
          const SizedBox(height: 18),
          Semantics(
            header: true,
            child: Text(
              _t('最近连接', 'Recent connections'),
              style: _sectionStyle(context),
            ),
          ),
          const SizedBox(height: 8),
          for (final record in connectHistory) ...[
            _historyRow(record),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _historyRow(ConnectHistoryEntry record) {
    MoreServerData? live;
    for (final server in servers) {
      if (server.host == record.ip && server.wsPort == record.port) {
        live = server;
        break;
      }
    }
    final liveId = live?.serverId;
    return _SenderRow(
      icon: Icons.history,
      name: record.hostname,
      detail: '${record.ip}:${record.port}',
      badge: _t('历史记录', 'History'),
      selected: false,
      onTap: !_canStart
          ? null
          : liveId != null
          ? () => onServerSelected(liveId)
          : record.port == 39991
          ? () {
              manualHostController.text = record.ip;
              onConnectModeChanged(1);
            }
          : null,
    );
  }

  Widget _manual(BuildContext context) {
    final tokens = context.lan;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('手动连接发送端', 'Connect by IP address'),
            style: _sectionStyle(context),
          ),
          const SizedBox(height: 7),
          Text(
            _t(
              '输入电脑端显示的 IPv4 地址。',
              'Enter the IPv4 address displayed by the sender.',
            ),
            style: TextStyle(color: tokens.text2),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('lan_manual_host'),
            controller: manualHostController,
            enabled: _canStart,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (host) {
              if (_canStart && host.trim().isNotEmpty) onConnectManual();
            },
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.dns_outlined),
              labelText: _t('服务器 IPv4 地址', 'Sender IPv4 address'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: manualHostController,
            builder: (context, value, child) => _primary(
              context,
              key: const Key('lan_connect_manual'),
              label: _t('连接', 'Connect'),
              onPressed: _canStart && value.text.trim().isNotEmpty
                  ? onConnectManual
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _usb(BuildContext context) {
    final tokens = context.lan;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _t('通过 USB 连接', 'Connect over USB'),
            style: _sectionStyle(context),
          ),
          const SizedBox(height: 7),
          Text(
            _t(
              '用数据线连接两台设备，在电脑端选择 USB 模式并完成调试授权。',
              'Connect both devices with a data cable, select USB mode on the sender and allow USB debugging.',
            ),
            style: TextStyle(color: tokens.text2, height: 1.4),
          ),
          const SizedBox(height: 12),
          _primary(
            context,
            key: const Key('lan_usb_connect'),
            label: _t('连接 USB', 'Connect using USB'),
            onPressed: _canStart ? onConnectUsb : null,
          ),
        ],
      ),
    );
  }

  Widget _primary(
    BuildContext context, {
    required Key key,
    required String label,
    required VoidCallback? onPressed,
  }) {
    final tokens = context.lan;
    return FilledButton(
      key: key,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: tokens.primary,
        foregroundColor: tokens.onPrimary,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.lanShape.buttonRadius),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  TextStyle _sectionStyle(BuildContext context) => TextStyle(
    color: context.lan.text,
    fontSize: 17,
    fontWeight: FontWeight.w700,
  );

  String? _sourceLabel(String? source) => switch (source) {
    'mdns' => 'mDNS',
    'udp' => 'UDP',
    'probe' => _t('扫描', 'Scan'),
    _ => null,
  };
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.highlighted = false});

  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.lan;
    final shape = context.lanShape;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(shape.cardRadius),
        color: highlighted ? tokens.soft[1] : tokens.surface,
        border: Border.all(color: tokens.border, width: shape.cardBorder),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _SenderRow extends StatelessWidget {
  const _SenderRow({
    super.key,
    this.icon = Icons.desktop_windows_outlined,
    required this.name,
    required this.detail,
    this.badge,
    this.trailingText,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String name;
  final String detail;
  final String? badge;
  final String? trailingText;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.lan;
    final shape = context.lanShape;
    final foreground = selected ? tokens.onSoft : tokens.text;
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: Material(
        color: selected ? tokens.soft.last : tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shape.cardRadius),
          side: BorderSide(
            width: selected ? 2 : shape.cardBorder,
            color: selected ? tokens.accent : tokens.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 66),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(icon, color: tokens.accent, size: 23),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: foreground,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          style: TextStyle(color: tokens.text2, fontSize: 12),
                        ),
                        if (badge != null || trailingText != null)
                          Text(
                            [
                              if (badge != null) badge!,
                              if (trailingText != null) trailingText!,
                            ].join(' · '),
                            style: TextStyle(color: tokens.text2, fontSize: 12),
                          ),
                      ],
                    ),
                  ),
                  if (selected)
                    ExcludeSemantics(
                      child: Icon(
                        Icons.check_circle,
                        color: tokens.accent,
                        size: 19,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
