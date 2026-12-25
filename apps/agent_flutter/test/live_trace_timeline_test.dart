import 'package:agent_flutter/ui/activity/live_trace_timeline.dart';
import 'package:agent_flutter/ui/activity/tool_activity_kind.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: SizedBox(width: 320, child: child)),
    );

TraceStep _step(
  String id,
  String label, {
  TraceStepStatus status = TraceStepStatus.complete,
  ToolActivityKind kind = ToolActivityKind.fileRead,
  String? path,
  int? ms,
}) =>
    TraceStep(
      id: id,
      label: label,
      kind: kind,
      status: status,
      path: path,
      durationMs: ms,
    );

void main() {
  testWidgets('terbaru di atas dan maksimal 4 baris (AV-030)', (tester) async {
    await tester.pumpWidget(
      _host(
        LiveTraceTimeline(
          animate: false,
          steps: [
            _step('1', 'Aaa'),
            _step('2', 'Bbb'),
            _step('3', 'Ccc'),
            _step('4', 'Ddd'),
            _step('5', 'Eee'),
          ],
        ),
      ),
    );
    expect(find.byKey(const ValueKey('av-timeline')), findsOneWidget);
    expect(find.text('Aaa'), findsNothing);
    expect(find.text('Eee'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Eee')).dy <
          tester.getTopLeft(find.text('Bbb')).dy,
      isTrue,
    );
  });

  testWidgets('ikon per status, path, dan durasi', (tester) async {
    await tester.pumpWidget(
      _host(
        LiveTraceTimeline(
          animate: false,
          steps: [
            _step('a', 'Gagal', status: TraceStepStatus.failed),
            _step('b', 'Putus', status: TraceStepStatus.interrupted),
            _step('c', 'Selesai', path: 'docs/a.md', ms: 120),
            _step(
              'd',
              'Berjalan',
              status: TraceStepStatus.running,
              kind: ToolActivityKind.web,
            ),
          ],
        ),
      ),
    );
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byIcon(Icons.pause_circle_outline), findsOneWidget);
    expect(find.text('docs/a.md'), findsOneWidget);
    expect(find.text('120 ms'), findsOneWidget);
    expect(find.byKey(const ValueKey('av-glyph-web')), findsOneWidget);
  });

  testWidgets('baris baru masuk dengan fade dan geser (AV-031)', (tester) async {
    await tester.pumpWidget(
      _host(LiveTraceTimeline(animate: true, steps: [_step('s1', 'Satu')])),
    );
    final opacity = find.descendant(
      of: find.byKey(const ValueKey('av-step-s1')),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity.first).opacity, lessThan(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<Opacity>(opacity.first).opacity, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('animate: false tidak memakai animasi masuk (AV-003)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(LiveTraceTimeline(animate: false, steps: [_step('s1', 'Satu')])),
    );
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
