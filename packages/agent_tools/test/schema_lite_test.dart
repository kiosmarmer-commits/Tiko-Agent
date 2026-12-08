// C1 (docs/40) — test validator JSON Schema lite untuk
// `tiko run --output-schema`.
import 'package:agent_tools/agent_tools.dart';
import 'package:test/test.dart';

void main() {
  group('validateAgainstSchema (C1 docs/40)', () {
    test('null schema atau value apapun tanpa schema -> valid', () {
      expect(validateAgainstSchema({'a': 1}, null), isNull);
    });

    test('type: object + required + properties (jalur utama C1)', () {
      const schema = {
        'type': 'object',
        'required': ['name', 'age'],
        'properties': {
          'name': {'type': 'string', 'minLength': 2},
          'age': {'type': 'integer'},
          'tags': {
            'type': 'array',
            'items': {'type': 'string'},
          },
        },
      };
      expect(validateAgainstSchema({'name': 'ab', 'age': 3}, schema), isNull);
      expect(
        validateAgainstSchema({
          'name': 'ab',
          'age': 3,
          'tags': ['x'],
        }, schema),
        isNull,
      );
    });

    test('properti wajib hilang -> error berisi path + nama kunci', () {
      const schema = {
        'type': 'object',
        'required': ['name'],
      };
      final error = validateAgainstSchema({'other': 1}, schema);
      expect(error, isNotNull);
      expect(error, contains(r'$'));
      expect(error, contains("'name'"));
    });

    test('tipe salah pada nested property', () {
      const schema = {
        'type': 'object',
        'properties': {
          'age': {'type': 'integer'},
        },
      };
      final error = validateAgainstSchema({'age': 'x'}, schema);
      expect(error, contains(r'$.age'));
      expect(error, contains('integer'));
    });

    test('items array divalidasi rekursif dengan index di path', () {
      const schema = {
        'type': 'array',
        'items': {
          'type': 'string',
          'maxLength': 3,
        },
      };
      expect(validateAgainstSchema(['ab', 'c'], schema), isNull);
      final error = validateAgainstSchema(['ab', 'abcd'], schema);
      expect(error, contains(r'$[1]'));
    });

    test('enum: nilai di luar daftar ditolak', () {
      const schema = {
        'enum': ['a', 'b'],
      };
      expect(validateAgainstSchema('a', schema), isNull);
      expect(validateAgainstSchema('z', schema), isNotNull);
    });

    test('minItems/maxItems', () {
      const schema = {'type': 'array', 'minItems': 1, 'maxItems': 2};
      expect(validateAgainstSchema(['x'], schema), isNull);
      expect(validateAgainstSchema(<Object?>[], schema), isNotNull);
      expect(validateAgainstSchema(['a', 'b', 'c'], schema), isNotNull);
    });

    test('minLength/maxLength pada string', () {
      const schema = {'type': 'string', 'minLength': 2, 'maxLength': 4};
      expect(validateAgainstSchema('ab', schema), isNull);
      expect(validateAgainstSchema('a', schema), isNotNull);
      expect(validateAgainstSchema('abcde', schema), isNotNull);
    });

    test('tipe tak dikenal fail-open per kunci (didokumentasikan)', () {
      const schema = {'type': 'megakucing'};
      expect(validateAgainstSchema('apapun', schema), isNull);
    });

    test('keyword tidak dikenal diabaikan (fail-open per kunci)', () {
      const schema = {'format': 'email', 'notAKeyword': true};
      expect(validateAgainstSchema('bukan-email', schema), isNull);
    });

    test('integer menolak double, number menerima keduanya', () {
      const intSchema = {'type': 'integer'};
      expect(validateAgainstSchema(3, intSchema), isNull);
      expect(validateAgainstSchema(3.5, intSchema), isNotNull);
      const numSchema = {'type': 'number'};
      expect(validateAgainstSchema(3.5, numSchema), isNull);
      expect(validateAgainstSchema(3, numSchema), isNull);
    });
  });
}
