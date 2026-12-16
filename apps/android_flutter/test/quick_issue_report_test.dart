import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/services/quick_issue_report.dart';
import '../lib/ui/widgets/quick_issue_report.dart';

void main() {
  test('preview metadata rejects values outside their public format', () {
    final report = QuickIssueReport(
      appVersion: 'token=ghp_dummy&2.0.1',
      osVersion: 'Android WiFi=example_private_1.2.3.4',
    );
    expect(report.appVersion, 'Unknown');
    expect(report.osVersion, 'Android');
  });

  testWidgets('cancel stays local; only explicit confirmation opens draft', (
    tester,
  ) async {
    const channel = MethodChannel('lan_audio/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getIssueReportMetadata') {
        return {'appVersion': '2.0.2', 'osVersion': 'Android API 34'};
      }
      if (call.method == 'openIssueReportDraft') {
        opened.add(Map<Object?, Object?>.of(call.arguments as Map));
        return true;
      }
      fail('Unexpected method: ${call.method}');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: QuickIssueReportTile(isZh: false, appVersion: '2.0.1'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('settings_quick_issue')));
    await tester.pumpAndSettle();
    expect(find.text('Preview bug report'), findsOneWidget);
    expect(find.text('App: 2.0.2'), findsOneWidget);
    expect(find.text('System: Android API 34'), findsOneWidget);
    expect(opened, isEmpty);
    await tester.tap(find.byKey(const Key('issue_preview_cancel')));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tap(find.byKey(const Key('settings_quick_issue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue_preview_continue')));
    await tester.pumpAndSettle();
    expect(opened.single, {'category': 'DISCOVERY'});
  });
}
