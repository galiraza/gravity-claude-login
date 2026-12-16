import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

class MetaAiWebViewResult {
  final String cookies;
  final String? lsd;
  final String? fbDtsg;
  final String? email;

  const MetaAiWebViewResult({
    required this.cookies,
    this.lsd,
    this.fbDtsg,
    this.email,
  });
}

/// In-app WebView login for Meta AI (https://www.meta.ai/).
/// Clears old session if requested, lets user log in with Facebook/Instagram/Meta/Google,
/// and extracts authenticated session cookies (`abra_sess` / `c_user` / `ecto_1_sess`) + `lsd` / `fb_dtsg`.
class MetaAiWebViewLoginScreen extends StatefulWidget {
  final bool clearSessionOnStart;

  const MetaAiWebViewLoginScreen({
    super.key,
    this.clearSessionOnStart = false,
  });

  @override
  State<MetaAiWebViewLoginScreen> createState() =>
      _MetaAiWebViewLoginScreenState();
}

class _MetaAiWebViewLoginScreenState extends State<MetaAiWebViewLoginScreen> {
  static const String _targetUrl = 'https://www.meta.ai/';
  static const String _chromeUserAgent =
      'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const MethodChannel _cookieChannel =
      MethodChannel('com.example.gravity_login/webview_cookies');

  WebViewController? _controller;
  Timer? _scanTimer;

  bool _isLoading = true;
  bool _sessionCleared = false;
  String _currentUrl = _targetUrl;
  String? _detectedCookies;
  String? _detectedLsd;
  String? _detectedFbDtsg;
  String? _detectedEmail;
  bool _hasReturned = false;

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

    final controller = WebViewController()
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
                url.contains('meta.ai')) {
              _sessionCleared = true;
              try {
                await _controller?.runJavaScript(
                    'localStorage.clear(); sessionStorage.clear();');
                await _controller?.reload();
              } catch (_) {}
              return;
            }
            _extractMetaAiSession();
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

    if (mounted) {
      setState(() => _controller = controller);
    }

    _scanTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted &&
          _sessionCleared &&
          !_hasReturned &&
          _currentUrl.contains('meta.ai')) {
        _extractMetaAiSession();
      }
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    super.dispose();
  }

  Future<void> _extractMetaAiSession() async {
    if (!_sessionCleared || _controller == null) return;
    try {
      String cookies = '';
      try {
        cookies = await _cookieChannel.invokeMethod<String>(
              'getCookies',
              {'url': 'https://www.meta.ai'},
            ) ??
            '';
      } catch (_) {}

      // Only accept cookies when an actual authenticated Meta AI session cookie exists
      final hasAuthCookie = cookies.contains('abra_sess=') ||
          cookies.contains('ecto_1_sess=') ||
          cookies.contains('c_user=') ||
          cookies.contains('xs=');

      if (!hasAuthCookie) return;

      const js = r'''
        (function() {
          var html = document.documentElement ? document.documentElement.innerHTML : '';
          var lsd = null;
          var mLsd = html.match(/"LSD",\[\],\{"token":"([^"]+)"\}/) || html.match(/name="lsd"\s+value="([^"]+)"/);
          if (mLsd) lsd = mLsd[1];

          var fbDtsg = null;
          var mDtsg = html.match(/"DTSGInitialData",\[\],\{"token":"([^"]+)"\}/) || html.match(/"fb_dtsg":"([^"]+)"/);
          if (mDtsg) fbDtsg = mDtsg[1];

          var email = null;
          if (document.body) {
            var mEm = document.body.innerText.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/);
            if (mEm) email = mEm[0];
          }
          return JSON.stringify({ lsd: lsd, fbDtsg: fbDtsg, email: email });
        })();
      ''';

      String? lsd;
      String? fbDtsg;
      String? email;
      try {
        final rawResult = await _controller!.runJavaScriptReturningResult(js);
        String jsonStr = rawResult.toString().trim();
        if (jsonStr.startsWith('"') && jsonStr.endsWith('"')) {
          jsonStr = jsonDecode(jsonStr) as String;
        }
        final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
        lsd = parsed['lsd'] as String?;
        fbDtsg = parsed['fbDtsg'] as String?;
        email = parsed['email'] as String?;
      } catch (_) {}

      if (mounted) {
        setState(() {
          _detectedCookies = cookies;
          if (lsd != null && lsd.isNotEmpty) _detectedLsd = lsd;
          if (fbDtsg != null && fbDtsg.isNotEmpty) _detectedFbDtsg = fbDtsg;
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
      MetaAiWebViewResult(
        cookies: _detectedCookies!,
        lsd: _detectedLsd,
        fbDtsg: _detectedFbDtsg,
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
      _detectedLsd = null;
      _detectedFbDtsg = null;
      _detectedEmail = null;
      _isLoading = true;
    });
    await _controller?.loadRequest(Uri.parse(_targetUrl));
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
            Text('Continue with Meta AI', style: TextStyle(fontSize: 15)),
            Text(
              'Sign in on meta.ai to extract session',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Switch / New Meta Account',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: _switchAccount,
          ),
          IconButton(
            tooltip: 'Extract Session Now',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _extractMetaAiSession,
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
                    color: isReady ? Colors.green : const Color(0xFF0081FB),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isReady
                              ? 'Meta AI Session Extracted!'
                              : 'Sign in on Meta AI...',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isReady ? Colors.green : null,
                          ),
                        ),
                        Text(
                          isReady
                              ? '${_detectedEmail ?? 'Meta AI Account'} • Session cookies ready'
                              : 'Log in with Facebook, Instagram, or Meta account.',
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
                      backgroundColor: const Color(0xFF0081FB),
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
