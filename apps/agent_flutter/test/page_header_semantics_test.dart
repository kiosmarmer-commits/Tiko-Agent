import 'package:agent_flutter/ui/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('UI-UX-00: judul PageHeader ditandai Semantics header', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PageHeader(title: 'Chat', subtitle: 'sesi-utama', online: true),
              Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );

    final semantics = tester.getSemantics(find.text('Chat'));
    expect(semantics.hasFlag(SemanticsFlag.header), isTrue);
    handle.dispose();
  });
}
