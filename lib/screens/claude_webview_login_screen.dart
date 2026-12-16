import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

class ClaudeWebViewResult {
  final String cookies;
  final String? orgId;
  final String? email;

  const ClaudeWebViewResult({
    required this.cookies,
    this.orgId,
    this.email,
  });
}

/// In-app WebView login for Claude Web (https://claude.ai/new).
/// Lets user log in with Google or Email, then extracts `sessionKey` cookies,
/// `orgId`, and email without touching Claude Code OAuth.
class ClaudeWebViewLoginScreen extends StatefulWidget {
  final bool clearSessionOnStart;

  const ClaudeWebViewLoginScreen({
    super.key,
    this.clearSessionOnStart = false,
  });

  @override
  State<ClaudeWebViewLoginScreen> createState() =>
      _ClaudeWebViewLoginScreenState();
}

class _ClaudeWebViewLoginScreenState extends State<ClaudeWebViewLoginScreen> {
  static const String _targetUrl = 'https://claude.ai/login';
  static const MethodChannel _cookieChannel =
      MethodChannel('com.example.gravity_login/webview_cookies');

  WebViewController? _controller;
  Timer? _scanTimer;

  bool _isLoading = true;
  String _currentUrl = _targetUrl;
  String? _detectedCookies;
  String? _detectedEmail;
  bool _hasReturned = false;

  @override
  void initState() {
    super.initState();
    _initWebView();
  }

  Future<void> _initWebView() async {
    final cookieManager = WebViewCookieManager();
    if (widget.clearSessionOnStart) {
      await cookieManager.clearCookies();
    }

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) => NavigationDecision.navigate,
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _currentUrl = url;
            });
            if (url == 'about:blank') {
              _controller?.loadRequest(Uri.parse(_targetUrl));
            }
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() {
              _isLoading = false;
              _currentUrl = url;
            });
            if (url.contains('accounts.google.com/gsi/')) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  duration: Duration(seconds: 6),
                  content: Text(
                    'Google GSI popup is blocked in WebView. Tap Refresh/Back and use "Continue with email" on claude.ai, or tap Key icon to paste sessionKey.',
                  ),
                ),
              );
            }
            _extractClaudeWebSession();
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null && mounted) {
              setState(() => _currentUrl = url);
              if (url == 'about:blank') {
                _controller?.loadRequest(Uri.parse(_targetUrl));
              } else {
                _extractClaudeWebSession();
              }
            }
          },
        ),
      );

    if (controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      await androidController.setMediaPlaybackRequiresUserGesture(false);
      // Match Sec-CH-UA and User-Agent by only stripping "; wv" from the real device UA
      final realUa = await controller.getUserAgent() ?? '';
      if (realUa.contains('; wv)')) {
        await controller.setUserAgent(realUa.replaceAll('; wv)', ')'));
      }
      if (cookieManager.platform is AndroidWebViewCookieManager) {
        await (cookieManager.platform as AndroidWebViewCookieManager)
            .setAcceptThirdPartyCookies(androidController, true);
      }
    }

    await controller.loadRequest(Uri.parse(_targetUrl));

    if (mounted) {
      setState(() => _controller = controller);
    }

    _scanTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted && !_hasReturned) {
        _extractClaudeWebSession();
      }
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    super.dispose();
  }

  Future<void> _extractClaudeWebSession() async {
    if (_controller == null) return;
    try {
      String cookies = '';
      try {
        cookies = await _cookieChannel.invokeMethod<String>(
              'getCookies',
              {'url': 'https://claude.ai'},
            ) ??
            '';
      } catch (_) {}

      // Only accept when actual Claude sessionKey cookie is present
      if (!cookies.contains('sessionKey=')) return;

      String? email;
      try {
        final rawEmail = await _controller!.runJavaScriptReturningResult(
          '(function(){ var m = (document.body ? document.body.innerText : "").match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/); return m ? m[0] : ""; })()',
        );
        final cleaned = rawEmail.toString().replaceAll('"', '').trim();
        if (cleaned.contains('@')) email = cleaned;
      } catch (_) {}

      if (mounted) {
        setState(() {
          _detectedCookies = cookies;
          if (email != null && email.isNotEmpty) _detectedEmail = email;
        });
      }
    } catch (_) {}
  }

  void _confirmAndReturn() {
    if (_detectedCookies == null || _hasReturned) return;
    _hasReturned = true;
    Navigator.pop(
      context,
      ClaudeWebViewResult(
        cookies: _detectedCookies!,
        email: _detectedEmail,
      ),
    );
  }

  Future<void> _switchAccount() async {
    await WebViewCookieManager().clearCookies();
    try {
      await _controller?.runJavaScript(
          'localStorage.clear(); sessionStorage.clear();');
    } catch (_) {}
    setState(() {
      _detectedCookies = null;
      _detectedEmail = null;
      _isLoading = true;
    });
    await _controller?.loadRequest(Uri.parse(_targetUrl));
  }

  Future<void> _pasteSessionKeyDialog() async {
    final ctrl = TextEditingController();
    final emailCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste Claude sessionKey'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'From Laptop Chrome DevTools (Application → Cookies → claude.ai → sessionKey), paste sk-ant-sid01-... below:',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: emailCtrl,
              decoration: const InputDecoration(
                labelText: 'Account Email (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              decoration: InputDecoration(
                labelText: 'sessionKey (sk-ant-sid01-...)',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.content_paste),
                  onPressed: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    if (data?.text != null) ctrl.text = data!.text!.trim();
                  },
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              var val = ctrl.text.trim();
              if (val.isEmpty) return;
              if (!val.contains('sessionKey=')) {
                val = 'sessionKey=$val';
              }
              Navigator.pop(ctx);
              _hasReturned = true;
              Navigator.pop(
                context,
                ClaudeWebViewResult(
                  cookies: val,
                  email: emailCtrl.text.trim().isEmpty
                      ? null
                      : emailCtrl.text.trim(),
                ),
              );
            },
            child: const Text('Use Key'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    emailCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isReady = _detectedCookies != null && _detectedCookies!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Continue with Claude Web', style: TextStyle(fontSize: 15)),
            Text(
              'Sign in on claude.ai/new to extract session',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Paste sessionKey',
            icon: const Icon(Icons.key_rounded),
            onPressed: _pasteSessionKeyDialog,
          ),
          IconButton(
            tooltip: 'Back to claude.ai/login',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _controller?.loadRequest(Uri.parse(_targetUrl)),
          ),
          IconButton(
            tooltip: 'Switch / New Claude Account',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: _switchAccount,
          ),
          IconButton(
            tooltip: 'Extract Session Now',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _extractClaudeWebSession,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _controller == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget(controller: _controller!),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Icon(
                    isReady
                        ? Icons.check_circle
                        : Icons.hourglass_bottom_rounded,
                    color: isReady ? Colors.green : const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isReady
                              ? 'Claude Web Session Extracted!'
                              : 'Sign in on claude.ai...',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isReady ? Colors.green : null,
                          ),
                        ),
                        Text(
                          isReady
                              ? '${_detectedEmail ?? 'Claude Web Account'} • sessionKey ready'
                              : _currentUrl,
                          style:
                              const TextStyle(fontSize: 11, color: Colors.grey),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: isReady ? _confirmAndReturn : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFB45309),
                    ),
                    child: const Text('Use Account'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
