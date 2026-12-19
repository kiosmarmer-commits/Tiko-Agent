import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../l10n/loc.dart';
import 'link_launcher.dart';
import 'p12_download.dart';

/// docs/83 — kartu status TLS dashboard (Security): kedaluwarsa CA/leaf,
/// unduh CA, profil iOS, pasang CA di mesin ini, dan terbitkan sertifikat
/// klien. String lama tetap literal; string mobileconfig baru memakai ARB.
/// Kartu hanya tampil bila daemon mengaktifkan `api.tls` (status != null).
class TlsStatusCard extends StatefulWidget {
  const TlsStatusCard({
    super.key,
    required this.status,
    this.onInstallTrustedCa,
    this.onIssueClientCert,
    this.onIssueClientMobileConfig,
    this.onDownloadMobileConfig,
    required this.tlsCaUrl,
    required this.tlsMobileconfigUrl,
  });

  final TlsStatus? status;
  final Future<Map<String, dynamic>> Function()? onInstallTrustedCa;
  final Future<Map<String, dynamic>> Function(String deviceId,
      {String password})? onIssueClientCert;
  final Future<String> Function(
    String deviceId, {
    String password,
    int days,
  })? onIssueClientMobileConfig;
  final Future<String> Function(String filename, String profile)?
      onDownloadMobileConfig;
  final Uri Function() tlsCaUrl;
  final Uri Function() tlsMobileconfigUrl;

  @override
  State<TlsStatusCard> createState() => _TlsStatusCardState();
}

class _TlsStatusCardState extends State<TlsStatusCard> {
  bool _installing = false;
  bool _issuing = false;
  bool _issuingMobileConfig = false;
  String? _message;

