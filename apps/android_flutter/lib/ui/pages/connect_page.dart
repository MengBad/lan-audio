import 'package:flutter/material.dart';

import '../../connect_history.dart';
import '../../widgets/capsule_button.dart';
import '../../widgets/server_card.dart';
import '../audio_console_theme.dart';
import 'more_page.dart';

/// ConnectPage widget for the Connect tab (index 1).
///
/// Displays a connection mode selector (Auto Discovery, Manual Input, USB)
/// and switches content based on the selected mode.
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

  // Connection mode: 0 = auto discovery, 1 = manual input, 2 = USB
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

  String tr(String zh, String en) => isZh ? zh : en;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AudioConsoleColors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ─── Title ───
              Text(
                tr('连接到服务器', 'Connect to Server'),
                style: AudioConsoleType.title().copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),

              // ─── 3-segment connection mode selector ───
              _buildModeSelector(),
              const SizedBox(height: 20),

              // ─── Content area based on selected mode ───
              Expanded(child: _buildModeContent()),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the 3-segment connection mode selector using CapsuleButton widgets.
  Widget _buildModeSelector() {
    final modes = <_ModeOption>[
      _ModeOption(label: tr('自动发现', 'Auto Discovery'), value: 0),
      _ModeOption(label: tr('手动输入', 'Manual Input'), value: 1),
      _ModeOption(label: tr('USB 连接', 'USB Connection'), value: 2),
    ];

    return Wrap(
      spacing: AudioConsoleSpacing.xs,
      runSpacing: AudioConsoleSpacing.xs,
      children: [
        for (final mode in modes)
          CapsuleButton(
            label: mode.label,
            selected: connectMode == mode.value,
            onTap: () => onConnectModeChanged(mode.value),
          ),
      ],
    );
  }

  /// Builds the content area that switches based on the selected connection mode.
  Widget _buildModeContent() {
    switch (connectMode) {
      case 0:
        return _buildAutoDiscoveryContent();
      case 1:
        return _buildManualInputContent();
      case 2:
        return _buildUsbContent();
      default:
        return _buildAutoDiscoveryContent();
    }
  }

  String _sourceLabel(String? source) => switch (source) {
    'mdns' => 'mDNS',
    'udp' => 'UDP',
    'probe' => tr('局域网扫描', 'LAN scan'),
    _ => tr('局域网', 'LAN'),
  };

  Widget _buildAutoDiscoveryContent() {
    final scanning =
        servers.isEmpty &&
        (probeRunning || (nsdDiscoveryRunning && !discoveryTimedOut));
    final noneFound = servers.isEmpty && discoveryTimedOut && !probeRunning;
    final canConnect =
        !isConnecting &&
        !wsConnected &&
        servers.any((server) => server.serverId == selectedServerId);
    final (icon, title, detail) = switch ((
      wsConnected,
      isConnecting,
      scanning,
      noneFound,
      servers.length,
    )) {
      (true, _, _, _, _) => (
        Icons.check_circle_outline,
        tr('已连接', 'Connected'),
        tr('可在播放页查看状态或断开。', 'See playback or disconnect on the Play tab.'),
      ),
      (_, true, _, _, _) => (
        Icons.link,
        tr('正在连接', 'Connecting'),
        tr('正在与发送端建立连接。', 'Establishing a session with the sender.'),
      ),
      (_, _, true, _, _) => (
        Icons.radar,
        tr('正在查找局域网服务器', 'Looking for LAN servers'),
        tr('请保持两台设备在同一个局域网。', 'Keep both devices on the same local network.'),
      ),
      (_, _, _, true, _) => (
        Icons.wifi_find,
        tr('未发现局域网服务器', 'No LAN servers found'),
        tr(
          '确认发送端已启动，且两台设备不在隔离的访客网络。也可以输入发送端 IP 或用 USB。',
          'Check that the sender is running and neither device is on an isolated guest network. You can also enter its IP address or use USB.',
        ),
      ),
      (_, _, _, _, 0) => (
        Icons.wifi_find,
        tr('查找局域网服务器', 'Find a LAN server'),
        tr(
          '也可以直接输入发送端 IP，或使用 USB。',
          'You can also enter the sender IP or use USB.',
        ),
      ),
      _ => (
        Icons.wifi,
        tr('已发现 ${servers.length} 台服务器', '${servers.length} LAN servers found'),
        tr('选择一台服务器后，点下方的连接按钮。', 'Select a server, then tap Connect below.'),
      ),
    };

    return SingleChildScrollView(
      key: const Key('lan_discovery_scroll'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Container(
              key: const Key('lan_discovery_status'),
              padding: const EdgeInsets.all(AudioConsoleSpacing.md),
              decoration: BoxDecoration(
                color: AudioConsoleColors.surface,
                borderRadius: AudioConsoleRadius.card,
                border: Border.all(color: AudioConsoleColors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(icon, color: AudioConsoleColors.teal, size: 21),
                  ),
                  const SizedBox(width: AudioConsoleSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          key: const Key('lan_discovery_status_title'),
                          style: AudioConsoleType.body(
                            color: AudioConsoleColors.text,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: AudioConsoleSpacing.xs),
                        Text(
                          detail,
                          style: AudioConsoleType.body(
                            color: AudioConsoleColors.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AudioConsoleSpacing.md),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('lan_scan_button'),
              onPressed: isConnecting || probeRunning ? null : onScanLan,
              icon: const Icon(Icons.refresh),
              label: Text(tr('刷新局域网发现', 'Refresh LAN discovery')),
            ),
          ),
          if (servers.isEmpty && !wsConnected) ...[
            const SizedBox(height: AudioConsoleSpacing.xs),
            Wrap(
              spacing: AudioConsoleSpacing.xs,
              runSpacing: AudioConsoleSpacing.xs,
              children: [
                TextButton(
                  key: const Key('lan_manual_fallback'),
                  onPressed: () => onConnectModeChanged(1),
                  child: Text(tr('手动输入 IP', 'Enter IP address')),
                ),
                TextButton(
                  key: const Key('lan_usb_fallback'),
                  onPressed: () => onConnectModeChanged(2),
                  child: Text(tr('改用 USB', 'Use USB instead')),
                ),
              ],
            ),
          ],
          if (servers.isNotEmpty) ...[
            const SizedBox(height: AudioConsoleSpacing.lg),
            Semantics(
              header: true,
              child: Text(
                tr('可用服务器', 'Available servers'),
                style: AudioConsoleType.caption(
                  color: AudioConsoleColors.text2,
                ),
              ),
            ),
            const SizedBox(height: AudioConsoleSpacing.md),
            for (final server in servers)
              Padding(
                key: ValueKey('lan_server_${server.serverId}'),
                padding: const EdgeInsets.only(bottom: AudioConsoleSpacing.xs),
                child: ServerCard(
                  serverName: server.serverName,
                  host: server.host,
                  port: server.wsPort,
                  connectionType: _sourceLabel(server.discoverySource),
                  latencyMs: server.latencyMs,
                  isSelected: server.serverId == selectedServerId,
                  isRecent: isRecentHost(server.host),
                  onTap: () => onServerSelected(server.serverId),
                ),
              ),
            if (!wsConnected) ...[
              const SizedBox(height: AudioConsoleSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('lan_connect_selected'),
                  onPressed: canConnect ? onConnectSelected : null,
                  icon: const Icon(Icons.link),
                  label: Text(
                    isConnecting
                        ? tr('正在连接…', 'Connecting…')
                        : tr('连接所选服务器', 'Connect to selected server'),
                  ),
                ),
              ),
            ],
          ],
          if (connectHistory.isNotEmpty) ...[
            const SizedBox(height: AudioConsoleSpacing.xl),
            Semantics(
              header: true,
              child: Text(
                tr('最近连接', 'Recent connections'),
                style: AudioConsoleType.caption(
                  color: AudioConsoleColors.text2,
                ),
              ),
            ),
            const SizedBox(height: AudioConsoleSpacing.md),
            for (final entry in connectHistory)
              Padding(
                padding: const EdgeInsets.only(bottom: AudioConsoleSpacing.xs),
                child: ServerCard(
                  serverName: entry.hostname,
                  host: entry.ip,
                  port: entry.port,
                  connectionType: tr('历史记录', 'History'),
                  latencyMs: entry.lastLatencyMs > 0
                      ? entry.lastLatencyMs
                      : null,
                  isSelected: false,
                  isRecent: true,
                  onTap: () {
                    manualHostController.text = entry.ip;
                    onConnectModeChanged(1);
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Manual Input mode: text field for IPv4 address + connect button.
  Widget _buildManualInputContent() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section label
          Text(
            tr('服务器地址', 'Server Address'),
            style: AudioConsoleType.body(color: AudioConsoleColors.text2),
          ),
          const SizedBox(height: 12),

          // IPv4 address text field with dark background and monospace font
          Container(
            decoration: BoxDecoration(
              color: AudioConsoleColors.surface,
              borderRadius: AudioConsoleRadius.card,
              border: Border.all(color: AudioConsoleColors.borderStrong),
            ),
            child: TextField(
              controller: manualHostController,
              style: AudioConsoleType.monoValue(color: AudioConsoleColors.text),
              decoration: InputDecoration(
                hintText: tr('例如 192.168.1.23', 'e.g. 192.168.1.23'),
                hintStyle: AudioConsoleType.monoMeta(),
                labelText: tr('IPv4 地址', 'IPv4 Address'),
                labelStyle: AudioConsoleType.body(
                  color: AudioConsoleColors.text2,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                prefixIcon: const Icon(
                  Icons.dns_outlined,
                  color: AudioConsoleColors.text2,
                ),
              ),
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: isConnecting ? null : (_) => onConnectManual(),
              enabled: !isConnecting,
            ),
          ),
          const SizedBox(height: 16),

          // Connect button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isConnecting ? null : onConnectManual,
              style: ElevatedButton.styleFrom(
                backgroundColor: AudioConsoleColors.teal,
                foregroundColor: AudioConsoleColors.bg,
                disabledBackgroundColor: AudioConsoleColors.tealDim,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: AudioConsoleRadius.button,
                ),
              ),
              child: isConnecting
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AudioConsoleColors.bg,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('连接中...', 'Connecting...'),
                          style: AudioConsoleType.buttonLabel(
                            color: AudioConsoleColors.bg,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      tr('连接', 'Connect'),
                      style: AudioConsoleType.buttonLabel(
                        color: AudioConsoleColors.bg,
                      ),
                    ),
            ),
          ),

          // Hint when auto-discovery times out
          if (discoveryTimedOut) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AudioConsoleColors.surface,
                borderRadius: AudioConsoleRadius.card,
                border: Border.all(
                  color: AudioConsoleColors.amber.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: AudioConsoleColors.amber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        '自动发现未找到服务器，请输入 IP 地址手动连接。',
                        'Auto-discovery found no servers. Enter IP address to connect manually.',
                      ),
                      style: AudioConsoleType.body(
                        color: AudioConsoleColors.text2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// USB Connection mode: USB device status display + connect button.
  Widget _buildUsbContent() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // USB device status card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AudioConsoleColors.surface,
              borderRadius: AudioConsoleRadius.card,
              border: Border.all(color: AudioConsoleColors.borderStrong),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.usb,
                  size: 32,
                  color: wsConnected
                      ? AudioConsoleColors.teal
                      : AudioConsoleColors.text2,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('USB 设备状态', 'USB Device Status'),
                        style: AudioConsoleType.body(
                          color: AudioConsoleColors.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        wsConnected
                            ? tr('已连接 (127.0.0.1)', 'Connected (127.0.0.1)')
                            : tr('未连接', 'Not Connected'),
                        style: AudioConsoleType.monoMeta(
                          color: wsConnected
                              ? AudioConsoleColors.teal
                              : AudioConsoleColors.text2,
                        ),
                      ),
                    ],
                  ),
                ),
                // Status indicator dot
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: wsConnected
                        ? AudioConsoleColors.teal
                        : AudioConsoleColors.text3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // USB connection info
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              tr(
                '通过 USB 调试桥 (ADB) 连接到电脑端服务器。',
                'Connect to PC server via USB Debug Bridge (ADB).',
              ),
              style: AudioConsoleType.body(color: AudioConsoleColors.text2),
            ),
          ),
          const SizedBox(height: 16),

          // Connect button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isConnecting ? null : onConnectUsb,
              style: ElevatedButton.styleFrom(
                backgroundColor: AudioConsoleColors.teal,
                foregroundColor: AudioConsoleColors.bg,
                disabledBackgroundColor: AudioConsoleColors.tealDim,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: AudioConsoleRadius.button,
                ),
              ),
              child: isConnecting
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AudioConsoleColors.bg,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('连接中...', 'Connecting...'),
                          style: AudioConsoleType.buttonLabel(
                            color: AudioConsoleColors.bg,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.usb, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          tr('USB 连接', 'Connect via USB'),
                          style: AudioConsoleType.buttonLabel(
                            color: AudioConsoleColors.bg,
                          ),
                        ),
                      ],
                    ),
            ),
          ),

          // Hint when auto-discovery times out
          if (discoveryTimedOut) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AudioConsoleColors.surface,
                borderRadius: AudioConsoleRadius.card,
                border: Border.all(
                  color: AudioConsoleColors.amber.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: AudioConsoleColors.amber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        '自动发现未找到服务器，请尝试 USB 连接。',
                        'Auto-discovery found no servers. Try USB connection.',
                      ),
                      style: AudioConsoleType.body(
                        color: AudioConsoleColors.text2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Internal helper for mode option data.
class _ModeOption {
  const _ModeOption({required this.label, required this.value});
  final String label;
  final int value;
}
