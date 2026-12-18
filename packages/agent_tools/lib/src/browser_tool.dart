import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agent_core/agent_core.dart';

import 'browser_permissions.dart';
import 'cdp_browser.dart';
import 'path_safety.dart';
import 'sandbox.dart';

/// Browser automation tool that provides full web control capabilities.
///
/// This tool implements comprehensive browser automation similar to Hermes Agent,
/// including:
/// - Page navigation and interaction
/// - Form filling and submission
/// - Element extraction and manipulation
/// - Screenshot capture
/// - PDF generation
/// - Cookie management
/// - Network request interception
class BrowserTool implements Tool {
  BrowserTool({
    this.sandbox,
    this.chromePath,
    this.headless = true,
    this.timeout = const Duration(seconds: 30),
    this.maxResultBytes = 64 * 1024,
    this.allowPrivateUrls = false,
    this.permissions = BrowserPermissions.allowAll,
  });

  final SandboxRunner? sandbox;
  final String? chromePath;
  final bool headless;
  final Duration timeout;
  final int maxResultBytes;
  final bool allowPrivateUrls;

  /// Preset izin granular (read_url/execute_url/download_url) — fail-closed.
  final BrowserPermissions permissions;

  CdpSession? _session;
  bool _isInitialized = false;

  String get name => 'browser';

  String get description =>
      'Browser automation tool for navigating, interacting with, and extracting data from web pages. '
      'Supports navigation, form filling, element extraction, screenshots, and more.';

