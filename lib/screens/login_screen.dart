import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/credentials.dart';
import '../services/claude_oauth_service.dart';
import '../services/chatgpt_oauth_service.dart';
import '../services/gemini_oauth_service.dart';
import '../services/deepseek_oauth_service.dart';
import '../services/metaai_oauth_service.dart';
import '../services/claude_web_oauth_service.dart';
import 'gemini_webview_login_screen.dart';
import 'deepseek_webview_login_screen.dart';
import 'chatgpt_webview_login_screen.dart';
import 'metaai_webview_login_screen.dart';
import 'claude_webview_login_screen.dart';

class LoginScreen extends StatefulWidget {
  final ClaudeOAuthService oauthService;
  final ChatGptOAuthService? chatGptOAuthService;
  final GeminiOAuthService? geminiOAuthService;
  final DeepSeekOAuthService? deepSeekOAuthService;
  final MetaAiOAuthService? metaAiOAuthService;
  final ClaudeWebOAuthService? claudeWebOAuthService;
  final VoidCallback onLoginSuccess;

  const LoginScreen({
    super.key,
    required this.oauthService,
    this.chatGptOAuthService,
    this.geminiOAuthService,
    this.deepSeekOAuthService,
    this.metaAiOAuthService,
    this.claudeWebOAuthService,
    required this.onLoginSuccess,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum LoginProvider { claude, claudeWeb, chatgpt, gemini, deepseek, metaai }

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _pasteController = TextEditingController();
  final TextEditingController _geminiEmailController = TextEditingController();
  final TextEditingController _geminiKeyController = TextEditingController();
  final TextEditingController _deepSeekEmailController =
      TextEditingController();
  final TextEditingController _deepSeekTokenController =
      TextEditingController();
  late ChatGptOAuthService _chatGptOAuth;
  late GeminiOAuthService _geminiOAuth;
  late DeepSeekOAuthService _deepSeekOAuth;
  late MetaAiOAuthService _metaAiOAuth;
  late ClaudeWebOAuthService _claudeWebOAuth;
  LoginProvider _provider = LoginProvider.gemini;

  bool _isLoading = false;
  String? _authUrl;
  PendingOAuthState? _pendingState;
  Timer? _timer;
  int _remainingSeconds = 600;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _chatGptOAuth = widget.chatGptOAuthService ?? ChatGptOAuthService();
    _geminiOAuth = widget.geminiOAuthService ?? GeminiOAuthService();
    _deepSeekOAuth = widget.deepSeekOAuthService ?? DeepSeekOAuthService();
    _metaAiOAuth = widget.metaAiOAuthService ?? MetaAiOAuthService();
    _claudeWebOAuth = widget.claudeWebOAuthService ?? ClaudeWebOAuthService();
    _checkExistingPending();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pasteController.dispose();
    _geminiEmailController.dispose();
    _geminiKeyController.dispose();
    _deepSeekEmailController.dispose();
    _deepSeekTokenController.dispose();
    super.dispose();
  }

  Future<void> _handleClaudeWebViewLogin() async {
    final result = await Navigator.push<ClaudeWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const ClaudeWebViewLoginScreen(clearSessionOnStart: true),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _claudeWebOAuth.importSession(
        cookies: result.cookies,
        orgId: result.orgId,
        email: result.email,
      );
      widget.onLoginSuccess();
    } catch (e) {
      setState(() {
        _errorMessage = 'Claude WebView login failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleMetaAiWebViewLogin() async {
    final result = await Navigator.push<MetaAiWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const MetaAiWebViewLoginScreen(clearSessionOnStart: true),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _metaAiOAuth.importSession(
        cookies: result.cookies,
        lsd: result.lsd,
        fbDtsg: result.fbDtsg,
        email: result.email,
      );
      widget.onLoginSuccess();
    } catch (e) {
      setState(() {
        _errorMessage = 'Meta AI WebView login failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleChatGptWebViewLogin() async {
    final creds = await Navigator.push<ChatGptCredentials>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatGptWebViewLoginScreen(
          oauthService: _chatGptOAuth,
          clearSessionOnStart: true,
        ),
      ),
    );
    if (creds != null && mounted) {
      widget.onLoginSuccess();
    }
  }

  Future<void> _handleDeepSeekWebViewLogin() async {
    final result = await Navigator.push<DeepSeekWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const DeepSeekWebViewLoginScreen(clearSessionOnStart: true),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _deepSeekOAuth.importUserToken(
        result.userToken,
        email: result.email,
        cookies: result.cookies,
      );
      widget.onLoginSuccess();
    } catch (e) {
      setState(() {
        _errorMessage = 'DeepSeek WebView login failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleDeepSeekManualLogin() async {
    final token = _deepSeekTokenController.text.trim();
    if (token.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter your DeepSeek userToken or API key.';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _deepSeekOAuth.importUserToken(
        token,
        email: _deepSeekEmailController.text.trim().isEmpty
            ? null
            : _deepSeekEmailController.text.trim(),
      );
      widget.onLoginSuccess();
    } catch (e) {
      setState(() {
        _errorMessage = 'DeepSeek login failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleGeminiWebViewLogin() async {
    final result = await Navigator.push<GeminiWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => const GeminiWebViewLoginScreen(clearSessionOnStart: true),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _geminiOAuth.importApiKey(
        result.token,
        email: result.email,
        cookies: result.cookies,
        bl: result.bl,
        fsid: result.fsid,
      );
      widget.onLoginSuccess();
    } catch (e) {
      setState(() {
        _errorMessage = 'Gemini WebView login failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleGeminiLogin() async {
    final key = _geminiKeyController.text.trim();
    if (key.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter your Gemini API Key or OAuth Token.';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _geminiOAuth.importApiKey(
        key,
        email: _geminiEmailController.text.trim().isEmpty
            ? null
            : _geminiEmailController.text.trim(),
      );
      widget.onLoginSuccess();
    } catch (e) {
      setState(() {
        _errorMessage = 'Gemini login failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _checkExistingPending() async {
    final pending = _provider == LoginProvider.claude
        ? await widget.oauthService.getPendingState()
        : await _chatGptOAuth.getPendingState();

    if (pending != null && !pending.isExpired) {
      setState(() {
        _pendingState = pending;
        _remainingSeconds =
            600 - DateTime.now().difference(pending.createdAt).inSeconds;
      });
      _startExpiryTimer();
    }
  }

  void _startExpiryTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds > 0) {
        setState(() {
          _remainingSeconds--;
        });
      } else {
        timer.cancel();
        setState(() {
          _pendingState = null;
          _errorMessage =
              'Pending authorization expired (>600s). Please start again.';
        });
      }
    });
  }

  Future<void> _handleStartAuth() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final url = _provider == LoginProvider.claude
          ? await widget.oauthService.startAuthorization()
          : await _chatGptOAuth.startAuthorization();

      final pending = _provider == LoginProvider.claude
          ? await widget.oauthService.getPendingState()
          : await _chatGptOAuth.getPendingState();

      setState(() {
        _authUrl = url;
        _pendingState = pending;
        _remainingSeconds = 600;
      });
      _startExpiryTimer();

      final uri = Uri.parse(url);
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Could not open browser automatically. Use "Copy Link" below.'),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to generate authorization URL: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handlePasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      _pasteController.text = data!.text!.trim();
      setState(() {});
    }
  }

  Future<void> _handleExchange() async {
    final input = _pasteController.text.trim();
    if (input.isEmpty) {
      setState(() {
        _errorMessage = _provider == LoginProvider.claude
            ? 'Please paste the code#state value from Claude.'
            : 'Please paste the callback URL or code from ChatGPT.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      if (_provider == LoginProvider.claude) {
        await widget.oauthService.exchangeCode(input);
      } else {
        if (input.startsWith('{') || (input.startsWith('eyJ') && !input.contains(' '))) {
          await _chatGptOAuth.importDirectSession(input);
        } else {
          await _chatGptOAuth.exchangeCode(input);
        }
      }

      _timer?.cancel();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 8),
                Text(_provider == LoginProvider.claude
                    ? 'Successfully connected to Claude!'
                    : 'Successfully connected to ChatGPT!'),
              ],
            ),
          ),
        );
        widget.onLoginSuccess();
      }
    } catch (e) {
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleSyncLocalCodex() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final success = await _chatGptOAuth.tryImportFromLocalCodex();
      if (success) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.green,
              content: Text('Imported active ChatGPT session from local Codex!'),
            ),
          );
          widget.onLoginSuccess();
        }
      } else {
        setState(() {
          _errorMessage =
              'No active credentials found in ~/.codex/auth.json. Please use browser login below.';
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Local sync error: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = _provider == LoginProvider.claude
        ? const Color(0xFFD97706)
        : (_provider == LoginProvider.chatgpt
            ? const Color(0xFF10A37F)
            : (_provider == LoginProvider.deepseek
                ? const Color(0xFF4D6BFE)
                : (_provider == LoginProvider.metaai
                    ? const Color(0xFF0081FB)
                    : const Color(0xFF1A73E8))));

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),

              // Provider Switcher Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<LoginProvider>(
                  segments: const [
                    ButtonSegment(
                      value: LoginProvider.gemini,
                      icon: Icon(Icons.diamond_outlined),
                      label: Text('Gemini'),
                    ),
                    ButtonSegment(
                      value: LoginProvider.deepseek,
                      icon: Icon(Icons.psychology),
                      label: Text('DeepSeek'),
                    ),
                    ButtonSegment(
                      value: LoginProvider.chatgpt,
                      icon: Icon(Icons.auto_awesome),
                      label: Text('ChatGPT'),
                    ),
                    ButtonSegment(
                      value: LoginProvider.metaai,
                      icon: Icon(Icons.all_inclusive),
                      label: Text('Meta AI'),
                    ),
                    ButtonSegment(
                      value: LoginProvider.claude,
                      icon: Icon(Icons.shield),
                      label: Text('Claude Code'),
                    ),
                    ButtonSegment(
                      value: LoginProvider.claudeWeb,
                      icon: Icon(Icons.language_rounded),
                      label: Text('Claude Web'),
                    ),
                  ],
                  selected: {_provider},
                  onSelectionChanged: (set) {
                    setState(() {
                      _provider = set.first;
                      _errorMessage = null;
                      _pasteController.clear();
                      _authUrl = null;
                      _pendingState = null;
                    });
                    if (_provider == LoginProvider.claude ||
                        _provider == LoginProvider.chatgpt) {
                      _checkExistingPending();
                    }
                  },
                ),
              ),

              const SizedBox(height: 20),

              // Header Branding
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _provider == LoginProvider.claude
                        ? Icons.shield_rounded
                        : (_provider == LoginProvider.chatgpt
                            ? Icons.auto_awesome
                            : (_provider == LoginProvider.deepseek
                                ? Icons.psychology
                                : (_provider == LoginProvider.metaai
                                    ? Icons.all_inclusive
                                    : Icons.diamond_rounded))),
                    size: 40,
                    color: primaryColor,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _provider == LoginProvider.claude
                    ? 'Connect Claude Account'
                    : (_provider == LoginProvider.chatgpt
                        ? 'Connect ChatGPT Account'
                        : (_provider == LoginProvider.deepseek
                            ? 'Login with DeepSeek'
                            : (_provider == LoginProvider.metaai
                                ? 'Login with Meta AI'
                                : 'Login with Google Gemini'))),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _provider == LoginProvider.claude
                    ? 'Authenticate using Anthropic Claude Code OAuth + PKCE wire protocol.'
                    : (_provider == LoginProvider.chatgpt
                        ? 'Authenticate using OpenAI Codex Responses OAuth + PKCE protocol.'
                        : (_provider == LoginProvider.deepseek
                            ? 'Continue with Google / Email on DeepSeek (supports multiple accounts).'
                            : (_provider == LoginProvider.metaai
                                ? 'Continue with Meta AI WebView (supports multiple accounts).'
                                : 'Sign in with any Google / Gemini account (supports multiple accounts).'))),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 20),

              if (_provider == LoginProvider.claudeWeb) ...[
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed:
                              _isLoading ? null : _handleClaudeWebViewLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFB45309),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.public_rounded),
                          label: const Text(
                              'Continue with Claude Web (claude.ai/new)'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else if (_provider == LoginProvider.metaai) ...[
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed:
                              _isLoading ? null : _handleMetaAiWebViewLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0081FB),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.public_rounded),
                          label: const Text(
                              'Continue with Meta AI WebView (Auto Login)'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else if (_provider == LoginProvider.deepseek) ...[
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed:
                              _isLoading ? null : _handleDeepSeekWebViewLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF4D6BFE),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.public_rounded),
                          label: const Text(
                              'Continue with DeepSeek WebView (Auto Extract)'),
                        ),
                        const SizedBox(height: 14),
                        const Divider(),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _deepSeekEmailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'Account Email or Name',
                            prefixIcon: const Icon(Icons.person_outline),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _deepSeekTokenController,
                          decoration: InputDecoration(
                            labelText: 'DeepSeek userToken or API Key (sk-...)',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              tooltip: 'Paste',
                              icon: const Icon(Icons.paste_rounded),
                              onPressed: () async {
                                final data = await Clipboard.getData(
                                    Clipboard.kTextPlain);
                                if (data?.text != null) {
                                  _deepSeekTokenController.text =
                                      data!.text!.trim();
                                }
                              },
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed:
                              _isLoading ? null : _handleDeepSeekManualLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF4D6BFE),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.login_rounded),
                          label: const Text('Login with DeepSeek'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else if (_provider == LoginProvider.gemini) ...[
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed:
                              _isLoading ? null : _handleGeminiWebViewLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF1A73E8),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.public_rounded),
                          label: const Text('Login with Google WebView (Auto Extract)'),
                        ),
                        const SizedBox(height: 14),
                        const Divider(),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _geminiEmailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'Account Email or Name (e.g. ali@gmail.com)',
                            prefixIcon: const Icon(Icons.person_outline),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _geminiKeyController,
                          decoration: InputDecoration(
                            labelText: 'Gemini API Key or Google OAuth Token',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              tooltip: 'Paste',
                              icon: const Icon(Icons.paste_rounded),
                              onPressed: () async {
                                final data = await Clipboard.getData(
                                    Clipboard.kTextPlain);
                                if (data?.text != null) {
                                  _geminiKeyController.text =
                                      data!.text!.trim();
                                }
                              },
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => launchUrl(
                            Uri.parse('https://aistudio.google.com/app/apikey'),
                            mode: LaunchMode.externalApplication,
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Get Free Gemini API Key (AI Studio)'),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _isLoading ? null : _handleGeminiLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF1A73E8),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: _isLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded),
                          label: const Text('Login with Gemini'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else ...[

              if (_provider == LoginProvider.chatgpt) ...[
                FilledButton.icon(
                  onPressed: _isLoading ? null : _handleChatGptWebViewLogin,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10A37F),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.public_rounded),
                  label: const Text(
                      'Continue with ChatGPT WebView (Auto Login)'),
                ),
                const SizedBox(height: 16),
              ],

              // Quick Connect Button for ChatGPT (if on PC with ~/.codex/auth.json)
              if (_provider == LoginProvider.chatgpt &&
                  !kIsWeb &&
                  (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) ...[
                Card(
                  elevation: 0,
                  color: const Color(0xFF10A37F).withValues(alpha: 0.1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                        color: const Color(0xFF10A37F).withValues(alpha: 0.4)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.flash_on,
                                color: Color(0xFF10A37F), size: 22),
                            const SizedBox(width: 8),
                            Text(
                              'Instant 1-Click Connect',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF10A37F),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Detects active ChatGPT login from your local Codex installation (~/.codex/auth.json).',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10A37F),
                          ),
                          onPressed: _isLoading ? null : _handleSyncLocalCodex,
                          icon: const Icon(Icons.sync, size: 18),
                          label: const Text('1-Click Sync from Local Codex'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Error Display
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50
                        .withValues(alpha: isDark ? 0.15 : 0.9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade400),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          color: Colors.red, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                              color: Colors.red, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // STEP 1 CARD
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: _pendingState != null
                        ? primaryColor
                        : theme.dividerColor,
                    width: _pendingState != null ? 1.5 : 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: primaryColor,
                            child: const Text('1',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Open Authorization Page',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const Spacer(),
                          if (_pendingState != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${_remainingSeconds}s remaining',
                                style: TextStyle(
                                  color: Colors.amber.shade800,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _provider == LoginProvider.claude
                            ? 'Opens claude.ai/oauth/authorize with public PKCE code challenge.'
                            : 'Opens auth.openai.com/api/accounts/authorize for ChatGPT.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _isLoading ? null : _handleStartAuth,
                              icon: _isLoading
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.open_in_browser, size: 18),
                              label: Text(_pendingState != null
                                  ? 'Open Page Again'
                                  : 'Start Authorization'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primaryColor,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          if (_authUrl != null) ...[
                            const SizedBox(width: 8),
                            IconButton.outlined(
                              tooltip: 'Copy Link',
                              onPressed: () {
                                Clipboard.setData(
                                    ClipboardData(text: _authUrl!));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('Auth URL copied to clipboard!')),
                                );
                              },
                              icon: const Icon(Icons.copy, size: 18),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // STEP 2 CARD
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: _pendingState != null
                        ? primaryColor.withValues(alpha: 0.6)
                        : theme.dividerColor,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 13,
                            backgroundColor: primaryColor,
                            child: const Text('2',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _provider == LoginProvider.claude
                                ? 'Paste the code#state'
                                : 'Paste Callback URL / Code',
                            style: theme.textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _provider == LoginProvider.claude
                            ? 'After authorizing, Claude will show a code#state value. Paste it below:'
                            : 'After signing in, paste the callback URL or code shown in the browser:',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _pasteController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: _provider == LoginProvider.claude
                              ? 'e.g. 8b67b120-ef...#4043b839...'
                              : 'http://localhost/callback?code=...&state=...',
                          hintStyle: const TextStyle(fontSize: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          suffixIcon: IconButton(
                            tooltip: 'Paste from clipboard',
                            icon: const Icon(Icons.paste_rounded, size: 20),
                            onPressed: _handlePasteFromClipboard,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _isLoading ? null : _handleExchange,
                          icon: _isLoading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded, size: 18),
                          label: Text(_isLoading
                              ? 'Exchanging token...'
                              : 'Complete Login'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ],

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
