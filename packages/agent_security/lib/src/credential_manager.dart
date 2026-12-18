import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:agent_core/agent_core.dart';

import 'secret_store.dart';

/// Result of a credential availability check.
class CredentialCheckResult {
  const CredentialCheckResult({
    required this.available,
    this.reason,
    this.credentials,
  });

  final bool available;
  final String? reason;
  final List<String>? credentials;
}

/// Manages API credentials with support for credential pools
///
/// Credential pools allow distributing API calls across multiple keys
/// for the same provider, with automatic rotation on rate limits or failures.
class CredentialManager {
  CredentialManager({
    required this.storagePath,
    this.rotationStrategy = RotationStrategy.roundRobin,
    this.maxRetries = 3,
    this.retryDelay = const Duration(seconds: 1),
    String? passphrase,
  }) : passphrase =
           passphrase ?? Platform.environment['TIKO_SECRET_PASSPHRASE'];

  final String storagePath;

  /// Passphrase for at-rest encryption (B-02). Defaults to the
  /// TIKO_SECRET_PASSPHRASE environment variable. When set (non-empty),
  /// the storage file is sealed with the audited [SecretStore]
  /// (XChaCha20-Poly1305 under an Argon2id-derived key) instead of plaintext
  /// JSON, and an existing plaintext file is migrated once. When unset, the
  /// plaintext-JSON + chmod 600 behavior is preserved so existing
  /// deployments keep working.
  final String? passphrase;
  final RotationStrategy rotationStrategy;
  final int maxRetries;
  final Duration retryDelay;

  /// Map of provider -> list of credential entries
  final Map<String, List<CredentialEntry>> _credentials = {};

  /// Map of provider -> current index for round-robin
  final Map<String, int> _currentIndices = {};

  /// Map of provider -> rate limit tracking
  final Map<String, RateLimitTracker> _rateLimitTrackers = {};

  bool _initialized = false;

