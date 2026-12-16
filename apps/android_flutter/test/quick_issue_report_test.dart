import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/services/quick_issue_report.dart';
import '../lib/ui/widgets/quick_issue_report.dart';

void main() {
  test('issue draft allows only reviewed metadata fields', () {
    final uri = QuickIssueReport(
      appVersion: '2.0.1',
      osVersion: 'Android 14 (API 34)',
      code: QuickIssueCode.discovery,
    ).uri;
    expect(uri.scheme, 'https');
    expect(uri.host, 'github.com');
    expect(uri.path, '/MengBad/lan-audio/issues/new');
    expect(uri.queryParameters, {
      'template': 'quick-report.yml',
      'title': '[Android receiver] DISCOVERY',
      'receiver-sender': 'Android receiver',
      'app-version': '2.0.1',
      'os-version': 'Android 14 (API 34)',
      'error-code': 'DISCOVERY',
    });
  });

  test('metadata shape rejects arbitrary input rather than leaking it', () {
    final uri = QuickIssueReport(
      appVersion: 'token=ghp_dummy&2.0.1',
      osVersion: 'Android WiFi=example_private_1.2.3.4',
      code: QuickIssueCode.other,
    ).uri;
    expect(uri.queryParameters['app-version'], 'Unknown');
    expect(uri.queryParameters['os-version'], 'Android');
    expect(uri.toString(), isNot(contains('dummy')));
    expect(uri.toString(), isNot(contains('private')));
  });

  testWidgets('cancel stays local; only explicit confirmation opens draft', (
    tester,
  ) async {
    const channel = MethodChannel('lan_audio/platform');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <Uri>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getIssueReportOsVersion') return 'Android API 34';
      if (call.method == 'openIssueReportDraft') {
        opened.add(Uri.parse((call.arguments as Map)['url'] as String));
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
    expect(opened, isEmpty);
    await tester.tap(find.byKey(const Key('issue_preview_cancel')));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.tap(find.byKey(const Key('settings_quick_issue')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue_preview_continue')));
    await tester.pumpAndSettle();
    expect(opened.single.queryParameters['error-code'], 'DISCOVERY');
    expect(opened.single.queryParameters.containsKey('details'), isFalse);
  });
}
