import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

class GeminiWebViewResult {
  final String token; // SNlM0e ('at' token) or API key
  final String? email;
  final String? cookies;
  final String? bl;
  final String? fsid;

  const GeminiWebViewResult({
    required this.token,
    this.email,
    this.cookies,
    this.bl,
    this.fsid,
  });
}

/// In-app WebView login for Gemini Web (https://gemini.google.com/app)
/// Lets user "Continue with Google", then extracts SNlM0e, build label, f.sid,
/// email, and full HttpOnly Google cookies via Android CookieManager.
class GeminiWebViewLoginScreen extends StatefulWidget {
  final bool clearSessionOnStart;

  const GeminiWebViewLoginScreen({
    super.key,
    this.clearSessionOnStart = false,
  });

  @override
  State<GeminiWebViewLoginScreen> createState() =>
      _GeminiWebViewLoginScreenState();
}

class _GeminiWebViewLoginScreenState extends State<GeminiWebViewLoginScreen> {
  static const String _targetUrl = 'https://gemini.google.com/app';
  static const String _chromeUserAgent =
      'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const MethodChannel _cookieChannel =
      MethodChannel('com.example.gravity_login/webview_cookies');

  late final WebViewController _controller;
  Timer? _scanTimer;

  bool _isLoading = true;
  String _currentUrl = _targetUrl;
  String? _detectedToken; // SNlM0e
  String? _detectedEmail;
  String? _detectedCookies;
  String? _detectedBl;
  String? _detectedFsid;
  bool _hasReturned = false;

  @override
  void initState() {
    super.initState();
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
          onPageFinished: (url) {
            if (!mounted) return;
            setState(() {
              _isLoading = false;
              _currentUrl = url;
            });
            _extractGeminiSession();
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
          !_hasReturned &&
          _currentUrl.contains('gemini.google.com')) {
        _extractGeminiSession();
      }
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    super.dispose();
  }

  Future<void> _extractGeminiSession() async {
    try {
      const js = r'''
        (function() {
          var wiz = window.WIZ_global_data || {};
          var html = document.documentElement ? document.documentElement.innerHTML : '';

          var snlm0e = wiz.SNlM0e || null;
          if (!snlm0e) {
            var m = html.match(/"SNlM0e":"([^"]+)"/);
            if (m) snlm0e = m[1];
          }

          var bl = wiz.cfb2h || null;
          if (!bl) {
            var mBl = html.match(/"cfb2h":"([^"]+)"/);
            if (mBl) bl = mBl[1];
          }

          var fsid = wiz.FdrFJe ? String(wiz.FdrFJe) : null;
          if (!fsid) {
            var mFs = html.match(/"FdrFJe":"([^"]+)"/);
            if (mFs) fsid = mFs[1];
          }

          var email = wiz.oPEP7c || null;
          if (!email) {
            var ariaEls = document.querySelectorAll('[aria-label*="@"]');
            for (var i = 0; i < ariaEls.length; i++) {
              var mEm = ariaEls[i].getAttribute('aria-label').match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/);
              if (mEm) { email = mEm[0]; break; }
            }
          }

          return JSON.stringify({
            snlm0e: snlm0e,
            bl: bl,
            fsid: fsid,
            email: email
          });
        })();
      ''';

      final rawResult = await _controller.runJavaScriptReturningResult(js);
      String jsonStr = rawResult.toString().trim();
      if (jsonStr.startsWith('"') && jsonStr.endsWith('"')) {
        jsonStr = jsonDecode(jsonStr) as String;
      }
      final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
      final snlm0e = parsed['snlm0e'] as String?;
      final bl = parsed['bl'] as String?;
      final fsid = parsed['fsid'] as String?;
      final email = parsed['email'] as String?;

      // Read full HttpOnly cookies from Android CookieManager
      String cookies = '';
      try {
        cookies = await _cookieChannel.invokeMethod<String>(
              'getCookies',
              {'url': 'https://gemini.google.com'},
            ) ??
            '';
      } catch (_) {}

      if (mounted) {
        setState(() {
          if (email != null && email.isNotEmpty) _detectedEmail = email;
          if (bl != null && bl.isNotEmpty) _detectedBl = bl;
          if (fsid != null && fsid.isNotEmpty) _detectedFsid = fsid;
          if (cookies.isNotEmpty) _detectedCookies = cookies;
          if (snlm0e != null && snlm0e.isNotEmpty) {
            _detectedToken = snlm0e;
          }
        });
      }
    } catch (_) {
      // Ignore JS evaluation errors while page is navigating
    }
  }

  void _confirmAndReturn() {
    if (_detectedToken == null || _hasReturned) return;
    _hasReturned = true;
    Navigator.pop(
      context,
      GeminiWebViewResult(
        token: _detectedToken!,
        email: _detectedEmail,
        cookies: _detectedCookies,
        bl: _detectedBl,
        fsid: _detectedFsid,
      ),
    );
  }

  Future<void> _switchGoogleAccount() async {
    await WebViewCookieManager().clearCookies();
    setState(() {
      _detectedToken = null;
      _detectedEmail = null;
      _detectedCookies = null;
      _detectedBl = null;
      _detectedFsid = null;
      _isLoading = true;
    });
    await _controller.loadRequest(Uri.parse(_targetUrl));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session cleared. Sign in with another Google account.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isReady = _detectedToken != null &&
        _detectedCookies != null &&
        _detectedCookies!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Continue with Google (Gemini)', style: TextStyle(fontSize: 15)),
            Text(
              'Sign in to gemini.google.com to extract session',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Switch / New Google Account',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: _switchGoogleAccount,
          ),
          IconButton(
            tooltip: 'Extract Session Now',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _extractGeminiSession,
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
                    color: isReady ? Colors.green : const Color(0xFF1A73E8),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isReady
                              ? 'Gemini Session Extracted!'
                              : 'Sign in with Google on Gemini...',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isReady ? Colors.green : null,
                          ),
                        ),
                        Text(
                          isReady
                              ? '${_detectedEmail ?? 'Google Account'} • SNlM0e & Cookies ready'
                              : 'Tap "Sign in" / "Continue with Google" to auto-extract.',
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
                      backgroundColor: const Color(0xFF1A73E8),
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