  /// Initialize the credential manager
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final file = File(storagePath);
      if (await file.exists()) {
        final data = await _readStorage(file);

        for (final entry in data.entries) {
          final provider = entry.key;
          final creds = entry.value as List<dynamic>;
          _credentials[provider] = creds
              .map((c) => CredentialEntry.fromJson(c as Map<String, dynamic>))
              .toList();
          _currentIndices[provider] = 0;
          _rateLimitTrackers[provider] = RateLimitTracker();
        }
        if (!Platform.isWindows) {
          await _tightenPermissions(file);
        }
        // Migrate plaintext storage to the sealed format once at startup
        // when a passphrase is configured (B-02).
        if (_encryptionEnabled && !_hasStoreMagic(await file.readAsBytes())) {
          await _save();
        }
      }
      _initialized = true;
    } catch (e) {
      // Failed to initialize
      _initialized = false;
      rethrow;
    }
  }

  /// Add a credential for a provider
  Future<void> addCredential({
    required String provider,
    required String key,
    String? name,
    String? model,
    Map<String, dynamic>? metadata,
  }) async {
    if (!_credentials.containsKey(provider)) {
      _credentials[provider] = [];
      _currentIndices[provider] = 0;
      _rateLimitTrackers[provider] = RateLimitTracker();
    }

    final entry = CredentialEntry(
      id: _generateId(),
      provider: provider,
      key: key,
      name: name ?? 'key_${_credentials[provider]!.length + 1}',
      model: model,
      metadata: metadata ?? {},
      createdAt: DateTime.now().toUtc(),
      lastUsed: null,
      usageCount: 0,
      failures: 0,
    );

    _credentials[provider]!.add(entry);
    await _save();
  }

  /// Remove a credential
  Future<void> removeCredential(String id) async {
    for (final provider in _credentials.keys) {
      _credentials[provider]?.removeWhere((entry) => entry.id == id);
    }
    await _save();
  }

  /// Rotasi terjadwal berbasis TTL (R2): hapus semua entri yang usianya
  /// (sejak [CredentialEntry.createdAt]) melampaui [maxAge]. Kredensial
  /// kadaluarsa dicabut dari pool — bukan sekadar ditandai — sehingga
  /// token long-lived tidak diam-diam dipakai selamanya. Idempoten:
  /// menjalankan dua kali tanpa entri kadaluarsa tidak menulis ulang
  /// storage. Mengembalikan daftar id yang dihapus (untuk audit/CLI).
  Future<List<String>> enforceRotation({
    required Duration maxAge,
    DateTime? now,
  }) async {
    final reference = (now ?? DateTime.now()).toUtc();
    final removed = <String>[];
    for (final provider in _credentials.keys.toList()) {
      final entries = _credentials[provider]!;
      final expired = entries
          .where((e) => reference.difference(e.createdAt) > maxAge)
          .map((e) => e.id)
          .toList();
      if (expired.isEmpty) continue;
      entries.removeWhere((e) => expired.contains(e.id));
      removed.addAll(expired);
    }
    if (removed.isNotEmpty) await _save();
    return removed;
  }

  /// Statistik pool kredensial (R1): ringkasan per-provider TANPA nilai
  /// key — aman untuk snapshot Security Center dan output CLI.
  List<CredentialProviderStats> stats() {
    final result = <CredentialProviderStats>[];
    for (final entry in _credentials.entries) {
      final entries = entry.value;
      DateTime? oldest;
      DateTime? newestUsed;
      var usage = 0;
      var failures = 0;
      for (final e in entries) {
        if (oldest == null || e.createdAt.isBefore(oldest)) {
          oldest = e.createdAt;
        }
        final lu = e.lastUsed;
        if (lu != null && (newestUsed == null || lu.isAfter(newestUsed))) {
          newestUsed = lu;
        }
        usage += e.usageCount;
        failures += e.failures;
      }
      result.add(
        CredentialProviderStats(
          provider: entry.key,
          count: entries.length,
          totalUsage: usage,
          totalFailures: failures,
          oldestCreatedAt: oldest,
          newestLastUsed: newestUsed,
        ),
      );
    }
    result.sort((a, b) => a.provider.compareTo(b.provider));
    return result;
  }

  /// Entri satu provider dalam bentuk aman-tampil (key dimasking) —
  /// dipakai CLI `credential list/show` dan status OAuth.
  List<CredentialEntryView> entriesForProvider(String provider) {
    return [
      for (final e in _credentials[provider] ?? const <CredentialEntry>[])
        CredentialEntryView(
          id: e.id,
          name: e.name,
          maskedKey: e.maskedKey,
          model: e.model,
          usageCount: e.usageCount,
          failures: e.failures,
          createdAt: e.createdAt,
          lastUsed: e.lastUsed,
        ),
    ];
  }

  /// Cari satu entri berdasar id dalam bentuk aman-tampil (key dimasking);
  /// null bila id tidak dikenal.
  CredentialEntryView? findCredential(String id) {
    for (final entries in _credentials.values) {
      for (final e in entries) {
        if (e.id == id) {
          return CredentialEntryView(
            id: e.id,
            name: e.name,
            maskedKey: e.maskedKey,
            model: e.model,
            usageCount: e.usageCount,
            failures: e.failures,
            createdAt: e.createdAt,
            lastUsed: e.lastUsed,
          );
        }
      }
    }
    return null;
  }

  /// Catat rotasi manual (R1 CLI `credential rotate`): pengguna mengganti
  /// nilai secret di penyedia lalu mencatatnya di sini — usia TTL
  /// disetel ulang (createdAt = sekarang) dan counter usage/failures
  /// dibersihkan. Melempar [StateError] bila id tidak dikenal.
  Future<void> markRotated(String id, {DateTime? now}) async {
    for (final entries in _credentials.values) {
      for (final e in entries) {
        if (e.id == id) {
          e.createdAt = (now ?? DateTime.now()).toUtc();
          e.usageCount = 0;
          e.failures = 0;
          await _save();
          return;
        }
      }
    }
    throw StateError('Kredensial tidak dikenal: $id');
  }

  /// Get a credential for a provider (with rotation)
  Future<CredentialEntry?> getCredential({
    required String provider,
    String? model,
  }) async {
    if (!_credentials.containsKey(provider) ||
        _credentials[provider]!.isEmpty) {
      return null;
    }

    // Check rate limits and rotate if needed
    await _checkRateLimits(provider);

    // Get credential based on rotation strategy
    final entry = _getCredentialByStrategy(provider, model);

    if (entry != null) {
      // Update usage stats
      entry.lastUsed = DateTime.now().toUtc();
      entry.usageCount++;
      await _save();
    }

    return entry;
  }

  /// Check rate limits and rotate credentials if needed
  Future<void> _checkRateLimits(String provider) async {
    if (!_rateLimitTrackers.containsKey(provider)) return;

    final tracker = _rateLimitTrackers[provider]!;

    // Check if current credential is rate limited
    final currentIndex = _currentIndices[provider] ?? 0;
    if (currentIndex < _credentials[provider]!.length) {
      final currentEntry = _credentials[provider]![currentIndex];
      if (tracker.isRateLimited(currentEntry.id)) {
        // Rotate to next credential
        await _rotateCredential(provider);
      }
    }
  }

  /// Get credential based on rotation strategy
  CredentialEntry? _getCredentialByStrategy(String provider, String? model) {
    if (!_credentials.containsKey(provider) ||
        _credentials[provider]!.isEmpty) {
      return null;
    }

    switch (rotationStrategy) {
      case RotationStrategy.roundRobin:
        return _getRoundRobin(provider, model);
      case RotationStrategy.leastUsed:
        return _getLeastUsed(provider, model);
      case RotationStrategy.random:
        return _getRandom(provider, model);
      case RotationStrategy.firstAvailable:
        return _getFirstAvailable(provider, model);
    }
  }

  /// Round-robin strategy
  CredentialEntry? _getRoundRobin(String provider, String? model) {
    final entries = _credentials[provider]!;
    final currentIndex = _currentIndices[provider] ?? 0;

    // Find next available credential
    for (var i = 0; i < entries.length; i++) {
      final index = (currentIndex + i) % entries.length;
      final entry = entries[index];

      // Check if model matches
      if (model != null && entry.model != null && entry.model != model) {
        continue;
      }

      // Check if credential is rate limited
      final tracker = _rateLimitTrackers[provider]!;
      if (!tracker.isRateLimited(entry.id)) {
        _currentIndices[provider] = (index + 1) % entries.length;
        return entry;
      }
    }

    return null;
  }

  /// Least used strategy
  CredentialEntry? _getLeastUsed(String provider, String? model) {
    final entries = _credentials[provider]!;

    CredentialEntry? bestEntry;
    int minUsage = double.infinity.toInt();

    for (final entry in entries) {
      // Check model match
      if (model != null && entry.model != null && entry.model != model) {
        continue;
      }

      // Check rate limit
      final tracker = _rateLimitTrackers[provider]!;
      if (tracker.isRateLimited(entry.id)) {
        continue;
      }

      if (entry.usageCount < minUsage) {
        minUsage = entry.usageCount;
        bestEntry = entry;
      }
    }

    return bestEntry;
  }

  /// Random strategy
  CredentialEntry? _getRandom(String provider, String? model) {
    final entries = _credentials[provider]!;
    final available = <CredentialEntry>[];

    for (final entry in entries) {
      // Check model match
      if (model != null && entry.model != null && entry.model != model) {
        continue;
      }

      // Check rate limit
      final tracker = _rateLimitTrackers[provider]!;
      if (!tracker.isRateLimited(entry.id)) {
        available.add(entry);
      }
    }

    if (available.isEmpty) return null;

    return available[DateTime.now().millisecondsSinceEpoch % available.length];
  }

  /// First available strategy
  CredentialEntry? _getFirstAvailable(String provider, String? model) {
    final entries = _credentials[provider]!;

    for (final entry in entries) {
      // Check model match
      if (model != null && entry.model != null && entry.model != model) {
        continue;
      }

      // Check rate limit
      final tracker = _rateLimitTrackers[provider]!;
      if (!tracker.isRateLimited(entry.id)) {
        return entry;
      }
    }

    return null;
  }

  /// Rotate to next credential for a provider
  Future<void> _rotateCredential(String provider) async {
    if (!_currentIndices.containsKey(provider)) {
      _currentIndices[provider] = 0;
      return;
    }

    _currentIndices[provider] =
        (_currentIndices[provider]! + 1) % _credentials[provider]!.length;
  }

  /// Report a failure for a credential
  Future<void> reportFailure(String credentialId) async {
    for (final provider in _credentials.keys) {
      for (final entry in _credentials[provider]!) {
        if (entry.id == credentialId) {
          entry.failures++;
          await _save();
          return;
        }
      }
    }
  }

  /// Report rate limit hit for a credential
  Future<void> reportRateLimit(String credentialId, Duration retryAfter) async {
    for (final provider in _credentials.keys) {
      if (_rateLimitTrackers.containsKey(provider)) {
        _rateLimitTrackers[provider]!.reportRateLimit(credentialId, retryAfter);
      }
    }
  }

  /// Check if credentials are available for a tool call
  Future<CredentialCheckResult> checkCredentials(ToolCall call) async {
    // Extract provider from tool name or args
    final provider = _extractProvider(call);

    if (provider == null) {
      return CredentialCheckResult(
        available: true,
        reason: 'No credentials required for ${call.name}',
      );
    }

    final credential = await getCredential(provider: provider);

    if (credential == null) {
      return CredentialCheckResult(
        available: false,
        reason: 'No credentials available for $provider',
      );
    }

    return CredentialCheckResult(
      available: true,
      credentials: [credential.key],
    );
  }

  /// Extract provider from tool call
  String? _extractProvider(ToolCall call) {
    // Check for provider in tool name
    const providerPatterns = [
      'openai_',
      'anthropic_',
      'google_',
      'mistral_',
      'groq_',
      'openrouter_',
      'nous_',
      'portal_',
    ];

    for (final pattern in providerPatterns) {
      if (call.name.startsWith(pattern)) {
        return call.name.substring(0, pattern.length - 1);
      }
    }

    // Check for provider in args
    if (call.args.containsKey('provider')) {
      return call.args['provider'] as String?;
    }

    return null;
  }

  static const String _storageKey = 'credentials';
  static const String _storeMagic = 'TSS2';

  /// Counter nama tmp unik (hindari race rename antar save konkuren).
  static int _saveSeq = 0;

  bool get _encryptionEnabled => passphrase != null && passphrase!.isNotEmpty;

  bool _hasStoreMagic(List<int> raw) {
    if (raw.length < _storeMagic.length) return false;
    return utf8.decode(
          raw.sublist(0, _storeMagic.length),
          allowMalformed: true,
        ) ==
        _storeMagic;
  }

  /// Load the provider->entries JSON map from storage, transparently
  /// decrypting the SecretStore v2 format when present.
  Future<Map<String, dynamic>> _readStorage(File file) async {
    final raw = await file.readAsBytes();
    if (_hasStoreMagic(raw)) {
      if (!_encryptionEnabled) {
        throw StateError(
          'File kredensial terenkripsi tetapi passphrase tidak tersedia '
          '(setel TIKO_SECRET_PASSPHRASE atau teruskan passphrase).',
        );
      }
      final store = SecretStore(path: storagePath, passphrase: passphrase!);
      final payload = await store.read(_storageKey);
      if (payload == null || payload.isEmpty) return {};
      return jsonDecode(payload) as Map<String, dynamic>;
    }
    return jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
  }

  /// Tighten loose permissions on an existing storage file (B-02).
  Future<void> _tightenPermissions(File file) async {
    final stat = await file.stat();
    if (stat.mode & 511 != 384) {
      final result = await Process.run('chmod', ['600', file.path]);
      if (result.exitCode != 0) {
        throw StateError(
          'Tidak dapat mengamankan permission file kredensial: ${result.stderr}',
        );
      }
    }
  }

  /// Save credentials to storage (B-02): atomic write, strict file
  /// permissions on POSIX, and honest failures propagated to the caller.
  Future<void> _save() async {
    final data = <String, List<Map<String, dynamic>>>{};
    for (final entry in _credentials.entries) {
      data[entry.key] = entry.value.map((c) => c.toJson()).toList();
    }
    final file = File(storagePath);
    await file.parent.create(recursive: true);
    if (_encryptionEnabled) {
      // Seal ke file sementara lalu rename atomik. Plaintext lama tidak
      // pernah dihapus sebelum salinan tersegel utuh ada — bila penulisan
      // gagal, data lama tetap utuh (tanpa jendela kehilangan data). Nama
      // tmp unik: dua save konkuren tidak berebut rename yang sama.
      final tmpPath =
          '$storagePath.${DateTime.now().microsecondsSinceEpoch}.${_saveSeq++}.seal.tmp';
      final tmpStore = SecretStore(path: tmpPath, passphrase: passphrase!);
      await tmpStore.write(_storageKey, jsonEncode(data));
      await File(tmpPath).rename(storagePath);
      return;
    }
    final tmp = File(
      '$storagePath.${DateTime.now().microsecondsSinceEpoch}.${_saveSeq++}.tmp',
    );
    await tmp.writeAsString(jsonEncode(data), flush: true);
    if (!Platform.isWindows) {
      final result = await Process.run('chmod', ['600', tmp.path]);
      if (result.exitCode != 0) {
        try {
          await tmp.delete();
        } catch (_) {} // best-effort
        throw StateError(
          'Tidak dapat mengamankan permission file kredensial: ${result.stderr}',
        );
      }
    }
    try {
      await tmp.rename(storagePath);
    } on FileSystemException {
      if (await file.exists()) await file.delete();
      await tmp.rename(storagePath);
    }
  }

  /// Generate a unique ID (B-11): 16 bytes from a CSPRNG, hex-encoded.
  String _generateId() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Rotation strategies for credential selection