  @override
  ToolSpec get spec => ToolSpec(
    name: name,
    description: description,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': [
            'navigate',
            'evaluate',
            'read_text',
            'click',
            'type',
            'fill_form',
            'submit_form',
            'extract_element',
            'extract_elements',
            'screenshot',
            'pdf',
            'record',
            'wait_for_selector',
            'wait_for_navigation',
            'go_back',
            'go_forward',
            'reload',
            'get_title',
            'get_url',
            'get_cookies',
            'set_cookie',
            'delete_cookie',
            'close',
          ],
          'description': 'The browser action to perform',
        },
        'url': {
          'type': 'string',
          'description': 'URL to navigate to (for navigate action)',
        },
        'expression': {
          'type': 'string',
          'description':
              'JavaScript expression to evaluate (for evaluate action)',
        },
        'selector': {
          'type': 'string',
          'description': 'CSS selector for element actions',
        },
        'text': {
          'type': 'string',
          'description': 'Text to type or fill (for type, fill_form actions)',
        },
        'form_data': {
          'type': 'object',
          'description': 'Form data as key-value pairs (for fill_form action)',
          'additionalProperties': {'type': 'string'},
        },
        'wait_timeout': {
          'type': 'integer',
          'description': 'Timeout in seconds for wait actions',
          'minimum': 1,
          'maximum': 60,
        },
        'screenshot_path': {
          'type': 'string',
          'description':
              'Path to save screenshot (for screenshot action). '
              'When omitted, saved as a browser artifact under '
              '.tiko/browser/ in the workspace.',
        },
        'duration_ms': {
          'type': 'integer',
          'description':
              'Recording duration in ms for the record action '
              '(default 3000, cap 30000).',
          'minimum': 200,
          'maximum': 30000,
        },
        'pdf_path': {
          'type': 'string',
          'description': 'Path to save PDF (for pdf action)',
        },
        'viewport_width': {
          'type': 'integer',
          'description': 'Viewport width for screenshot/PDF',
          'minimum': 100,
          'maximum': 10000,
        },
        'viewport_height': {
          'type': 'integer',
          'description': 'Viewport height for screenshot/PDF',
          'minimum': 100,
          'maximum': 10000,
        },
      },
      'required': ['action'],
    },
    parallelSafe: false, // Browser operations are not thread-safe
  );

  @override
  Future<ToolResult> run(Map<String, dynamic> args, ToolContext ctx) async {
    final sw = Stopwatch()..start();
    final action = args['action'] as String? ?? '';
    final writesFile =
        action == 'screenshot' || action == 'pdf' || action == 'record';
    final denial = permissions.denialFor(action, writesFile: writesFile);
    if (denial != null) {
      return ToolResult(
        callId: '',
        content: jsonEncode({'success': false, 'error': denial}),
        isError: true,
        durationMs: sw.elapsedMilliseconds,
      );
    }
    final content = await execute(args, workspacePath: ctx.workspacePath);
    final decoded = jsonDecode(content);
    final isError = decoded is Map && decoded['success'] == false;
    return ToolResult(
      callId: '',
      content: content,
      isError: isError,
      durationMs: sw.elapsedMilliseconds,
    );
  }

  Future<String> execute(
    Map<String, dynamic> arguments, {
    String? workspacePath,
  }) async {
    try {
      final action = arguments['action'] as String?;

      if (action == null) {
        return jsonEncode({'success': false, 'error': 'action is required'});
      }

      // Fail-closed sebelum sesi dibuka: path output eksplisit (screenshot/
      // pdf) wajib di dalam workspace — tanpa ini tool bisa menulis file
      // di path arbitrer host.
      if (action == 'screenshot' || action == 'pdf') {
        final explicitPath =
            (arguments[action == 'screenshot' ? 'screenshot_path' : 'pdf_path']
                    as String?)
                ?.trim();
        if (explicitPath != null && explicitPath.isNotEmpty) {
          final ws = workspacePath?.trim() ?? '';
          if (ws.isEmpty) {
            return jsonEncode({
              'success': false,
              'error':
                  'workspacePath wajib untuk path output eksplisit '
                  '(fail-closed)',
            });
          }
          if (PathSafety.resolveInRoot(ws, explicitPath) == null) {
            return jsonEncode({
              'success': false,
              'error': 'path output di luar workspace (fail-closed)',
            });
          }
        }
      }

      // Initialize session if needed
      await _ensureSession();

      final result = await _executeAction(action, arguments, workspacePath);

      return jsonEncode({'success': true, 'result': result});
    } catch (e) {
      return jsonEncode({'success': false, 'error': e.toString()});
    }
  }

  Future<void> _ensureSession() async {
    if (_isInitialized && _session != null) return;

    _session = CdpSession(
      chromePath: chromePath,
      headless: headless,
      timeout: timeout,
      allowPrivateUrls: allowPrivateUrls,
      maxResultBytes: maxResultBytes,
    );

    await _session!.open();
    _isInitialized = true;
  }

  Future<String> _executeAction(
    String action,
    Map<String, dynamic> arguments,
    String? workspacePath,
  ) async {
    final session = _session!;

    switch (action) {
      case 'navigate':
        final url = arguments['url'] as String?;
        if (url == null) throw ArgumentError('url is required for navigate');
        return await session.navigate(url);

      case 'evaluate':
        final expression = arguments['expression'] as String?;
        if (expression == null) {
          throw ArgumentError('expression is required for evaluate');
        }
        return await session.evaluate(expression);

      case 'read_text':
        return await session.readText();

      case 'click':
        final selector = arguments['selector'] as String?;
        if (selector == null) {
          throw ArgumentError('selector is required for click');
        }
        return await _clickElement(selector);

      case 'type':
        final selector = arguments['selector'] as String?;
        final text = arguments['text'] as String?;
        if (selector == null) {
          throw ArgumentError('selector is required for type');
        }
        if (text == null) throw ArgumentError('text is required for type');
        return await _typeText(selector, text);

      case 'fill_form':
        final formData = arguments['form_data'] as Map<String, dynamic>?;
        if (formData == null) {
          throw ArgumentError('form_data is required for fill_form');
        }
        return await _fillForm(formData);

      case 'submit_form':
        final selector = arguments['selector'] as String?;
        return await _submitForm(selector);

      case 'extract_element':
        final selector = arguments['selector'] as String?;
        if (selector == null) {
          throw ArgumentError('selector is required for extract_element');
        }
        return await _extractElement(selector);

      case 'extract_elements':
        final selector = arguments['selector'] as String?;
        if (selector == null) {
          throw ArgumentError('selector is required for extract_elements');
        }
        return await _extractElements(selector);

      case 'screenshot':
        final path = arguments['screenshot_path'] as String?;
        final width = arguments['viewport_width'] as int?;
        final height = arguments['viewport_height'] as int?;
        return await _takeScreenshot(
          path,
          width,
          height,
          workspacePath: workspacePath,
        );

      case 'record':
        final recordUrl = arguments['url'] as String?;
        if (recordUrl != null && recordUrl.isNotEmpty) {
          await session.navigate(recordUrl);
        }
        final durationMs = (arguments['duration_ms'] as int? ?? 3000).clamp(
          200,
          30000,
        );
        return await _recordScreencast(
          workspacePath: workspacePath,
          durationMs: durationMs,
        );

      case 'pdf':
        final path = arguments['pdf_path'] as String?;
        final width = arguments['viewport_width'] as int?;
        final height = arguments['viewport_height'] as int?;
        return await _generatePdf(
          path,
          width,
          height,
          workspacePath: workspacePath,
        );

      case 'wait_for_selector':
        final selector = arguments['selector'] as String?;
        final timeout = arguments['wait_timeout'] as int? ?? 10;
        if (selector == null) {
          throw ArgumentError('selector is required for wait_for_selector');
        }
        return await _waitForSelector(selector, Duration(seconds: timeout));

      case 'wait_for_navigation':
        final timeout = arguments['wait_timeout'] as int? ?? 10;
        return await _waitForNavigation(Duration(seconds: timeout));

      case 'go_back':
        return await _goBack();

      case 'go_forward':
        return await _goForward();

      case 'reload':
        return await _reload();

      case 'get_title':
        return await _getTitle();

      case 'get_url':
        return await _getUrl();

      case 'get_cookies':
        return await _getCookies();

      case 'set_cookie':
        final name = arguments['name'] as String?;
        final value = arguments['value'] as String?;
        final url = arguments['url'] as String?;
        if (name == null || value == null) {
          throw ArgumentError('name and value are required for set_cookie');
        }
        return await _setCookie(name, value, url);

      case 'delete_cookie':
        final name = arguments['name'] as String?;
        final url = arguments['url'] as String?;
        if (name == null) {
          throw ArgumentError('name is required for delete_cookie');
        }
        return await _deleteCookie(name, url);

      case 'close':
        await _closeSession();
        return 'Browser session closed';

      default:
        throw ArgumentError('Unknown browser action: $action');
    }
  }

  /// JS expression selector di-escape via jsonEncode supaya selector
  /// berisi kutipan tidak merusak sintaks JS (dievaluasi di halaman).
  Future<String> _clickElement(String selector) async {
    final js =
        '''
      const element = document.querySelector(${jsonEncode(selector)});
      if (!element) {
        throw new Error('Element not found: ' + ${jsonEncode(selector)});
      }
      element.click();
      return 'Clicked element: ' + ${jsonEncode(selector)};
    ''';
    return await _session!.evaluate(js);
  }

  /// Teks di-escape penuh via jsonEncode (kutipan, backslash, newline).
  Future<String> _typeText(String selector, String text) async {
    final js =
        '''
      const element = document.querySelector(${jsonEncode(selector)});
      if (!element) {
        throw new Error('Element not found: ' + ${jsonEncode(selector)});
      }
      element.focus();
      element.value = ${jsonEncode(text)};
      element.dispatchEvent(new Event('input', { bubbles: true }));
      element.dispatchEvent(new Event('change', { bubbles: true }));
      return 'Typed text into element: ' + ${jsonEncode(selector)};
    ''';
    return await _session!.evaluate(js);
  }

  /// Selector `[name="..."]` dengan escape manual kutipan/backslash
  /// (selektor atribut CSS, bukan identifier — CSS.escape tidak cukup).
  static String _nameSelector(String name) {
    final escaped = name.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return '[name="$escaped"]';
  }

  /// Key/value form di-encode via jsonEncode; selector dibangun di sisi
  /// Dart. Versi lama menyisipkan `{key}`/`{value}` literal + pemanggilan
  /// querySelector multi-argumen (sintaks JS tidak valid) sehingga
  /// fill_form tidak pernah mengisi apa pun.
  static String fillFormJs(Map<String, dynamic> formData) {
    final entries = formData.entries
        .map((e) {
          final sel = _nameSelector(e.key);
          final combined = '$sel, input$sel, textarea$sel';
          return '{ sel: ${jsonEncode(combined)}, '
              'value: ${jsonEncode(e.value.toString())} }';
        })
        .join(', ');
    return '''
      const data = [ $entries ];
      let filledCount = 0;
      for (const entry of data) {
        const input = document.querySelector(entry.sel);
        if (input) {
          input.value = entry.value;
          input.dispatchEvent(new Event('input', { bubbles: true }));
          input.dispatchEvent(new Event('change', { bubbles: true }));
          filledCount++;
        }
      }
      return 'Filled ' + filledCount + ' form fields';
    ''';
  }

  Future<String> _fillForm(Map<String, dynamic> formData) async {
    return await _session!.evaluate(fillFormJs(formData));
  }

  Future<String> _submitForm(String? selector) async {
    final js = selector != null
        ? '''
          const form = document.querySelector(${jsonEncode(selector)});
          if (!form || form.tagName !== 'FORM') {
            throw new Error('Form not found: ' + ${jsonEncode(selector)});
          }
          form.submit();
          return 'Form submitted: ' + ${jsonEncode(selector)};
        '''
        : '''
          const forms = document.querySelectorAll('form');
          if (forms.length === 0) {
            throw new Error('No forms found on page');
          }
          forms[0].submit();
          return 'First form submitted';
        ''';
    return await _session!.evaluate(js);
  }

  Future<String> _extractElement(String selector) async {
    final js =
        '''
      const element = document.querySelector(${jsonEncode(selector)});
      if (!element) {
        throw new Error('Element not found: ' + ${jsonEncode(selector)});
      }
      return {
        tagName: element.tagName,
        textContent: element.textContent?.trim() || '',
        innerHTML: element.innerHTML,
        attributes: Object.fromEntries(
          Array.from(element.attributes).map(attr => [attr.name, attr.value])
        )
      };
    ''';
    return await _session!.evaluate(js);
  }

  Future<String> _extractElements(String selector) async {
    final js =
        '''
      const elements = document.querySelectorAll(${jsonEncode(selector)});
      return Array.from(elements).map((el, index) => ({
        index: index,
        tagName: el.tagName,
        textContent: el.textContent?.trim() || '',
        innerHTML: el.innerHTML.substring(0, 200) + (el.innerHTML.length > 200 ? '...' : ''),
      }));
    ''';
    return await _session!.evaluate(js);
  }

  /// Resolve path output eksplisit ke dalam workspace (fail-closed).
  /// Melempar [ArgumentError] bila workspace tidak ada atau path di luar
  /// root — dipanggil ulang di titik tulis sebagai lapis kedua setelah
  /// validasi awal di execute().
  static File _resolveOutputPath(String path, String? workspacePath) {
    final ws = workspacePath?.trim() ?? '';
    if (ws.isEmpty) {
      throw ArgumentError('workspacePath wajib untuk path output eksplisit');
    }
    final resolved = PathSafety.resolveInRoot(ws, path);
    if (resolved == null) {
      throw ArgumentError('path output di luar workspace (fail-closed)');
    }
    return File(resolved);
  }

  Future<String> _takeScreenshot(
    String? path,
    int? width,
    int? height, {
    String? workspacePath,
  }) async {
    // Set viewport size if specified
    if (width != null && height != null) {
      await _session!.send('Emulation.setDeviceMetricsOverride', {
        'width': width,
        'height': height,
        'deviceScaleFactor': 1.0,
        'mobile': false,
      }, sessionId: _session!.sessionId);
    }

    // Capture screenshot
    final result = await _session!.send('Page.captureScreenshot', {
      'format': 'png',
      'quality': 90,
    }, sessionId: _session!.sessionId);

    final data = result['result']?['data'] as String?;
    if (data == null) {
      throw StateError('Failed to capture screenshot');
    }

    // Decode base64 and save if path is specified (resolve fail-closed ke
    // dalam workspace; validasi awal sudah dilakukan di execute()).
    final bytes = base64.decode(data);
    if (path != null) {
      final resolved = _resolveOutputPath(path, workspacePath);
      await resolved.create(recursive: true);
      await resolved.writeAsBytes(bytes);
      return 'Screenshot saved to $path (${bytes.length} bytes)';
    }

    // Tanpa path eksplisit: simpan sebagai artifact default di workspace
    // (.tiko/browser/) agar muncul otomatis di daftar artifact GUI.
    final ws = workspacePath?.trim() ?? '';
    if (ws.isNotEmpty) {
      final rel =
          '.tiko/browser/screenshot-${DateTime.now().millisecondsSinceEpoch}.png';
      final file = File('$ws/$rel');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      return 'Screenshot artifact: $rel (${bytes.length} bytes)';
    }

    // Return base64 encoded data
    return 'data:image/png;base64,$data';
  }

  Future<String> _recordScreencast({
    required String? workspacePath,
    required int durationMs,
  }) async {
    final ws = workspacePath?.trim() ?? '';
    if (ws.isEmpty) {
      throw ArgumentError('workspace wajib untuk rekaman browser');
    }
    final summary = await _session!.recordScreencast(
      workspace: ws,
      durationMs: durationMs,
    );
    return jsonEncode(summary);
  }

  Future<String> _generatePdf(
    String? path,
    int? width,
    int? height, {
    String? workspacePath,
  }) async {
    // Set viewport size if specified
    if (width != null && height != null) {
      await _session!.send('Emulation.setDeviceMetricsOverride', {
        'width': width,
        'height': height,
        'deviceScaleFactor': 1.0,
        'mobile': false,
      }, sessionId: _session!.sessionId);
    }

    // Generate PDF
    final result = await _session!.send('Page.printToPDF', {
      'landscape': false,
      'displayHeaderFooter': false,
      'printBackground': true,
      'preferCSSPageSize': true,
    }, sessionId: _session!.sessionId);

    final data = result['result']?['data'] as String?;
    if (data == null) {
      throw StateError('Failed to generate PDF');
    }

    // Decode base64 and save if path is specified (resolve fail-closed ke
    // dalam workspace; validasi awal sudah dilakukan di execute()).
    final bytes = base64.decode(data);
    if (path != null) {
      final resolved = _resolveOutputPath(path, workspacePath);
      await resolved.create(recursive: true);
      await resolved.writeAsBytes(bytes);
      return 'PDF saved to $path (${bytes.length} bytes)';
    }

    // Return base64 encoded data
    return 'data:application/pdf;base64,$data';
  }

  Future<String> _waitForSelector(String selector, Duration timeout) async {
    final start = DateTime.now();

    while (DateTime.now().difference(start) < timeout) {
      try {
        final js =
            '''
          const element = document.querySelector(${jsonEncode(selector)});
          return element ? 'found' : 'not found';
        ''';
        final result = await _session!.evaluate(js);
        if (result.contains('found')) {
          return 'Element $selector found';
        }
      } catch (e) {
        // best-effort: elemen belum ada, dicoba lagi pada tick berikutnya
      }

      await Future.delayed(const Duration(milliseconds: 500));
    }

    throw TimeoutException('Timed out waiting for selector: $selector');
  }

  Future<String> _waitForNavigation(Duration timeout) async {
    final start = DateTime.now();
    final initialUrl = await _getUrl();

    while (DateTime.now().difference(start) < timeout) {
      final currentUrl = await _getUrl();
      if (currentUrl != initialUrl) {
        return 'Navigated to $currentUrl';
      }

      await Future.delayed(const Duration(milliseconds: 500));
    }

    throw TimeoutException('Timed out waiting for navigation');
  }

  Future<String> _goBack() async {
    await _session!.send('Page.navigateToHistoryEntry', {
      'delta': -1,
    }, sessionId: _session!.sessionId);
    return 'Navigated back in history';
  }

  Future<String> _goForward() async {
    await _session!.send('Page.navigateToHistoryEntry', {
      'delta': 1,
    }, sessionId: _session!.sessionId);
    return 'Navigated forward in history';
  }

  Future<String> _reload() async {
    await _session!.send('Page.reload', {
      'ignoreCache': true,
    }, sessionId: _session!.sessionId);
    return 'Page reloaded';
  }

  Future<String> _getTitle() async {
    return await _session!.evaluate('document.title');
  }

  Future<String> _getUrl() async {
    return await _session!.evaluate('window.location.href');
  }

  Future<String> _getCookies() async {
    final result = await _session!.send(
      'Network.getCookies',
      {},
      sessionId: _session!.sessionId,
    );

    final cookies = result['result']?['cookies'] as List<dynamic>? ?? [];
    return jsonEncode({
      'cookies': cookies
          .map(
            (c) => {
              'name': c['name'],
              'value': c['value'],
              'domain': c['domain'],
              'path': c['path'],
              'expires': c['expires'],
              'secure': c['secure'],
              'httpOnly': c['httpOnly'],
            },
          )
          .toList(),
    });
  }

  Future<String> _setCookie(String name, String value, String? url) async {
    await _session!.send('Network.setCookie', {
      'name': name,
      'value': value,
      if (url != null) 'url': url,
    }, sessionId: _session!.sessionId);
    return 'Cookie set: $name=$value';
  }

  Future<String> _deleteCookie(String name, String? url) async {
    await _session!.send('Network.deleteCookies', {
      'name': name,
      if (url != null) 'url': url,
    }, sessionId: _session!.sessionId);
    return 'Cookie deleted: $name';
  }

  Future<void> _closeSession() async {
    if (_session != null) {
      await _session!.close();
      _session = null;
      _isInitialized = false;
    }
  }

  Future<void> close() async {
    await _closeSession();
  }
}

/// Browser tool factory for creating browser instances with different configurations.
class BrowserToolFactory {
  BrowserToolFactory({
    this.sandbox,
    this.chromePath,
    this.headless = true,
    this.timeout = const Duration(seconds: 30),
    this.maxResultBytes = 64 * 1024,
    this.allowPrivateUrls = false,
  });

  final SandboxRunner? sandbox;
  final String? chromePath;
  final bool headless;
  final Duration timeout;
  final int maxResultBytes;
  final bool allowPrivateUrls;

  /// Creates a new browser tool instance.
  BrowserTool create() {
    return BrowserTool(
      sandbox: sandbox,
      chromePath: chromePath,
      headless: headless,
      timeout: timeout,
      maxResultBytes: maxResultBytes,
      allowPrivateUrls: allowPrivateUrls,
    );
  }
}
