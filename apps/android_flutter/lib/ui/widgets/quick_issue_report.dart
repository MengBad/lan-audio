import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/quick_issue_report.dart';

class QuickIssueReportTile extends StatelessWidget {
  const QuickIssueReportTile({
    super.key,
    required this.isZh,
    required this.appVersion,
  });

  static const _platform = MethodChannel('lan_audio/platform');
  final bool isZh;
  final String appVersion;

  String _tr(String zh, String en) => isZh ? zh : en;

  String _codeLabel(QuickIssueCode code) => switch (code) {
    QuickIssueCode.discovery => _tr('设备发现', 'Device discovery'),
    QuickIssueCode.connection => _tr('连接失败', 'Connection'),
    QuickIssueCode.audio => _tr('音频播放', 'Audio playback'),
    QuickIssueCode.startup => _tr('启动问题', 'Startup'),
    QuickIssueCode.other => _tr('其他', 'Other'),
  };

  Future<void> _openReport(BuildContext context) async {
    var reportedAppVersion = appVersion;
    var osVersion = 'Android';
    try {
      final metadata = await _platform.invokeMapMethod<String, String>(
        'getIssueReportMetadata',
      );
      reportedAppVersion = metadata?['appVersion'] ?? appVersion;
      osVersion = metadata?['osVersion'] ?? 'Android';
    } on PlatformException {
      // No OS metadata is needed to open a report.
    } on MissingPluginException {
      // Widget previews need not load the Android engine.
    }
    if (!context.mounted) return;
    var code = QuickIssueCode.discovery;
    final selected = await showDialog<QuickIssueCode>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final report = QuickIssueReport(
            appVersion: reportedAppVersion,
            osVersion: osVersion,
          );
          return AlertDialog(
            title: Text(_tr('预览问题反馈', 'Preview bug report')),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _tr(
                      '查看下列信息。继续只会打开 GitHub 草稿，不会提交。你可以在 GitHub 自行编辑，提交后问题公开可见。',
                      'Review the fields below. Continuing opens a GitHub draft, but does not submit it. You can edit it there. Submitted issues are public.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(_tr('端：Android 接收端', 'Side: Android receiver')),
                  Text(
                    _tr('应用：${report.appVersion}', 'App: ${report.appVersion}'),
                  ),
                  Text(
                    _tr(
                      '系统：${report.osVersion}',
                      'System: ${report.osVersion}',
                    ),
                  ),
                  DropdownButton<QuickIssueCode>(
                    key: const Key('issue_category'),
                    value: code,
                    isExpanded: true,
                    items: [
                      for (final choice in QuickIssueCode.values)
                        DropdownMenuItem(
                          value: choice,
                          child: Text('${_codeLabel(choice)} (${choice.id})'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) update(() => code = value);
                    },
                  ),
                  Text(
                    _tr(
                      '不会附带日志或网络信息。请勿在 GitHub 粘贴 IP、Wi-Fi 名称、账号或密钥。',
                      'No logs or network details are included. Do not paste IP addresses, Wi-Fi names, credentials, or keys into GitHub.',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                key: const Key('issue_preview_cancel'),
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(_tr('取消', 'Cancel')),
              ),
              TextButton(
                key: const Key('issue_preview_continue'),
                onPressed: () => Navigator.pop(dialogContext, code),
                child: Text(_tr('在 GitHub 打开', 'Open in GitHub')),
              ),
            ],
          );
        },
      ),
    );
    if (selected == null || !context.mounted) return;
    var opened = false;
    try {
      opened =
          await _platform.invokeMethod<bool>('openIssueReportDraft', {
            'category': selected.id,
          }) ??
          false;
    } on PlatformException {
      // Report the inability to open a browser locally.
    } on MissingPluginException {
      // Report the inability to open a browser locally.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(_tr('无法打开 GitHub', 'Could not open GitHub'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    key: const Key('settings_quick_issue'),
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.bug_report_outlined),
    title: Text(_tr('快速反馈问题', 'Report a problem')),
    subtitle: Text(
      _tr('预览后打开 GitHub 草稿', 'Preview before opening a GitHub draft'),
    ),
    onTap: () => _openReport(context),
  );
}
