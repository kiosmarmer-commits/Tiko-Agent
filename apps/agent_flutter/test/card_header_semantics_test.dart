import 'package:agent_flutter/data/models.dart';
import 'package:agent_flutter/ui/info_card.dart';
import 'package:agent_flutter/ui/teams_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Aksesibilitas halaman baru: judul kartu ditandai Semantics header
/// sehingga screen reader dapat melompat antarbagian daftar.
void main() {
  testWidgets('judul kartu tim ditandai Semantics header', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TeamsPage(
            teams: [
              TeamDoc(
                id: 'marketing',
                name: 'Tim Marketing',
                description: 'Kampanye produk',
                members: [
                  TeamMemberInfo(
                    id: 'planner',
                    prompt: 'Buat rencana',
                    role: 'planner',
                  ),
                ],
              ),
            ],
            online: true,
            loading: false,
            onRefresh: null,
          ),
        ),
      ),
    );
    await tester.pump();

    final semantics = tester.getSemantics(find.text('Tim Marketing'));
    expect(semantics.flagsCollection.isHeader, isTrue);
    handle.dispose();
  });

  testWidgets('judul InfoCard ditandai Semantics header', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: InfoCard(
            title: 'Runtime',
            child: Text('isi kartu'),
          ),
        ),
      ),
    );
    await tester.pump();

    final semantics = tester.getSemantics(find.text('Runtime'));
    expect(semantics.flagsCollection.isHeader, isTrue);
    handle.dispose();
  });
}
