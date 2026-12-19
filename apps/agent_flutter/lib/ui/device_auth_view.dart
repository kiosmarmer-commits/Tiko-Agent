import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tiko_widgets/tiko_widgets.dart';

import '../l10n/loc.dart';
import 'api_error_present.dart';
import 'page_header.dart';
import 'theme.dart';

class DeviceAuthPage extends StatefulWidget {
  const DeviceAuthPage({
    super.key,
    required this.online,
    this.onChallenge,
    this.onAuthenticate,
  });

  final bool online;
  final Future<Map<String, dynamic>> Function(String deviceId)? onChallenge;
  final Future<Map<String, dynamic>> Function(
    String deviceId,
    String nonce,
    String signature,
  )? onAuthenticate;

  @override
  State<DeviceAuthPage> createState() => _DeviceAuthPageState();
}

class _DeviceAuthPageState extends State<DeviceAuthPage> {
  final _deviceId = TextEditingController();
  final _signature = TextEditingController();
  final _token = TextEditingController();
  Map<String, dynamic>? _challenge;
  Map<String, dynamic>? _session;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _deviceId.dispose();
    _signature.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _requestChallenge() async {
    final action = widget.onChallenge;
    final deviceId = _deviceId.text.trim();
    if (action == null || deviceId.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final challenge = await action(deviceId);
      final nonce = challenge['nonce'];
      if (nonce is! String || nonce.isEmpty) {
        throw StateError('device challenge response missing nonce');
      }
      if (!mounted) return;
      setState(() {
        _challenge = challenge;
        _session = null;
        _signature.clear();
        _token.clear();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = describeApiError(locOf(context), error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _authenticate() async {
    final action = widget.onAuthenticate;
    final challenge = _challenge;
    final deviceId = _deviceId.text.trim();
    final nonce = '${challenge?['nonce'] ?? ''}';
    final signature = _signature.text.trim();
    if (action == null ||
        challenge == null ||
        deviceId.isEmpty ||
        nonce.isEmpty ||
        signature.isEmpty ||
        _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await action(deviceId, nonce, signature);
      final token = session['token'];
      if (token is! String || token.isEmpty) {
        throw StateError('device auth response missing token');
      }
      if (!mounted) return;
      setState(() {
        _session = session;
        _token.text = token;
        _signature.clear();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = describeApiError(locOf(context), error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = locOf(context);
    final challenge = _challenge;
    final session = _session;
    return Column(
      children: [
        PageHeader(
          title: loc.deviceAuthTitle,
          subtitle: loc.deviceAuthSubtitle,
          online: widget.online,
        ),
        if (_error != null)
          StatusViews.errorBanner(context, _error!),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.deviceAuthHint,
                        style: TextStyle(color: context.simpulMuted),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _deviceId,
                        onChanged: (_) => setState(() {
                          _challenge = null;
                          _session = null;
                          _signature.clear();
                          _token.clear();
                        }),
                        decoration: InputDecoration(
                          labelText: loc.deviceAuthDeviceId,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed:
                            _busy ||
                                    widget.onChallenge == null ||
                                    _deviceId.text.trim().isEmpty
                                ? null
                                : _requestChallenge,
                        icon: const Icon(Icons.vpn_key_outlined),
                        label: Text(loc.deviceAuthRequestChallenge),
                      ),
                      if (challenge != null) ...[
                        const SizedBox(height: 16),
                        SelectableText(
                          '${loc.deviceAuthNonce}: ${challenge['nonce'] ?? ''}',
                        ),
                        Text(
                          '${loc.deviceAuthExpires}: ${challenge['expires_at'] ?? '-'}',
                          style: TextStyle(color: context.simpulMuted),
                        ),
                      ],
                      const SizedBox(height: 16),
                      TextField(
                        controller: _signature,
                        obscureText: true,
                        maxLines: 1,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: loc.deviceAuthSignature,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed:
                            _busy ||
                                    widget.onAuthenticate == null ||
                                    challenge == null ||
                                    _deviceId.text.trim().isEmpty ||
                                    _signature.text.trim().isEmpty
                                ? null
                                : _authenticate,
                        icon: const Icon(Icons.verified_user_outlined),
                        label: Text(loc.deviceAuthVerify),
                      ),
                      if (session != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          loc.deviceAuthSuccess,
                          style: TextStyle(color: context.simpulSuccess),
                        ),
                        Text(
                          '${loc.deviceAuthExpires}: ${session['expires_at'] ?? '-'}',
                          style: TextStyle(color: context.simpulMuted),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _token,
                                readOnly: true,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: loc.deviceAuthToken,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: loc.deviceAuthCopyToken,
                              onPressed: () => Clipboard.setData(
                                ClipboardData(text: _token.text),
                              ),
                              icon: const Icon(Icons.copy_outlined),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
