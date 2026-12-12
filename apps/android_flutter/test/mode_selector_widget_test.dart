import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_audio_android/ui/widgets/mode_selector_widget.dart';
import 'package:lan_audio_android/widgets/capsule_button.dart';

void main() {
  const fourModes = [
    ModeSelectorItem(id: 'ultra_low_latency', name: 'Ultra', desc: '≤30ms'),
    ModeSelectorItem(id: 'low_latency', name: 'Low', desc: '~64ms'),
    ModeSelectorItem(id: 'balanced', name: 'Balanced', desc: 'Daily'),
    ModeSelectorItem(id: 'high_quality', name: 'HQ', desc: 'Music'),
  ];

  Widget host({required Widget child}) => MaterialApp(
        home: Scaffold(
          body: Center(child: child),
        ),
      );

  /// 4 capsules with long labels: forces the horizontal-scroll branch.
  const wideModes = [
    ModeSelectorItem(
        id: 'ultra_low_latency', name: 'Ultra Low', desc: '≤30ms'),
    ModeSelectorItem(id: 'low_latency', name: 'Low Latency', desc: '~64ms'),
    ModeSelectorItem(id: 'balanced', name: 'Balanced', desc: 'Daily'),
    ModeSelectorItem(id: 'high_quality', name: 'High Quality', desc: 'Music'),
  ];

  /// Pumps the selector at the given logical width and asserts the 4 keys
  /// exist on ONE horizontal line with no overflow exception.
  Future<void> pumpAndAssertSingleLine(
    WidgetTester tester,
    List<ModeSelectorItem> items, {
    required double width,
    required ValueChanged<String> onSelected,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ModeSelectorWidget(
            items: items,
            selectedId: 'balanced',
            enabled: true,
            onSelected: onSelected,
          ),
        ),
      ),
    ));
    await tester.pump();

    for (final item in items) {
      expect(find.byKey(Key('mode_button_${item.id}')), findsOneWidget);
    }
    expect(tester.takeException(), isNull);

    // All capsules share one vertical band = single line (no Wrap stacking).
    final ys = <double>[];
    for (final item in items) {
      ys.add(tester.getTopLeft(find.byKey(Key('mode_button_${item.id}'))).dy);
    }
    expect(ys.toSet().length, 1);
  }

  testWidgets(
      'renders 4 mode capsules on one line without overflow at 360dp width',
      (tester) async {
    var selected = '';
    await pumpAndAssertSingleLine(
      tester,
      fourModes,
      width: 360,
      onSelected: (id) => selected = id,
    );

    // Tapping an unselected capsule updates the selection. In test fonts the
    // natural row may exceed 360dp, so bring the capsule into view first
    // (no-op when the row already fits).
    final target = tester.element(
      find.byKey(const Key('mode_button_high_quality')),
    );
    await Scrollable.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mode_button_high_quality')));
    await tester.pump();
    expect(selected, 'high_quality');
  });

  testWidgets(
      'long labels overflow branch scrolls horizontally at 360dp, single line',
      (tester) async {
    await pumpAndAssertSingleLine(
      tester,
      wideModes,
      width: 360,
      onSelected: (_) {},
    );

    // The scrollable branch must actually be present and scrollable.
    final scrollable = find.descendant(
      of: find.byType(ModeSelectorWidget),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));

    // Can still reach and tap the last capsule after scrolling to it.
    await tester.scrollUntilVisible(
      find.byKey(const Key('mode_button_high_quality')),
      120,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mode_button_high_quality')));
    await tester.pump();
  });

  testWidgets('mode capsules stay single-line on a 1080-wide phone layout',
      (tester) async {
    // MuMu-class device: wide but the same one-line guarantee holds.
    await pumpAndAssertSingleLine(
      tester,
      wideModes,
      width: 540,
      onSelected: (_) {},
    );
  });

  testWidgets('CapsuleButton exposes Semantics(button, selected)', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(host(
      child: const CapsuleButton(
        key: Key('cap_sel'),
        label: 'Balanced',
        selected: true,
        onTap: null,
      ),
    ));
    await tester.pump();

    final selData =
        tester.getSemantics(find.byKey(const Key('cap_sel')))
            .getSemanticsData();
    expect(selData.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(selData.hasFlag(SemanticsFlag.isSelected), isTrue);

    await tester.pumpWidget(host(
      child: const CapsuleButton(
        key: Key('cap_unsel'),
        label: 'Low',
        selected: false,
        onTap: null,
      ),
    ));
    await tester.pump();

    final unselData =
        tester.getSemantics(find.byKey(const Key('cap_unsel')))
            .getSemanticsData();
    expect(unselData.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(unselData.hasFlag(SemanticsFlag.isSelected), isFalse);

    handle.dispose();
  });

  testWidgets('CapsuleButton enforces 44dp minimum height with tap disabled',
      (tester) async {
    await tester.pumpWidget(host(
      child: const CapsuleButton(
        key: Key('cap_min'),
        label: 'Ultra',
        selected: false,
        onTap: null,
      ),
    ));
    await tester.pump();

    final size = tester.getSize(find.byKey(const Key('cap_min')));
    expect(size.height, greaterThanOrEqualTo(44));

    final capsule = tester.widget<CapsuleButton>(
      find.byKey(const Key('cap_min')),
    );
    expect(capsule.onTap, isNull);
  });

  testWidgets('disabled ModeSelectorWidget renders at 0.5 opacity and no-ops',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: ModeSelectorWidget(
            items: fourModes,
            selectedId: 'balanced',
            enabled: false,
            onSelected: (_) => taps++,
          ),
        ),
      ),
    ));
    await tester.pump();

    final opacityWidget = tester.widget<Opacity>(
      find.widgetWithText(Opacity, 'Balanced').first,
    );
    expect(opacityWidget.opacity, 0.5);

    // Disabled mode selector allows visual pre-selection only: tapping the
    // capsule must not fire onSelected.
    await tester.tap(find.byKey(const Key('mode_button_high_quality')),
        warnIfMissed: false);
    await tester.pump();
    expect(taps, 0);
  });
}
