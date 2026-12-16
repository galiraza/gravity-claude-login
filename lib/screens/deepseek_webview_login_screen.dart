import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

class DeepSeekWebViewResult {
  final String userToken;
  final String? email;
  final String? cookies;

  const DeepSeekWebViewResult({
    required this.userToken,
    this.email,
    this.cookies,
  });
}

/// In-app WebView login for DeepSeek (https://chat.deepseek.com/)
/// Supports "Continue with Google" / Email login, then extracts `userToken`
/// and account email from localStorage / DOM.
class DeepSeekWebViewLoginScreen extends StatefulWidget {
  final bool clearSessionOnStart;

  const DeepSeekWebViewLoginScreen({
    super.key,
    this.clearSessionOnStart = false,
  });

  @override
  State<DeepSeekWebViewLoginScreen> createState() =>
      _DeepSeekWebViewLoginScreenState();
}

class _DeepSeekWebViewLoginScreenState
    extends State<DeepSeekWebViewLoginScreen> {
  static const String _targetUrl = 'https://chat.deepseek.com/';
  static const String _chromeUserAgent =
      'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const MethodChannel _cookieChannel =
      MethodChannel('com.example.gravity_login/webview_cookies');

  late final WebViewController _controller;
  Timer? _scanTimer;

  bool _isLoading = true;
  String _currentUrl = _targetUrl;
  String? _detectedToken;
  String? _detectedEmail;
  String? _detectedCookies;
  bool _hasReturned = false;
  bool _sessionCleared = false;

  @override
  void initState() {
    super.initState();
    _sessionCleared = !widget.clearSessionOnStart;
    _initWebView();
  }

  Future<void> _initWebView() async {
    if (widget.clearSessionOnStart) {
      await WebViewCookieManager().clearCookies();
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_chromeUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) => NavigationDecision.navigate,
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _currentUrl = url;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() {
              _isLoading = false;
              _currentUrl = url;
            });
            if (widget.clearSessionOnStart &&
                !_sessionCleared &&
                url.contains('chat.deepseek.com')) {
              _sessionCleared = true;
              try {
                await _controller.runJavaScript(
                    'localStorage.clear(); sessionStorage.clear();');
                await _controller.reload();
              } catch (_) {}
              return;
            }
            _extractDeepSeekSession();
          },
          onUrlChange: (change) {
            final url = change.url;
            if (url != null && mounted) {
              setState(() => _currentUrl = url);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_targetUrl));

    _scanTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted &&
          _sessionCleared &&
          !_hasReturned &&
          _currentUrl.contains('chat.deepseek.com')) {
        _extractDeepSeekSession();
      }
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    super.dispose();
  }

  Future<void> _extractDeepSeekSession() async {
    if (!_sessionCleared) return;
    try {
      const js = r'''
        (function() {
          var path = (window.location.pathname || '').toLowerCase();
          if (path.indexOf('sign_in') !== -1 || path.indexOf('login') !== -1) {
            return JSON.stringify({ token: null, email: null });
          }

          var rawToken = localStorage.getItem('userToken');
          var token = null;
          if (rawToken) {
            var trimmed = rawToken.trim();
            if (trimmed.startsWith('{')) {
              try {
                var parsed = JSON.parse(trimmed);
                var val = parsed.value || parsed.token || parsed.userToken || null;
                if (typeof val === 'string' && val.trim().length >= 20) {
                  token = val.trim();
                }
              } catch (e) {}
            } else {
              var cleaned = trimmed.replace(/^"|"$/g, '').trim();
              if (cleaned !== 'null' && cleaned !== 'undefined' && cleaned.length >= 20) {
                token = cleaned;
              }
            }
          }

          var email = null;
          if (token) {
            for (var i = 0; i < localStorage.length; i++) {
              var k = localStorage.key(i);
              var v = localStorage.getItem(k) || '';
              var m = v.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/);
              if (m) { email = m[0]; break; }
            }
            if (!email && document.body) {
              var mBody = document.body.innerText.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/);
              if (mBody) email = mBody[0];
            }
          }

          return JSON.stringify({ token: token, email: email });
        })();
      ''';

      final rawResult = await _controller.runJavaScriptReturningResult(js);
      String jsonStr = rawResult.toString().trim();
      if (jsonStr.startsWith('"') && jsonStr.endsWith('"')) {
        jsonStr = jsonDecode(jsonStr) as String;
      }
      final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
      final token = parsed['token'] as String?;
      final email = parsed['email'] as String?;

      String cookies = '';
      try {
        cookies = await _cookieChannel.invokeMethod<String>(
              'getCookies',
              {'url': 'https://chat.deepseek.com'},
            ) ??
            '';
      } catch (_) {}

      if (mounted) {
        setState(() {
          if (email != null && email.isNotEmpty) _detectedEmail = email;
          if (cookies.isNotEmpty) _detectedCookies = cookies;
          if (token != null && token.length >= 20) {
            _detectedToken = token;
          }
        });
      }
    } catch (_) {
      // Ignore JS evaluation errors during page navigation
    }
  }

  void _confirmAndReturn() {
    if (_detectedToken == null || _hasReturned) return;
    _hasReturned = true;
    Navigator.pop(
      context,
      DeepSeekWebViewResult(
        userToken: _detectedToken!,
        email: _detectedEmail,
        cookies: _detectedCookies,
      ),
    );
  }

  Future<void> _switchAccount() async {
    await WebViewCookieManager().clearCookies();
    try {
      await _controller.runJavaScript('localStorage.clear(); sessionStorage.clear();');
    } catch (_) {}
    setState(() {
      _detectedToken = null;
      _detectedEmail = null;
      _isLoading = true;
    });
    await _controller.loadRequest(Uri.parse(_targetUrl));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session cleared. Sign in with another DeepSeek account.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isReady = _detectedToken != null && _detectedToken!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Continue with DeepSeek', style: TextStyle(fontSize: 15)),
            Text(
              'Sign in on chat.deepseek.com to extract userToken',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Switch / New DeepSeek Account',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: _switchAccount,
          ),
          IconButton(
            tooltip: 'Extract Token Now',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _extractDeepSeekSession,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: WebViewWidget(controller: _controller),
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
                    color: isReady ? Colors.green : const Color(0xFF4D6BFE),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isReady
                              ? 'DeepSeek Token Extracted!'
                              : 'Sign in with Google or Email on DeepSeek...',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isReady ? Colors.green : null,
                          ),
                        ),
                        Text(
                          isReady
                              ? '${_detectedEmail ?? 'DeepSeek Account'} • ${_detectedToken!.substring(0, 12)}...'
                              : 'After login, userToken will be extracted automatically.',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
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
                      backgroundColor: const Color(0xFF4D6BFE),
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