  Future<void> _install() async {
    final action = widget.onInstallTrustedCa;
    if (action == null || _installing) return;
    setState(() {
      _installing = true;
      _message = null;
    });
    try {
      final result = await action();
      setState(() {
        _message = (result['ok'] == true)
            ? 'CA terpasang di trust store mesin ini.'
            : 'Gagal: ${result['error'] ?? 'tidak diketahui'}';
      });
    } catch (e) {
      setState(() => _message = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  Future<void> _issueClientCert() async {
    final action = widget.onIssueClientCert;
    if (action == null || _issuing) return;
    final deviceId = _deviceController.text.trim();
    if (deviceId.isEmpty) {
      setState(() => _message = 'Isi nama perangkat dulu.');
      return;
    }
    setState(() {
      _issuing = true;
      _message = null;
    });
    try {
      final result = await action(deviceId, password: _passwordController.text);
      final p12 = result['p12_base64'];
      setState(() {
        _message = (result['ok'] == true)
            ? 'Sertifikat klien "$deviceId" diterbitkan'
                '${p12 is String && p12.isNotEmpty ? ' — bundel .p12 siap diunduh' : ''}.'
            : 'Gagal: ${result['error'] ?? 'tidak diketahui'}';
      });
      if (p12 is String && p12.isNotEmpty && mounted) {
        await _showP12Sheet(deviceId, p12);
      }
    } catch (e) {
      setState(() => _message = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  Future<void> _issueClientMobileConfig() async {
    final action = widget.onIssueClientMobileConfig;
    if (action == null || _issuingMobileConfig) return;
    final deviceId = _deviceController.text.trim();
    if (deviceId.isEmpty) {
      setState(() => _message = 'Isi nama perangkat dulu.');
      return;
    }
    final loc = locOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(loc.tlsMobileconfigDialogTitle),
        content: Text(loc.tlsMobileconfigDialogWarning),
        actions: [
          TextButton(
            key: const Key('tls-mobileconfig-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(loc.cancel),
          ),
          FilledButton(
            key: const Key('tls-mobileconfig-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(loc.tlsMobileconfigConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _issuingMobileConfig = true;
      _message = null;
    });
    try {
      final profile = await action(
        deviceId,
        password: _passwordController.text,
      );
      if (profile.trim().isEmpty) {
        throw StateError('empty mobileconfig');
      }
      final download =
          widget.onDownloadMobileConfig ?? downloadMobileConfig;
      final path = await download(
        '$deviceId.mobileconfig',
        profile,
      );
      if (!mounted) return;
      setState(() {
        _message = path.isEmpty
            ? loc.tlsMobileconfigDownloadStarted
            : '${loc.tlsMobileconfigSaved} $path';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _message = loc.tlsMobileconfigError);
      }
    } finally {
      if (mounted) {
        setState(() => _issuingMobileConfig = false);
      }
    }
  }

  /// docs/83 — unduh .p12: web via anchor `package:web` (atribut download),
  /// IO via file sementara (path ditampilkan). Fail-closed: base64 hanya
  /// diproses di sini, tidak pernah lewat safeExternalUri.
  Future<void> _showP12Sheet(String deviceId, String p12Base64) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sertifikat klien: $deviceId',
                  style: Theme.of(sheetContext).textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text(
                'Bundel .p12 berisi private key — simpan aman, hanya untuk '
                'perangkat ini.',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    key: const Key('tls-p12-download'),
                    onPressed: () async {
                      final pathOrEmpty = await downloadP12(
                          '$deviceId.p12', p12Base64);
                      if (!sheetContext.mounted) return;
                      Navigator.of(sheetContext).pop();
                      setState(() {
                        _message = pathOrEmpty.isEmpty
                            ? 'Unduhan .p12 dimulai.'
                            : '.p12 disimpan di: $pathOrEmpty';
                      });
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Unduh .p12'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: const Key('tls-p12-copy'),
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: p12Base64));
                      if (sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                      }
                    },
                    child: const Text('Salin base64'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  final _deviceController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _deviceController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    if (status == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final loc = locOf(context);
    String? expiry(String? notAfter, int? daysLeft) {
      if (notAfter == null) return null;
      final days = daysLeft == null ? '' : ' (sisa $daysLeft hari)';
      return '$notAfter$days';
    }

    return Card(
      key: const Key('tls-status-card'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.lock_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('HTTPS Dashboard (CA lokal)',
                      style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'https://${status.hostname.isEmpty ? 'tiko.local' : status.hostname}'
              ':${status.tlsPort}/',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              'CA berlaku sampai: ${expiry(status.caNotAfter, status.caDaysLeft) ?? '-'}',
            ),
            Text(
              'Sertifikat server berlaku sampai: '
              '${expiry(status.leafNotAfter, status.leafDaysLeft) ?? '-'} '
              '— renewal otomatis < ${status.renewMarginDays} hari.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('tls-download-ca'),
                  onPressed: () =>
                      openExternalLink(context, widget.tlsCaUrl()),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Unduh CA (.crt)'),
                ),
                OutlinedButton.icon(
                  key: const Key('tls-ios-profile'),
                  onPressed: () =>
                      openExternalLink(context, widget.tlsMobileconfigUrl()),
                  icon: const Icon(Icons.phone_iphone, size: 18),
                  label: const Text('Profil iOS'),
                ),
                if (widget.onInstallTrustedCa != null)
                  OutlinedButton.icon(
                    key: const Key('tls-install-ca'),
                    onPressed: _installing ? null : _install,
                    icon: const Icon(Icons.desktop_windows, size: 18),
                    label: Text(_installing
                        ? 'Memasang...'
                        : 'Pasang CA di mesin ini'),
                  ),
              ],
            ),
            if (widget.onIssueClientCert != null ||
                widget.onIssueClientMobileConfig != null) ...[
              const SizedBox(height: 12),
              Text('Sertifikat klien (mTLS)',
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('tls-client-device'),
                      controller: _deviceController,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Nama perangkat (mis. laptop-utama)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('tls-client-password'),
                      controller: _passwordController,
                      obscureText: true,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Password .p12 (opsional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (widget.onIssueClientCert != null)
                FilledButton.tonal(
                  key: const Key('tls-issue-client'),
                  onPressed: _issuing ? null : _issueClientCert,
                  child: Text(_issuing
                      ? 'Menerbitkan...'
                      : 'Terbitkan sertifikat klien'),
                ),
              if (widget.onIssueClientMobileConfig != null) ...[
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  key: const Key('tls-issue-mobileconfig'),
                  onPressed:
                      _issuingMobileConfig ? null : _issueClientMobileConfig,
                  icon: const Icon(Icons.phone_iphone, size: 18),
                  label: Text(_issuingMobileConfig
                      ? loc.tlsMobileconfigPreparing
                      : loc.tlsMobileconfigButton),
                ),
              ],
            ],
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
