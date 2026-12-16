import 'package:flutter/material.dart';

import '../audio_console_status.dart';
import '../audio_console_theme.dart';
import '../metrics_formatter.dart';
import '../tokens/lan_themes.dart';
import '../widgets/island_mascot_painter.dart';
import '../widgets/danger_action_button.dart';
import '../widgets/latency_chart_widget.dart';
import '../widgets/mode_selector_widget.dart';

class PlayPage extends StatelessWidget {
  const PlayPage({
    super.key,
    required this.isZh,
    required this.consoleState,
    required this.statusChipLabel,
    required this.statusText,
    required this.isConnecting,
    required this.wsConnected,
    required this.playbackStopped,
    required this.metricBufferText,
    required this.metricUnderrunText,
    required this.tcpRoundTripMs,
    required this.modeItems,
    required this.currentModeId,
    required this.modeSelectorEnabled,
    required this.onModeSelected,
    required this.onStopPlayback,
    required this.onRetryConnection,
    required this.onConnectPressed,
    required this.onDisconnectPressed,
    required this.serverName,
    required this.currentLatencyMs,
    required this.baselineLatencyMs,
    required this.effectiveCodec,
    required this.sampleRate,
    required this.channels,
    this.jitterMs,
    this.lossPercent,
    this.isBluetoothOutput = false,
    this.networkQuality = 0,
  });

  final bool isZh;
  final ConsoleUiState consoleState;
  final String statusChipLabel;
  final String statusText;
  final bool isConnecting;
  final bool wsConnected;
  final bool playbackStopped;
  final String metricBufferText;
  final String metricUnderrunText;
  final int? tcpRoundTripMs;
  final List<ModeSelectorItem> modeItems;
  final String currentModeId;
  final bool modeSelectorEnabled;
  final ValueChanged<String> onModeSelected;
  final VoidCallback onStopPlayback;
  final VoidCallback onRetryConnection;
  final VoidCallback onConnectPressed;
  final VoidCallback onDisconnectPressed;
  final String? serverName;

  /// Live read of the current end-to-end latency (ms). Sampled by the chart.
  final ValueGetter<double?> currentLatencyMs;

  /// Live read of the pre-optimization baseline latency (ms). Sampled by the
  /// chart. Returning the same value across frames produces a flat reference
  /// line.
  final ValueGetter<double?> baselineLatencyMs;

  /// Observed rolling network jitter, not inferred latency.
  final ValueGetter<double?>? jitterMs;

  /// Negotiated codec on the wire (`opus` / `pcm16` / etc).
  final String effectiveCodec;

  /// Negotiated sample rate (Hz). Reads `_sampleRate` from `MainShell`.
  final int sampleRate;

  /// Negotiated channel count. Reads `_channels` from `MainShell`.
  final int channels;

  /// Estimated packet loss percentage (0–100). `null` when not streaming.
  final double? lossPercent;

  /// Whether the device is currently outputting audio via Bluetooth.
  final bool isBluetoothOutput;

  /// Network quality indicator: 0=bad, 1=ok, 2=good. Computed from RTT and loss.
  final int networkQuality;

  String tr(String zh, String en) => isZh ? zh : en;

