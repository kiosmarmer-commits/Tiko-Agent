import 'package:tiko_runtime/tiko_runtime.dart';
import 'package:test/test.dart';

void main() {
  group('VoiGate (S11)', () {
    test('isExploratory: marker read/search/list dkk terdeteksi', () {
      final gate = VoiGate();
      expect(gate.isExploratory('read_file'), isTrue);
      expect(gate.isExploratory('web_search'), isTrue);
      expect(gate.isExploratory('grep_code'), isTrue);
      expect(gate.isExploratory('list_dir'), isTrue);
      expect(gate.isExploratory('shell_run'), isFalse);
      expect(gate.isExploratory('write_file'), isFalse);
    });

    test('isExploratory tidak sensitif kapitalisasi', () {
      final gate = VoiGate();
      expect(gate.isExploratory('READ_FILE'), isTrue);
      expect(gate.isExploratory('Shell_Run'), isFalse);
    });

    test('declaresVoi: kunci voi/alasan_keputusan/reason string >= 8 char',
        () {
      final gate = VoiGate();
      expect(
        gate.declaresVoi({
          'voi': 'memutuskan apakah migrasi dilanjutkan',
        }),
        isTrue,
      );
      expect(
        gate.declaresVoi({
          'alasan_keputusan': 'memilih antara dua pendekatan',
        }),
        isTrue,
      );
      expect(
        gate.declaresVoi({'reason': 'menentukan urutan langkah berikut'}),
        isTrue,
      );
    });

    test('declaresVoi: string pendek / kosong / tanpa kunci ditolak', () {
      final gate = VoiGate();
      expect(gate.declaresVoi({'voi': 'pendek'}), isFalse);
      expect(gate.declaresVoi({'voi': '        '}), isFalse);
      expect(gate.declaresVoi({'query': 'status build'}), isFalse);
      expect(gate.declaresVoi(const {}), isFalse);
    });

    test('observe: panggilan non-eksplorasi tidak dihitung', () {
      final gate = VoiGate();
      expect(gate.observe('shell_run', const {}), isFalse);
      expect(gate.observe('write_file', const {}), isFalse);
      expect(gate.total.exploratoryCalls, 0);
      expect(gate.total.declaredCalls, 0);
    });

    test('observe: deklarasi dicatat total dan per tool', () {
      final gate = VoiGate();
      gate.observe('read_file', {'voi': 'memutuskan arsitektur penyimpanan'});
      gate.observe('read_file', const {});
      gate.observe('web_search', const {});

      expect(gate.total.exploratoryCalls, 3);
      expect(gate.total.declaredCalls, 1);
      expect(gate.total.declaredRatio, closeTo(1 / 3, 1e-9));

      final perTool = gate.perToolJson();
      expect(perTool['read_file']['exploratory_calls'], 2);
      expect(perTool['read_file']['declared_calls'], 1);
      expect(perTool['web_search']['declared_calls'], 0);
    });

    test('observe kembalikan true tiap 25 panggilan eksplorasi', () {
      final gate = VoiGate(advisoryEveryCalls: 5);
      final moments = <int>[];
      for (var i = 1; i <= 10; i++) {
        if (gate.observe('read_file', const {})) {
          moments.add(i);
        }
      }
      expect(moments, [5, 10]);
    });

    test('advisoryBlock null sebelum ambang panggilan minimum', () {
      final gate = VoiGate();
      for (var i = 0; i < 10; i++) {
        gate.observe('read_file', const {});
      }
      expect(gate.advisoryBlock(), isNull);
    });

    test('advisoryBlock muncul bila rasio deklarasi rendah', () {
      final gate = VoiGate();
      for (var i = 0; i < 20; i++) {
        gate.observe('read_file', const {});
      }
      for (var i = 0; i < 5; i++) {
        gate.observe(
          'web_search',
          {'reason': 'membandingkan dua opsi deployment'},
        );
      }
      expect(gate.total.declaredRatio, closeTo(0.2, 1e-9));
      final block = gate.advisoryBlock();
      expect(block, isNotNull);
      expect(block!, contains('[VOI ADVISORY]'));
      expect(block, contains('20%'));
    });

    test('advisoryBlock null bila rasio deklarasi cukup', () {
      final gate = VoiGate();
      for (var i = 0; i < 10; i++) {
        gate.observe('read_file', const {});
      }
      for (var i = 0; i < 20; i++) {
        gate.observe(
          'read_file',
          {'voi': 'memutuskan apakah cache perlu dibersihkan'},
        );
      }
      expect(gate.total.declaredRatio, closeTo(2 / 3, 1e-9));
      expect(gate.advisoryBlock(), isNull);
    });

    test('toJson membawa statistik total', () {
      final gate = VoiGate();
      gate.observe('read_file', {'voi': 'memutuskan skema data utama'});
      final json = gate.total.toJson();
      expect(json['exploratory_calls'], 1);
      expect(json['declared_calls'], 1);
      expect(json['declared_ratio'], 1.0);
    });
  });
}