/// Ringkasan pool kredensial satu provider (tanpa nilai key).
class CredentialProviderStats {
  const CredentialProviderStats({
    required this.provider,
    required this.count,
    this.totalUsage = 0,
    this.totalFailures = 0,
    this.oldestCreatedAt,
    this.newestLastUsed,
  });

  final String provider;
  final int count;
  final int totalUsage;
  final int totalFailures;
  final DateTime? oldestCreatedAt;
  final DateTime? newestLastUsed;

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'count': count,
    'total_usage': totalUsage,
    'total_failures': totalFailures,
    'oldest_created_at': oldestCreatedAt?.toIso8601String(),
    'newest_last_used': newestLastUsed?.toIso8601String(),
  };
}

/// Tampilan aman satu entri kredensial: key selalu dimasking, tidak ada
/// jalur untuk mengekspos nilai asli lewat CLI/snapshot.
class CredentialEntryView {
  const CredentialEntryView({
    required this.id,
    required this.name,
    required this.maskedKey,
    this.model,
    this.usageCount = 0,
    this.failures = 0,
    this.createdAt,
    this.lastUsed,
  });

  final String id;
  final String name;
  final String maskedKey;
  final String? model;
  final int usageCount;
  final int failures;
  final DateTime? createdAt;
  final DateTime? lastUsed;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'masked_key': maskedKey,
    if (model != null) 'model': model,
    'usage_count': usageCount,
    'failures': failures,
    'created_at': createdAt?.toIso8601String(),
    'last_used': lastUsed?.toIso8601String(),
  };
}

