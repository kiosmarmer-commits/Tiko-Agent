import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// Simbol deklarasi Dart hasil full AST (package:analyzer), bukan regex.
class DartAstSymbol {
  const DartAstSymbol({
    required this.name,
    required this.kind,
    required this.startLine,
    required this.endLine,
  });

  final String name;

  /// class | mixin | enum | extension | function | method | getter | setter
  final String kind;

  /// Baris awal deklarasi (1-based).
  final int startLine;

  /// Baris akhir node deklarasi (1-based, inklusif).
  final int endLine;
}

/// Index satu file Dart: simbol, referensi identifier, dan invoke statis
/// per caller. Semua diturunkan dari AST — komentar dan string literal tidak
/// menghasilkan simbol/referensi/invoke.
class DartAstFileIndex {
  const DartAstFileIndex({
    required this.symbols,
    required this.references,
    required this.invocationsByCaller,
  });

  final List<DartAstSymbol> symbols;

  /// nama identifier -> baris (1-based) tempat nama itu muncul.
  final Map<String, Set<int>> references;

  /// caller -> nama invoke statis. Caller = fungsi/metode terdalam yang
  /// menaungi invoke; invoke di luar fungsi/metode (top-level, inisialisasi
  /// field) dikategorikan [topLevelCaller]. Nama callee belum di-resolve
  /// secara semantik — pencocokan ke definisi dilakukan pemanggil.
  final Map<String, Set<String>> invocationsByCaller;
}

/// Full AST untuk source Dart via `package:analyzer` (parser resmi Dart).
/// Sintaks rusak tetap di-parse best-effort; kegagalan parse → [tryParse]
/// mengembalikan null agar pemanggil bisa fallback.
abstract final class DartAstIndex {
  /// Label caller untuk invoke di luar fungsi/metode.
  static const topLevelCaller = '<top-level>';

  static DartAstFileIndex? tryParse(String source) {
    try {
      return _parse(source);
    } catch (_) {
      return null; // fail-soft: pemanggil fallback ke jalur regex lama
    }
  }

  static DartAstFileIndex _parse(String source) {
    final result = parseString(content: source, throwIfDiagnostics: false);

    // Token analyzer 12 mengekspos offset, bukan nomor baris — hitung baris
    // (1-based) dari offset secara deterministik.
    final lineStarts = <int>[0];
    for (var i = 0; i < source.length; i++) {
      if (source.codeUnitAt(i) == 0x0a) lineStarts.add(i + 1);
    }
    int lineOf(int offset) {
      var lo = 0;
      var hi = lineStarts.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (lineStarts[mid] <= offset) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo;
    }

    final symbols = <DartAstSymbol>[];
    final references = <String, Set<int>>{};
    final invocations = <String, Set<String>>{};

    void addReference(String name, int line) {
      if (name.isEmpty || line <= 0) return;
      (references[name] ??= <int>{}).add(line);
    }

    final declarations = _DeclarationVisitor(
      lineOf: lineOf,
      onSymbol: (name, kind, node) {
        symbols.add(
          DartAstSymbol(
            name: name,
            kind: kind,
            startLine: lineOf(node.beginToken.offset),
            endLine: lineOf(node.endToken.offset),
          ),
        );
        // Nama deklarasi di analyzer 12 berupa Token (bukan node
        // SimpleIdentifier), jadi baris deklarasi dicatat eksplisit agar
        // action `refs` tetap menyertakan situs definisi.
        addReference(name, lineOf(node.beginToken.offset));
      },
      onIdentifier: addReference,
    );
    result.unit.accept(declarations);

    final invocationVisitor = _InvocationVisitor(
      lineOf: lineOf,
      onInvoke: (caller, callee, line) {
        (invocations[caller] ??= <String>{}).add(callee);
        // Callee invocation juga dicatat sebagai referensi agar action
        // `refs` menemukan situs pakai meski nama berupa Token AST.
        addReference(callee, line);
      },
    );
    result.unit.accept(invocationVisitor);

    return DartAstFileIndex(
      symbols: symbols,
      references: references,
      invocationsByCaller: invocations,
    );
  }
}

class _DeclarationVisitor extends RecursiveAstVisitor<void> {
  _DeclarationVisitor({
    required this.lineOf,
    required this.onSymbol,
    required this.onIdentifier,
  });

  final int Function(int offset) lineOf;
  final void Function(String name, String kind, AstNode node) onSymbol;
  final void Function(String name, int line) onIdentifier;

  void _symbol(String name, String kind, AstNode node) {
    if (name.isEmpty) return;
    onSymbol(name, kind, node);
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    _symbol(node.namePart.typeName.lexeme, 'class', node);
    super.visitClassDeclaration(node);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    _symbol(node.namePart.typeName.lexeme, 'enum', node);
    super.visitEnumDeclaration(node);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    _symbol(node.name.lexeme, 'mixin', node);
    super.visitMixinDeclaration(node);
  }

  @override
  void visitExtensionDeclaration(ExtensionDeclaration node) {
    _symbol(node.name?.lexeme ?? '', 'extension', node);
    super.visitExtensionDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _symbol(node.name.lexeme, 'function', node);
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    final kind = node.isGetter
        ? 'getter'
        : node.isSetter
            ? 'setter'
            : 'method';
    _symbol(node.name.lexeme, kind, node);
    super.visitMethodDeclaration(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    onIdentifier(node.name, lineOf(node.beginToken.offset));
    super.visitSimpleIdentifier(node);
  }
}

class _InvocationVisitor extends RecursiveAstVisitor<void> {
  _InvocationVisitor({required this.lineOf, required this.onInvoke});

  final int Function(int offset) lineOf;
  final void Function(String caller, String callee, int line) onInvoke;
  final _callers = <String>[];

  String get _caller =>
      _callers.isEmpty ? DartAstIndex.topLevelCaller : _callers.last;

  void _invoke(String? callee, int offset) {
    final name = callee ?? '';
    if (name.isEmpty) return;
    onInvoke(_caller, name, lineOf(offset));
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _callers.add(node.name.lexeme);
    super.visitFunctionDeclaration(node);
    _callers.removeLast();
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _callers.add(node.name.lexeme);
    super.visitMethodDeclaration(node);
    _callers.removeLast();
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _invoke(node.methodName.name, node.methodName.beginToken.offset);
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    final function = node.function;
    if (function is Identifier) {
      // PrefixedIdentifier.name berbentuk "prefix.nama" — dipakai segmen
      // terakhir agar cocok dengan nama definisi.
      _invoke(function.name.split('.').last, function.beginToken.offset);
    }
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final constructor = node.constructorName;
    // Nama tipe berupa Token di analyzer 12 — diambil dari source, generik
    // dan prefix dipotong agar cocok dengan nama class definisi.
    final typeSource = constructor.type.toSource();
    final typeName = typeSource.split('<').first.split('.').last;
    _invoke(typeName, constructor.type.beginToken.offset);
    final constructorName = constructor.name;
    if (constructorName != null) {
      _invoke(constructorName.name, constructorName.beginToken.offset);
    }
    super.visitInstanceCreationExpression(node);
  }
}
