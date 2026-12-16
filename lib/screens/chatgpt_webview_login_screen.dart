import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/credentials.dart';
import '../services/chatgpt_oauth_service.dart';

/// In-app WebView OAuth + PKCE login for ChatGPT (https://auth.openai.com).
/// Automatically intercepts `http://localhost/callback?code=...&state=...`
/// and exchanges it for access + refresh tokens without manual copy-paste.
class ChatGptWebViewLoginScreen extends StatefulWidget {
  final ChatGptOAuthService oauthService;
  final bool clearSessionOnStart;

  const ChatGptWebViewLoginScreen({
    super.key,
    required this.oauthService,
    this.clearSessionOnStart = false,
  });

  @override
  State<ChatGptWebViewLoginScreen> createState() =>
      _ChatGptWebViewLoginScreenState();
}

class _ChatGptWebViewLoginScreenState extends State<ChatGptWebViewLoginScreen> {
  static const String _chromeUserAgent =
      'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  WebViewController? _controller;
  bool _isLoading = true;
  bool _isExchanging = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initWebView();
  }

  Future<void> _initWebView() async {
    if (widget.clearSessionOnStart) {
      await WebViewCookieManager().clearCookies();
    }

    final authUrl = await widget.oauthService.startAuthorization();

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_chromeUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = request.url;
            if (url.startsWith('http://localhost') &&
                url.contains('code=')) {
              _handleCallback(url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(authUrl));

    if (mounted) {
      setState(() => _controller = controller);
    }
  }

  Future<void> _handleCallback(String callbackUrl) async {
    if (_isExchanging) return;
    setState(() {
      _isExchanging = true;
      _error = null;
    });
    try {
      final creds = await widget.oauthService.exchangeCode(callbackUrl);
      if (mounted) {
        Navigator.pop<ChatGptCredentials>(context, creds);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isExchanging = false;
          _error = 'Token exchange failed: $e';
        });
      }
    }
  }

  Future<void> _switchAccount() async {
    await WebViewCookieManager().clearCookies();
    final authUrl = await widget.oauthService.startAuthorization();
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    await _controller?.loadRequest(Uri.parse(authUrl));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Continue with ChatGPT', style: TextStyle(fontSize: 15)),
            Text(
              'Sign in with Google or OpenAI to auto-connect',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Switch / New ChatGPT Account',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: _switchAccount,
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (_isLoading) const LinearProgressIndicator(minHeight: 2),
              if (_error != null)
                Container(
                  width: double.infinity,
                  color: Colors.red.withValues(alpha: 0.12),
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
              Expanded(
                child: _controller == null
                    ? const Center(child: CircularProgressIndicator())
                    : WebViewWidget(controller: _controller!),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.scaffoldBackgroundColor,
                  border: Border(top: BorderSide(color: theme.dividerColor)),
                ),
                child: const SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline,
                          size: 18, color: Color(0xFF10A37F)),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Official OpenAI OAuth + PKCE. Callback will be captured automatically after sign-in.',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_isExchanging)
            Container(
              color: Colors.black54,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Exchanging OAuth token...'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