enum RotationStrategy {
  /// Select credentials in round-robin order
  roundRobin,

  /// Select the least used credential
  leastUsed,

  /// Select a random credential
  random,

  /// Select the first available credential
  firstAvailable,
}

/// A single credential entry
class CredentialEntry {
  CredentialEntry({
    required this.id,
    required this.provider,
    required this.key,
    required this.name,
    this.model,
    this.metadata = const {},
    required this.createdAt,
    this.lastUsed,
    this.usageCount = 0,
    this.failures = 0,
  });

  final String id;
  final String provider;
  final String key;
  final String name;
  final String? model;
  final Map<String, dynamic> metadata;
  DateTime createdAt;
  DateTime? lastUsed;
  int usageCount;
  int failures;

  /// Get the masked key for display (show only first and last characters)
  String get maskedKey {
    if (key.length <= 4) return '****';
    return '${key.substring(0, 2)}****${key.substring(key.length - 2)}';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider,
    'key': key,
    'name': name,
    'model': model,
    'metadata': metadata,
    'createdAt': createdAt.toIso8601String(),
    'lastUsed': lastUsed?.toIso8601String(),
    'usageCount': usageCount,
    'failures': failures,
  };

  factory CredentialEntry.fromJson(Map<String, dynamic> json) {
    return CredentialEntry(
      id: json['id'] as String,
      provider: json['provider'] as String,
      key: json['key'] as String,
      name: json['name'] as String,
      model: json['model'] as String?,
      metadata: json['metadata'] as Map<String, dynamic>? ?? {},
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      lastUsed: json['lastUsed'] != null
          ? DateTime.parse(json['lastUsed'] as String).toUtc()
          : null,
      usageCount: json['usageCount'] as int? ?? 0,
      failures: json['failures'] as int? ?? 0,
    );
  }
}

/// Tracks rate limits for credentials
class RateLimitTracker {
  final Map<String, RateLimitEntry> _entries = {};

  /// Check if a credential is rate limited
  bool isRateLimited(String credentialId) {
    final entry = _entries[credentialId];
    if (entry == null) return false;

    return DateTime.now().isBefore(entry.retryAfter);
  }

  /// Report a rate limit hit
  void reportRateLimit(String credentialId, Duration retryAfter) {
    _entries[credentialId] = RateLimitEntry(
      retryAfter: DateTime.now().add(retryAfter),
    );
  }

  /// Clear rate limit for a credential
  void clearRateLimit(String credentialId) {
    _entries.remove(credentialId);
  }
}

/// Rate limit entry
class RateLimitEntry {
  final DateTime retryAfter;

  RateLimitEntry({required this.retryAfter});
}