  @override
  Widget build(BuildContext context) {
    final pending = isConnecting || consoleState == ConsoleUiState.connecting;
    final state = pending ? ConsoleUiState.connecting : consoleState;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final title = switch (state) {
      ConsoleUiState.idle => tr('未连接', 'Disconnected'),
      ConsoleUiState.connecting => tr('正在连接', 'Connecting'),
      ConsoleUiState.buffering => tr('正在缓冲', 'Buffering'),
      ConsoleUiState.streaming => tr('正在播放', 'Now Playing'),
      ConsoleUiState.error => tr('连接异常', 'Connection Problem'),
    };
    final palette = Theme.of(context).colorScheme;
    final shape = context.lanShape;
    final enabledAction = !pending || wsConnected;

    return SingleChildScrollView(
      key: const Key('play_scroll'),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                key: const Key('play_status_orb'),
                duration: reduceMotion
                    ? Duration.zero
                    : AudioConsoleMotion.stateTransition,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: palette.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(shape.cardRadius),
                  border: Border.all(color: palette.outlineVariant),
                ),
                child: Column(
                  children: [
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        title,
                        key: const Key('play_status_title'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (shape.mascot) ...[
                      const SizedBox(height: 8),
                      ExcludeSemantics(
                        child: CustomPaint(
                          size: const Size.square(58),
                          painter: MascotPainter(
                            mood: switch (state) {
                              ConsoleUiState.streaming => MascotMood.happy,
                              ConsoleUiState.error => MascotMood.worried,
                              _ => MascotMood.sleepy,
                            },
                            waves: state == ConsoleUiState.streaming && !reduceMotion,
                            ink: context.lan.text,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          Icon(Icons.desktop_windows, color: palette.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SizedBox(
                              height: 34,
                              child: CustomPaint(
                                painter: _LinkWave(
                                  active: state == ConsoleUiState.streaming,
                                  color: state == ConsoleUiState.streaming
                                      ? palette.primary
                                      : palette.outline,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Icon(Icons.smartphone, color: palette.primary),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      serverName ?? tr('无服务器', 'No server'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('play_status_chip'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: palette.outlineVariant),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        statusChipLabel,
                        key: const Key('play_status_chip_label'),
                        style: TextStyle(color: palette.primary),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      statusText,
                      key: const Key('play_status_text'),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Text(
                tr('响应速度 ↔ 音质', 'Responsiveness ↔ Sound quality'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              // Mode selection scale
              ModeSelectorWidget(
                items: modeItems,
                asDial: true,
                selectedId: currentModeId,
                enabled: modeSelectorEnabled,
                onSelected: onModeSelected,
              ),
              for (final item in modeItems.where(
                (item) => item.id == currentModeId,
              ))
                Text(switch (item.id) {
                  'ultra_low_latency' => tr(
                    '响应最快，网络波动时更容易卡顿',
                    'Fastest response; less tolerant of network changes',
                  ),
                  'low_latency' => tr(
                    '优先响应，保留少量缓冲',
                    'Prioritizes response with a small buffer',
                  ),
                  'balanced' => tr(
                    '兼顾响应速度和播放稳定性',
                    'Balances responsiveness and stable playback',
                  ),
                  'high_quality' => tr(
                    '优先稳定和音质，留出更多缓冲',
                    'Prioritizes steady, high-quality playback',
                  ),
                  _ => item.desc,
                }, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              const SizedBox(height: 16),
              // Thin divider
              Divider(color: palette.outlineVariant, height: 1),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _Metric(
                    label: tr('往返 RTT', 'Round-trip RTT'),
                    value:
                        wsConnected &&
                            tcpRoundTripMs != null &&
                            tcpRoundTripMs! >= 0
                        ? '$tcpRoundTripMs ms'
                        : '—',
                  ),
                  _Metric(
                    label: tr('缓冲', 'Buffer'),
                    value:
                        wsConnected &&
                            (int.tryParse(metricBufferText) ?? -1) >= 0
                        ? '$metricBufferText ms'
                        : '—',
                  ),
                  _Metric(
                    label: tr('欠载', 'Underruns'),
                    value:
                        wsConnected &&
                            (int.tryParse(metricUnderrunText) ?? -1) >= 0
                        ? metricUnderrunText
                        : '—',
                  ),
                ],
              ),
              // Bluetooth latency warning
              if (isBluetoothOutput)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr('蓝牙输出会增加额外延迟', 'Bluetooth output adds extra latency'),
                    style: AudioConsoleType.monoMeta().copyWith(
                      color: palette.tertiary,
                      fontSize: 11,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 14),
              // Latency comparison chart — visible only when connected
              if (wsConnected)
                LatencyChartWidget(
                  currentLatencyMs: jitterMs ?? () => null,
                  baselineLatencyMs: () => null,
                  showJitter: true,
                  isZh: isZh,
                ),
              const SizedBox(height: 8),
              // Audio quality strip — codec / sample rate / channels.
              // Hidden when no session has been negotiated yet.
              if (wsConnected)
                _AudioQualityStrip(
                  codec: effectiveCodec,
                  sampleRate: sampleRate,
                  channels: channels,
                  isZh: isZh,
                ),
              const SizedBox(height: 16),
              // Primary action button (Connect / Disconnect)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  key: const Key('primary_action'),
                  onPressed: !enabledAction
                      ? null
                      : wsConnected
                      ? onDisconnectPressed
                      : onConnectPressed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: wsConnected
                        ? palette.surface
                        : palette.primary,
                    foregroundColor: wsConnected
                        ? palette.primary
                        : palette.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: AudioConsoleRadius.button,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    elevation: 0,
                  ),
                  child: Text(
                    wsConnected
                        ? tr('断开连接', 'Disconnect')
                        : pending
                        ? tr('连接中…', 'Connecting…')
                        : tr('连接服务器', 'Connect'),
                    style: AudioConsoleType.buttonLabel(
                      color: wsConnected ? palette.primary : palette.onPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Retry button (error state)
              if (consoleState == ConsoleUiState.error) ...[
                FilledButton.tonal(
                  key: const Key('retry_action'),
                  onPressed: pending ? null : onRetryConnection,
                  child: Text(tr('重试连接', 'Retry Connection')),
                ),
                const SizedBox(height: 12),
              ],
              // Stop button — only shown when playback persists without a
              // connection (rare local-resume state). When connected, the primary
              // "Disconnect" button already stops playback (same handler), so
              // showing both was redundant (UI spec §10 decision ①: merged).
              if (!wsConnected && !playbackStopped)
                DangerActionButton(
                  label: tr('停止播放', 'Stop Playback'),
                  enabled: true,
                  onPressed: onStopPlayback,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact "now playing" audio-quality strip rendered just below the latency
/// chart. Shows the negotiated codec, sample rate, and channel count in the
/// Audio Console Dark style. Designed to feel like an Apple-Music-esque
/// passive readout — no controls, no taps.
class _AudioQualityStrip extends StatelessWidget {
  const _AudioQualityStrip({
    required this.codec,
    required this.sampleRate,
    required this.channels,
    required this.isZh,
  });

  final String codec;
  final int sampleRate;
  final int channels;
  final bool isZh;

  @override
  Widget build(BuildContext context) {
    final parts = formatAudioQualityStrip(
      codec: codec,
      sampleRate: sampleRate,
      channels: channels,
      isZh: isZh,
    );
    final tones = Theme.of(context).colorScheme;
    final monoStyle = AudioConsoleType.monoMeta(color: tones.onSurface);
    final dotStyle = monoStyle.copyWith(color: tones.onSurfaceVariant);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(parts.codec, style: monoStyle),
        Text(' · ', style: dotStyle),
        Text(parts.sampleRate, style: monoStyle),
        Text(' · ', style: dotStyle),
        Text(parts.channels, style: monoStyle),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 86),
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        Text(label, textAlign: TextAlign.center),
        Text(
          value,
          style: AudioConsoleType.monoValue(
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    ),
  );
}

class _LinkWave extends CustomPainter {
  const _LinkWave({required this.active, required this.color});
  final bool active;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final center = size.height / 2;
    if (!active) {
      canvas.drawLine(Offset(0, center), Offset(size.width, center), paint);
      return;
    }
    final path = Path()..moveTo(0, center);
    for (var i = 0; i < 3; i++) {
      final base = i * size.width / 3;
      final width = size.width / 3;
      path.cubicTo(
        base + width * .23,
        center - 19,
        base + width * .77,
        center + 19,
        base + width,
        center,
      );
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_LinkWave oldDelegate) =>
      oldDelegate.active != active || oldDelegate.color != color;
}
