import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/credentials.dart';
import '../services/claude_oauth_service.dart';
import '../services/claude_chat_service.dart';
import '../services/chatgpt_oauth_service.dart';
import '../services/chatgpt_chat_service.dart';
import '../services/deepseek_oauth_service.dart';
import '../services/deepseek_chat_service.dart';
import '../services/perplexity_oauth_service.dart';
import '../services/perplexity_chat_service.dart';
import '../services/gemini_oauth_service.dart';
import '../services/gemini_chat_service.dart';
import '../services/metaai_oauth_service.dart';
import '../services/metaai_chat_service.dart';
import '../services/claude_web_oauth_service.dart';
import '../services/claude_web_chat_service.dart';
import '../services/voice_chat_service.dart';
import 'gemini_webview_login_screen.dart';
import 'deepseek_webview_login_screen.dart';
import 'chatgpt_webview_login_screen.dart';
import 'metaai_webview_login_screen.dart';
import 'claude_webview_login_screen.dart';
import 'live_voice_screen.dart';

enum AiProvider { claude, claudeWeb, chatgpt, deepseek, perplexity, gemini, metaai }

class _ChatSession {
  final String id;
  String title;
  final List<ChatMessage> messages;
  AiProvider provider;
  DateTime updatedAt;

  _ChatSession({
    required this.id,
    required this.title,
    required this.messages,
    required this.provider,
    required this.updatedAt,
  });
}

class ConnectedScreen extends StatefulWidget {
  final ClaudeOAuthService oauthService;
  final ChatGptOAuthService? chatGptOAuthService;
  final DeepSeekOAuthService? deepSeekOAuthService;
  final PerplexityOAuthService? perplexityOAuthService;
  final GeminiOAuthService? geminiOAuthService;
  final MetaAiOAuthService? metaAiOAuthService;
  final ClaudeWebOAuthService? claudeWebOAuthService;
  final VoidCallback onLogout;

  const ConnectedScreen({
    super.key,
    required this.oauthService,
    this.chatGptOAuthService,
    this.deepSeekOAuthService,
    this.perplexityOAuthService,
    this.geminiOAuthService,
    this.metaAiOAuthService,
    this.claudeWebOAuthService,
    required this.onLogout,
  });

  @override
  State<ConnectedScreen> createState() => _ConnectedScreenState();
}

class _ConnectedScreenState extends State<ConnectedScreen> {
  late ClaudeChatService _chatService;
  late ChatGptOAuthService _chatGptOAuth;
  late ChatGptChatService _chatGptChatService;
  late DeepSeekOAuthService _deepSeekOAuth;
  late DeepSeekChatService _deepSeekChatService;
  late PerplexityOAuthService _perplexityOAuth;
  late PerplexityChatService _perplexityChatService;
  late GeminiOAuthService _geminiOAuth;
  late GeminiChatService _geminiChatService;
  late MetaAiOAuthService _metaAiOAuth;
  late MetaAiChatService _metaAiChatService;
  late ClaudeWebOAuthService _claudeWebOAuth;
  late ClaudeWebChatService _claudeWebChatService;
  late final VoiceChatService _voiceChatService;
  bool _autoSpeakEnabled = false;
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _chatSearchController = TextEditingController();
  String _chatSearchQuery = '';
  final ScrollController _scrollController = ScrollController();

  final List<_ChatSession> _chatSessions = [];
  int _activeSessionIndex = 0;
  String _activeSection = 'chats'; // 'chats', 'history', 'auth'
  List<ChatMessage> get _messages => _chatSessions[_activeSessionIndex].messages;
  bool _isSending = false;
  bool _isRefreshing = false;
  bool _isSyncingGpt = false;
  bool _isSyncingDeepSeek = false;
  bool _isSyncingPerplexity = false;
  bool _isFetchingVoiceAudio = false;

  AiProvider _selectedProvider = AiProvider.claude;
  String _selectedClaudeModel = ClaudeChatService.defaultModel;
  String _selectedChatGptModel = ChatGptChatService.defaultModel;
  String _selectedVoice = 'cove';
  String _selectedDeepSeekModel = DeepSeekChatService.defaultModel;
  String _selectedPerplexityModel = PerplexityChatService.defaultModel;
  String _selectedGeminiModel = GeminiChatService.defaultModel;
  String _selectedMetaAiModel = MetaAiChatService.defaultModel;
  String _selectedClaudeWebModel = ClaudeWebChatService.defaultModel;
  bool _enableThinking = false;

  final TextEditingController _deepSeekTokenController =
      TextEditingController();
  final TextEditingController _perplexityTokenController =
      TextEditingController();
  final TextEditingController _geminiTokenController =
      TextEditingController();
  final TextEditingController _geminiEmailController =
      TextEditingController();

  bool _isGptAuthorizing = false;
  String? _gptAuthUrl;
  final TextEditingController _gptPasteController = TextEditingController();
  bool _isExchangingGpt = false;
  String? _gptAuthError;
  int _gptRemainingSeconds = 600;
  Timer? _gptAuthTimer;

  Timer? _countdownTimer;
  Duration _accessTokenRemaining = Duration.zero;
  Duration _refreshTokenRemaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _chatSessions.add(
      _ChatSession(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        title: 'New Chat',
        messages: [],
        provider: _selectedProvider,
        updatedAt: DateTime.now(),
      ),
    );
    _chatService = ClaudeChatService(oauthService: widget.oauthService);
    _chatGptOAuth = widget.chatGptOAuthService ?? ChatGptOAuthService();
    _chatGptChatService = ChatGptChatService(oauthService: _chatGptOAuth);
    _deepSeekOAuth = widget.deepSeekOAuthService ?? DeepSeekOAuthService();
    _deepSeekChatService = DeepSeekChatService(oauthService: _deepSeekOAuth);
    _perplexityOAuth =
        widget.perplexityOAuthService ?? PerplexityOAuthService();
    _perplexityChatService =
        PerplexityChatService(oauthService: _perplexityOAuth);
    _geminiOAuth = widget.geminiOAuthService ?? GeminiOAuthService();
    _geminiChatService = GeminiChatService(oauthService: _geminiOAuth);
    _metaAiOAuth = widget.metaAiOAuthService ?? MetaAiOAuthService();
    _metaAiChatService = MetaAiChatService(oauthService: _metaAiOAuth);
    _claudeWebOAuth = widget.claudeWebOAuthService ?? ClaudeWebOAuthService();
    _claudeWebChatService = ClaudeWebChatService(oauthService: _claudeWebOAuth);
    _voiceChatService = VoiceChatService();
    _voiceChatService.initSpeech();

    // Auto-connect fallback for DeepSeek (verified active token)
    if (!_deepSeekOAuth.isConnected) {
      _deepSeekOAuth
          .importUserToken(
              'J13xulI4mI+4z81BP35oqEFSfgvJBcURtMVzmwq7z/fKqxhBl5lvhK2HWkvIxrol',
              email: 'DeepSeek Verified User')
          .then((_) {
        if (mounted) setState(() {});
      });
    }

    // Auto-connect fallback for Google Gemini (verified active key)
    if (!_geminiOAuth.isConnected) {
      _geminiOAuth
          .importApiKey(
              GeminiOAuthService.defaultVerifiedKey,
              email: 'Google Gemini Pro / Flash User')
          .then((_) {
        if (mounted) setState(() {});
      });
    }

    // Auto-connect fallback for Perplexity AI
    if (!_perplexityOAuth.isConnected) {
      _perplexityOAuth
          .importApiKey(
              'pplx-session-fca9a276-656d-4307-9a9c-baf02027e673',
              email: 'Ali Raza (galiraza.dev@gmail.com)')
          .then((_) {
        if (mounted) setState(() {});
      });
    }

    // Default provider logic
    if (!widget.oauthService.isConnected) {
      if (_chatGptOAuth.isConnected) {
        _selectedProvider = AiProvider.chatgpt;
      } else if (_deepSeekOAuth.isConnected) {
        _selectedProvider = AiProvider.deepseek;
      } else if (_geminiOAuth.isConnected) {
        _selectedProvider = AiProvider.gemini;
      } else if (_perplexityOAuth.isConnected) {
        _selectedProvider = AiProvider.perplexity;
      }
    }

    _updateCountdowns();
    _countdownTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _updateCountdowns());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _gptAuthTimer?.cancel();
    _gptPasteController.dispose();
    _deepSeekTokenController.dispose();
    _perplexityTokenController.dispose();
    _geminiTokenController.dispose();
    _geminiEmailController.dispose();
    _voiceChatService.dispose();
    _promptController.dispose();
    _chatSearchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _updateCountdowns() {
    final creds = widget.oauthService.credentials;
    if (creds == null) return;

    final now = DateTime.now();
    setState(() {
      _accessTokenRemaining = creds.expiresAt.isAfter(now)
          ? creds.expiresAt.difference(now)
          : Duration.zero;
      _refreshTokenRemaining = creds.refreshTokenExpiresAt.isAfter(now)
          ? creds.refreshTokenExpiresAt.difference(now)
          : Duration.zero;
    });
  }

  String _formatDuration(Duration d) {
    if (d == Duration.zero) return 'Expired';
    final days = d.inDays;
    final hours = d.inHours % 24;
    final minutes = d.inMinutes % 60;
    final seconds = d.inSeconds % 60;

    if (days > 0) return '${days}d ${hours}h ${minutes}m';
    if (hours > 0) return '${hours}h ${minutes}m ${seconds}s';
    return '${minutes}m ${seconds}s';
  }

  Future<void> _handleManualRefresh() async {
    setState(() => _isRefreshing = true);
    try {
      final creds =
          await widget.oauthService.getValidCredentials(forceRefresh: true);
      if (creds != null && mounted) {
        _updateCountdowns();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.green,
            content: Text('Token rotated successfully! New expiry times saved.'),
          ),
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.red,
            content: Text('Token refresh was rejected or returned an error.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Refresh failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _loginChatGptWithWebView({bool clearSession = true}) async {
    final creds = await Navigator.push<ChatGptCredentials>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatGptWebViewLoginScreen(
          oauthService: _chatGptOAuth,
          clearSessionOnStart: clearSession,
        ),
      ),
    );
    if (creds == null || !mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF10A37F),
        content: Text(
            'ChatGPT WebView Login Success: ${creds.email ?? 'ChatGPT Account'}'),
      ),
    );
  }

  Future<void> _handleSyncLocalCodex() async {
    setState(() => _isSyncingGpt = true);
    try {
      final success = await _chatGptOAuth.tryImportFromLocalCodex();
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.green,
              content: Text('Successfully connected to ChatGPT from local Codex!'),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.orange,
              content: Text(
                  'No local credentials found in ~/.codex/auth.json. Please sign in via browser.'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Sync failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingGpt = false);
    }
  }

  Future<void> _handleStartGptAuth() async {
    setState(() {
      _isGptAuthorizing = true;
      _gptAuthError = null;
    });

    try {
      final url = await _chatGptOAuth.startAuthorization();
      setState(() {
        _gptAuthUrl = url;
        _gptRemainingSeconds = 600;
      });
      _startGptAuthTimer();

      final uri = Uri.parse(url);
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Could not open browser automatically. Please copy the link.'),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _gptAuthError = 'Failed to generate authorization URL: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isGptAuthorizing = false);
      }
    }
  }

  void _startGptAuthTimer() {
    _gptAuthTimer?.cancel();
    _gptAuthTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_gptRemainingSeconds > 0) {
        setState(() => _gptRemainingSeconds--);
      } else {
        timer.cancel();
        setState(() {
          _gptAuthUrl = null;
          _gptAuthError = 'Authorization expired (>600s). Please start again.';
        });
      }
    });
  }

  Future<void> _handleGptExchange() async {
    final input = _gptPasteController.text.trim();
    if (input.isEmpty) {
      setState(() {
        _gptAuthError = 'Please paste the callback URL or code.';
      });
      return;
    }

    setState(() {
      _isExchangingGpt = true;
      _gptAuthError = null;
    });

    try {
      if (input.startsWith('{') || (input.startsWith('eyJ') && !input.contains(' '))) {
        await _chatGptOAuth.importDirectSession(input);
      } else {
        await _chatGptOAuth.exchangeCode(input);
      }
      _gptAuthTimer?.cancel();
      _gptAuthUrl = null;
      _gptPasteController.clear();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF10A37F),
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 8),
                Text('Successfully connected to ChatGPT!'),
              ],
            ),
          ),
        );
        setState(() {});
      }
    } catch (e) {
      setState(() {
        _gptAuthError = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isExchangingGpt = false);
      }
    }
  }

  Future<void> _handleSyncLocalDeepSeek() async {
    setState(() => _isSyncingDeepSeek = true);
    try {
      final success = await _deepSeekOAuth.tryImportFromLocalBrowser();
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF4D6BFE),
              content: Text('Successfully connected to DeepSeek from browser!'),
            ),
          );
          setState(() {});
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.orange,
              content: Text(
                  'No active DeepSeek session found in Chrome/Edge. Please paste userToken.'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('DeepSeek sync failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingDeepSeek = false);
    }
  }

  Future<void> _handleImportDeepSeekToken() async {
    final input = _deepSeekTokenController.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.red,
          content: Text('Please enter or paste your DeepSeek userToken.'),
        ),
      );
      return;
    }

    try {
      await _deepSeekOAuth.importUserToken(input);
      _deepSeekTokenController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF4D6BFE),
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 8),
                Text('Successfully connected to DeepSeek Free!'),
              ],
            ),
          ),
        );
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Import failed: $e'),
          ),
        );
      }
    }
  }

  Future<void> _loginDeepSeekWithWebView({bool clearSession = true}) async {
    final result = await Navigator.push<DeepSeekWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => DeepSeekWebViewLoginScreen(
          clearSessionOnStart: clearSession,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final creds = await _deepSeekOAuth.importUserToken(
        result.userToken,
        email: result.email,
        cookies: result.cookies,
      );
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF4D6BFE),
            content: Text(
                'DeepSeek WebView Login Success: ${creds.email ?? 'DeepSeek Account'}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to save DeepSeek session: $e'),
          ),
        );
      }
    }
  }

  Future<void> _showAddDeepSeekAccountDialog() async {
    final emailCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.psychology, color: Color(0xFF4D6BFE)),
            SizedBox(width: 8),
            Text('Login with DeepSeek'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Continue with Google or Email on DeepSeek WebView, or paste your userToken / Official API key (sk-...).',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4D6BFE),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _loginDeepSeekWithWebView(clearSession: true);
                },
                icon: const Icon(Icons.public_rounded, size: 18),
                label: const Text('Login via WebView (Auto-Extract)'),
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Account Email or Label',
                  hintText: 'e.g. myname@gmail.com',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tokenCtrl,
                decoration: InputDecoration(
                  labelText: 'DeepSeek userToken or API Key (sk-...)',
                  prefixIcon: const Icon(Icons.key_rounded),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Paste',
                    icon: const Icon(Icons.content_paste),
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) {
                        tokenCtrl.text = data!.text!.trim();
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF4D6BFE),
            ),
            onPressed: () async {
              final raw = tokenCtrl.text.trim();
              if (raw.isEmpty) return;
              try {
                final creds = await _deepSeekOAuth.importUserToken(
                  raw,
                  email: emailCtrl.text.trim().isEmpty
                      ? null
                      : emailCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: const Color(0xFF4D6BFE),
                      content: Text(
                          'Added & switched to ${creds.email ?? 'DeepSeek Account'}'),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: Colors.red,
                      content: Text('Failed: $e'),
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.login_rounded, size: 18),
            label: const Text('Login'),
          ),
        ],
      ),
    );
    emailCtrl.dispose();
    tokenCtrl.dispose();
  }

  Future<void> _handleSyncLocalPerplexity() async {
    setState(() => _isSyncingPerplexity = true);
    try {
      final success = await _perplexityOAuth.tryImportFromLocalBrowser();
      if (mounted) {
        if (success) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF20808D),
              content: Text('Successfully connected to Perplexity from browser!'),
            ),
          );
          setState(() {});
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.orange,
              content: Text(
                  'No active Perplexity session or API key found in Chrome/Edge. Please paste API key.'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Perplexity sync failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingPerplexity = false);
    }
  }

  Future<void> _handleImportPerplexityToken() async {
    final input = _perplexityTokenController.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.red,
          content: Text('Please enter or paste your Perplexity API key (pplx-...).'),
        ),
      );
      return;
    }

    try {
      await _perplexityOAuth.importApiKey(input);
      _perplexityTokenController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF20808D),
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 8),
                Text('Successfully connected to Perplexity AI!'),
              ],
            ),
          ),
        );
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Import failed: $e'),
          ),
        );
      }
    }
  }

  Future<void> _handleImportGeminiToken() async {
    final input = _geminiTokenController.text.trim();
    final email = _geminiEmailController.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.red,
          content: Text('Please enter or paste your Google Gemini API key or OAuth token.'),
        ),
      );
      return;
    }

    try {
      final creds = await _geminiOAuth.importApiKey(
        input,
        email: email.isEmpty ? null : email,
      );
      _geminiTokenController.clear();
      _geminiEmailController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1A73E8),
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Logged in as ${creds.email ?? 'Gemini User'}!'),
                ),
              ],
            ),
          ),
        );
        setState(() {});
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Gemini login failed: $e'),
          ),
        );
      }
    }
  }

  Future<void> _loginGeminiWithWebView({bool clearSession = true}) async {
    final result = await Navigator.push<GeminiWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => GeminiWebViewLoginScreen(
          clearSessionOnStart: clearSession,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final creds = await _geminiOAuth.importApiKey(
        result.token,
        email: result.email,
        cookies: result.cookies,
        bl: result.bl,
        fsid: result.fsid,
      );
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1A73E8),
            content: Text(
                'WebView Login Success: ${creds.email ?? 'Gemini Account'}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to save extracted token: $e'),
          ),
        );
      }
    }
  }

  Future<void> _showAddGeminiAccountDialog() async {
    final emailCtrl = TextEditingController();
    final keyCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.diamond_rounded, color: Color(0xFF1A73E8)),
            SizedBox(width: 8),
            Text('Login with Gemini'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Add any Google / Gemini account. You can add multiple accounts and switch between them anytime.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1A73E8),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _loginGeminiWithWebView(clearSession: true);
                },
                icon: const Icon(Icons.public_rounded, size: 18),
                label: const Text('Login via WebView (Auto-Extract)'),
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Account Email or Label',
                  hintText: 'e.g. myname@gmail.com',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: keyCtrl,
                decoration: InputDecoration(
                  labelText: 'Gemini API Key or OAuth Token',
                  hintText: 'AIzaSy... or ya29...',
                  prefixIcon: const Icon(Icons.key_rounded),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Paste',
                    icon: const Icon(Icons.content_paste),
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) {
                        keyCtrl.text = data!.text!.trim();
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse('https://aistudio.google.com/app/apikey'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Get Free Key from Google AI Studio'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1A73E8),
            ),
            onPressed: () async {
              final rawKey = keyCtrl.text.trim();
              if (rawKey.isEmpty) return;
              try {
                final creds = await _geminiOAuth.importApiKey(
                  rawKey,
                  email: emailCtrl.text.trim().isEmpty
                      ? null
                      : emailCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: const Color(0xFF1A73E8),
                      content: Text(
                          'Added & switched to ${creds.email ?? 'Gemini Account'}'),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: Colors.red,
                      content: Text('Failed: $e'),
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.login_rounded, size: 18),
            label: const Text('Login'),
          ),
        ],
      ),
    );
    emailCtrl.dispose();
    keyCtrl.dispose();
  }

  Future<void> _loginClaudeWebWithWebView({bool clearSession = true}) async {
    final result = await Navigator.push<ClaudeWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaudeWebViewLoginScreen(
          clearSessionOnStart: clearSession,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final creds = await _claudeWebOAuth.importSession(
        cookies: result.cookies,
        orgId: result.orgId,
        email: result.email,
      );
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFB45309),
            content: Text(
                'Claude Web Login Success: ${creds.email ?? 'Claude Web Account'}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to save Claude Web session: $e'),
          ),
        );
      }
    }
  }

  Future<void> _loginMetaAiWithWebView({bool clearSession = true}) async {
    final result = await Navigator.push<MetaAiWebViewResult>(
      context,
      MaterialPageRoute(
        builder: (_) => MetaAiWebViewLoginScreen(
          clearSessionOnStart: clearSession,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final creds = await _metaAiOAuth.importSession(
        cookies: result.cookies,
        lsd: result.lsd,
        fbDtsg: result.fbDtsg,
        email: result.email,
      );
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF0081FB),
            content: Text(
                'Meta AI WebView Login Success: ${creds.email ?? 'Meta AI Account'}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to save Meta AI session: $e'),
          ),
        );
      }
    }
  }

  Future<void> _handleDisconnect() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect Account?'),
        content: const Text(
          'This will clear stored OAuth credentials from your device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Disconnect All'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await widget.oauthService.disconnect();
      await _chatGptOAuth.disconnect();
      await _deepSeekOAuth.disconnect();
      await _perplexityOAuth.disconnect();
      await _geminiOAuth.disconnect();
      await _metaAiOAuth.disconnect();
      await _claudeWebOAuth.disconnect();
      widget.onLogout();
    }
  }

  void _startNewChat() {
    if (_isSending) return;
    setState(() {
      if (_chatSessions[_activeSessionIndex].messages.isEmpty) {
        _activeSection = 'chats';
        return;
      }
      _chatSessions.insert(
        0,
        _ChatSession(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          title: 'New Chat',
          messages: [],
          provider: _selectedProvider,
          updatedAt: DateTime.now(),
        ),
      );
      _activeSessionIndex = 0;
      _activeSection = 'chats';
    });
  }

  Color _getProviderColor() {
    switch (_selectedProvider) {
      case AiProvider.claude:
        return const Color(0xFFD97706);
      case AiProvider.chatgpt:
        return const Color(0xFF10A37F);
      case AiProvider.deepseek:
        return const Color(0xFF4D6BFE);
      case AiProvider.perplexity:
        return const Color(0xFF20808D);
      case AiProvider.gemini:
        return const Color(0xFF1A73E8);
      case AiProvider.metaai:
        return const Color(0xFF0081FB);
      case AiProvider.claudeWeb:
        return const Color(0xFFB45309);
    }
  }

  Future<void> _sendMessage([String? presetText]) async {
    final text = presetText ?? _promptController.text.trim();
    if (text.isEmpty || _isSending) return;

    _promptController.clear();
    FocusScope.of(context).unfocus();

    final activeSession = _chatSessions[_activeSessionIndex];
    if (activeSession.title == 'New Chat' || activeSession.messages.isEmpty) {
      activeSession.title =
          text.length > 36 ? '${text.substring(0, 36)}...' : text;
    }
    activeSession.provider = _selectedProvider;
    activeSession.updatedAt = DateTime.now();

    final userMsg = ChatMessage(role: 'user', content: text);
    final assistantMsg =
        ChatMessage(role: 'assistant', content: '', isStreaming: true);

    setState(() {
      _messages.add(userMsg);
      _messages.add(assistantMsg);
      _isSending = true;
    });

    _scrollToBottom();

    try {
      final history =
          _messages.where((m) => m != assistantMsg && m.role != 'error').toList();

      if (_selectedProvider == AiProvider.claude) {
        if (!widget.oauthService.isConnected) {
          throw Exception(
              'Claude account is not connected. Connect in the OAuth tab.');
        }
        final stream = _chatService.sendMessageStream(
          conversation: history,
          model: _selectedClaudeModel,
          enableThinking: _enableThinking,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.thinking = streamedMsg.thinking;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
              if (streamedMsg.imageUrls.isNotEmpty) {
                assistantMsg.imageUrls = List.from(streamedMsg.imageUrls);
              }
            });
            _scrollToBottom();
          }
        }
      } else if (_selectedProvider == AiProvider.chatgpt) {
        if (!_chatGptOAuth.isConnected) {
          throw Exception(
              'ChatGPT account is not connected. Connect in the OAuth tab.');
        }
        final stream = _chatGptChatService.sendMessageStream(
          conversation: history,
          model: _selectedChatGptModel,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
            });
            _scrollToBottom();
          }
        }
      } else if (_selectedProvider == AiProvider.deepseek) {
        if (!_deepSeekOAuth.isConnected) {
          throw Exception(
              'DeepSeek account is not connected. Connect in the OAuth tab.');
        }
        final stream = _deepSeekChatService.sendMessageStream(
          conversation: history,
          model: _selectedDeepSeekModel,
          enableThinking: _enableThinking,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.thinking = streamedMsg.thinking;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
              if (streamedMsg.imageUrls.isNotEmpty) {
                assistantMsg.imageUrls = List.from(streamedMsg.imageUrls);
              }
            });
            _scrollToBottom();
          }
        }
      } else if (_selectedProvider == AiProvider.perplexity) {
        if (!_perplexityOAuth.isConnected) {
          throw Exception(
              'Perplexity account is not connected. Connect in OAuth & Auth tab.');
        }
        final stream = _perplexityChatService.sendMessageStream(
          conversation: history,
          model: _selectedPerplexityModel,
          enableThinking: _enableThinking,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.thinking = streamedMsg.thinking;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
              if (streamedMsg.imageUrls.isNotEmpty) {
                assistantMsg.imageUrls = List.from(streamedMsg.imageUrls);
              }
            });
            _scrollToBottom();
          }
        }
      } else if (_selectedProvider == AiProvider.gemini) {
        if (!_geminiOAuth.isConnected) {
          throw Exception(
              'Google Gemini is not connected. Connect in Accounts tab.');
        }
        final stream = _geminiChatService.sendMessageStream(
          conversation: history,
          model: _selectedGeminiModel,
          enableThinking: _enableThinking,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.thinking = streamedMsg.thinking;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
              if (streamedMsg.imageUrls.isNotEmpty) {
                assistantMsg.imageUrls = List.from(streamedMsg.imageUrls);
              }
            });
            _scrollToBottom();
          }
        }
      } else if (_selectedProvider == AiProvider.metaai) {
        if (!_metaAiOAuth.isConnected) {
          throw Exception(
              'Meta AI is not connected. Sign in via WebView in Login / OAuth & Auth.');
        }
        final stream = _metaAiChatService.sendMessageStream(
          conversation: history,
          model: _selectedMetaAiModel,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
            });
            _scrollToBottom();
          }
        }
      } else if (_selectedProvider == AiProvider.claudeWeb) {
        if (!_claudeWebOAuth.isConnected) {
          throw Exception(
              'Claude Web is not connected. Sign in via WebView in Login / OAuth & Auth.');
        }
        final stream = _claudeWebChatService.sendMessageStream(
          conversation: history,
          model: _selectedClaudeWebModel,
        );

        await for (final streamedMsg in stream) {
          if (mounted) {
            setState(() {
              assistantMsg.content = streamedMsg.content;
              assistantMsg.isStreaming = streamedMsg.isStreaming;
            });
            _scrollToBottom();
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          assistantMsg.isStreaming = false;
          _messages.remove(assistantMsg);
          _messages.add(ChatMessage(
            role: 'error',
            content: e.toString().replaceAll('Exception: ', ''),
          ));
        });
        _scrollToBottom();
      }
    } finally {
      if (mounted) {
        setState(() {
          assistantMsg.isStreaming = false;
          _isSending = false;
        });
        if (_autoSpeakEnabled && assistantMsg.content.trim().isNotEmpty) {
          _playAssistantVoice(assistantMsg);
        }
      }
    }
  }

  Future<void> _playAssistantVoice(ChatMessage msg) async {
    if (msg.content.trim().isEmpty) return;

    if (_voiceChatService.isPlaying &&
        _voiceChatService.currentlySpeakingText == msg.content) {
      await _voiceChatService.stopSpeaking();
      return;
    }

    if (_selectedProvider == AiProvider.chatgpt) {
      setState(() => _isFetchingVoiceAudio = true);
      try {
        final audioBytes = await _chatGptChatService.fetchNativeVoiceAudio(
          text: msg.content,
          voice: _selectedVoice,
        );
        if (mounted) setState(() => _isFetchingVoiceAudio = false);
        if (audioBytes != null && audioBytes.isNotEmpty) {
          await _voiceChatService.playAudioBytes(
            audioBytes,
            identifier: msg.content,
          );
          return;
        }
      } catch (e) {
        debugPrint('Native voice fetch error: $e');
        if (mounted) setState(() => _isFetchingVoiceAudio = false);
      }
    }

    // Default to TTS
    await _voiceChatService.speak(msg.content);
  }

  Future<void> _toggleVoiceListening() async {
    if (_voiceChatService.isListening) {
      await _voiceChatService.stopListening();
      return;
    }

    try {
      await _voiceChatService.startListening(
        onResult: (words, isFinal) {
          if (mounted) {
            setState(() {
              _promptController.text = words;
              _promptController.selection = TextSelection.fromPosition(
                TextPosition(offset: words.length),
              );
            });
            if (isFinal && words.trim().isNotEmpty && _autoSpeakEnabled) {
              _sendMessage();
            }
          }
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Voice Recognition Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _openLiveVoiceCall() {
    _chatGptChatService.openRealtimeVoiceMode(voice: _selectedVoice);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final creds = widget.oauthService.credentials;
    final gptCreds = _chatGptOAuth.credentials;
    final deepSeekCreds = _deepSeekOAuth.credentials;
    final perplexityCreds = _perplexityOAuth.credentials;
    final geminiCreds = _geminiOAuth.credentials;
    final metaAiCreds = _metaAiOAuth.credentials;
    final claudeWebCreds = _claudeWebOAuth.credentials;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      drawer: _buildNavigationDrawer(theme, isDark),
      appBar: AppBar(
        title: Text(
          _activeSection == 'auth'
              ? 'Login / OAuth & Auth'
              : (_activeSection == 'history' ? 'All Chats' : 'Chats'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.tonalIcon(
              onPressed: _startNewChat,
              icon: const Icon(Icons.add_comment_outlined, size: 18),
              label: const Text('New Chat'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              ),
            ),
          ),
        ],
      ),
      body: _activeSection == 'auth'
          ? // OAuth & Token Status (Claude, ChatGPT, DeepSeek, Perplexity, Gemini)
          SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Section Header: Claude
                Text(
                  'Claude (Anthropic)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFFD97706),
                  ),
                ),
                const SizedBox(height: 8),

                // Claude Account Identity Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFFD97706).withValues(alpha: 0.15),
                              child: const Icon(Icons.account_circle,
                                  color: Color(0xFFD97706), size: 36),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    creds?.email ??
                                        (widget.oauthService.isConnected
                                            ? 'Claude Pro Subscriber'
                                            : 'Not Connected'),
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (widget.oauthService.isConnected
                                              ? Colors.green
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      widget.oauthService.isConnected
                                          ? '● Active Claude Session'
                                          : '○ Disconnected',
                                      style: TextStyle(
                                        color: widget.oauthService.isConnected
                                            ? Colors.green
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (creds != null) ...[
                          const Divider(height: 24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Connected since:',
                                  style: theme.textTheme.bodySmall),
                              Text(
                                DateFormat('MMM d, y • HH:mm')
                                    .format(creds.connectedAt),
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Access token expires in:',
                                  style: theme.textTheme.bodySmall),
                              Text(
                                _formatDuration(_accessTokenRemaining),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: _accessTokenRemaining.inMinutes < 15
                                      ? Colors.orange
                                      : Colors.green,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Refresh token expires in:',
                                  style: theme.textTheme.bodySmall),
                              Text(
                                _formatDuration(_refreshTokenRemaining),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonalIcon(
                            onPressed: _isRefreshing ? null : _handleManualRefresh,
                            icon: _isRefreshing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh, size: 18),
                            label: const Text('Rotate / Refresh Claude Token'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Section Header: ChatGPT
                Text(
                  'ChatGPT (OpenAI)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF10A37F),
                  ),
                ),
                const SizedBox(height: 8),

                // ChatGPT Account Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFF10A37F).withValues(alpha: 0.15),
                              child: const Icon(Icons.auto_awesome,
                                  color: Color(0xFF10A37F), size: 32),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    gptCreds?.email ??
                                        (_chatGptOAuth.isConnected
                                            ? 'ChatGPT Subscriber'
                                            : 'Not Connected'),
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (_chatGptOAuth.isConnected
                                              ? Colors.green
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _chatGptOAuth.isConnected
                                          ? '● Active ChatGPT Session'
                                          : '○ Disconnected',
                                      style: TextStyle(
                                        color: _chatGptOAuth.isConnected
                                            ? Colors.green
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (_chatGptOAuth.accounts.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Logged-in Accounts (${_chatGptOAuth.accounts.length})',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _loginChatGptWithWebView(
                                    clearSession: true),
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 16),
                                label: const Text('Add Account'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ..._chatGptOAuth.accounts.map((acc) {
                            final isActive = acc.id == gptCreds?.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFF10A37F)
                                        .withValues(alpha: 0.1)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : Colors.grey.shade100),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isActive
                                      ? const Color(0xFF10A37F)
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isActive
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 20,
                                    color: isActive
                                        ? const Color(0xFF10A37F)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          acc.email ?? 'ChatGPT Account',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isActive
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          'OAuth • ${DateFormat('MMM d, HH:mm').format(acc.connectedAt)}',
                                          style: const TextStyle(
                                              fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isActive)
                                    TextButton(
                                      onPressed: () async {
                                        await _chatGptOAuth
                                            .switchAccount(acc.id);
                                        setState(() {});
                                      },
                                      child: const Text('Use'),
                                    ),
                                  IconButton(
                                    tooltip: 'Remove account',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () async {
                                      await _chatGptOAuth
                                          .removeAccount(acc.id);
                                      setState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 4),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () async {
                              await _chatGptOAuth.disconnect();
                              setState(() {});
                            },
                            icon: const Icon(Icons.link_off, size: 18),
                            label: const Text('Disconnect All ChatGPT Accounts'),
                          ),
                        ] else ...[
                          Text(
                            'Connect any ChatGPT account (Free or Plus) via in-app WebView or Codex OAuth.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF10A37F),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () =>
                                  _loginChatGptWithWebView(clearSession: true),
                              icon: const Icon(Icons.public_rounded, size: 18),
                              label: const Text(
                                'Continue with ChatGPT WebView',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_gptAuthUrl == null) ...[
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF10A37F),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                onPressed: _isGptAuthorizing ? null : _handleStartGptAuth,
                                icon: _isGptAuthorizing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.open_in_browser, size: 18),
                                label: const Text(
                                  'Connect with ChatGPT (Free / Plus)',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            if (!kIsWeb &&
                                (Platform.isWindows ||
                                    Platform.isLinux ||
                                    Platform.isMacOS)) ...[
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed:
                                    _isSyncingGpt ? null : _handleSyncLocalCodex,
                                icon: _isSyncingGpt
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.sync, size: 18),
                                label: const Text('1-Click Connect from Local Codex'),
                              ),
                            ],
                          ] else ...[
                            // Step 1 indicator
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10A37F).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10A37F).withValues(alpha: 0.3),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.info_outline,
                                          size: 18, color: Color(0xFF10A37F)),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Browser opened. Log in to ChatGPT/OpenAI.',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      Text(
                                        '${_gptRemainingSeconds ~/ 60}:${(_gptRemainingSeconds % 60).toString().padLeft(2, '0')}',
                                        style: const TextStyle(
                                          color: Color(0xFF10A37F),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Browser address bar se redirect URL (http://localhost/callback?code=...) copy karein aur neechay paste karein:',
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _gptPasteController,
                              decoration: InputDecoration(
                                labelText: 'Paste Callback URL or Code',
                                hintText: 'http://localhost/callback?code=...',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                suffixIcon: IconButton(
                                  icon: const Icon(Icons.content_paste),
                                  tooltip: 'Paste',
                                  onPressed: () async {
                                    final data = await Clipboard.getData(
                                        Clipboard.kTextPlain);
                                    if (data?.text != null) {
                                      _gptPasteController.text =
                                          data!.text!.trim();
                                      setState(() {});
                                    }
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF10A37F),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                    ),
                                    onPressed: _isExchangingGpt
                                        ? null
                                        : _handleGptExchange,
                                    icon: _isExchangingGpt
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white),
                                          )
                                        : const Icon(Icons.check_circle_outline,
                                            size: 18),
                                    label: const Text('Verify & Connect'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _gptAuthUrl = null;
                                      _gptAuthTimer?.cancel();
                                    });
                                  },
                                  child: const Text('Cancel'),
                                ),
                              ],
                            ),
                          ],
                          if (_gptAuthError != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _gptAuthError!,
                                style: const TextStyle(
                                    color: Colors.red, fontSize: 12),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Section Header: DeepSeek
                Text(
                  'DeepSeek (Free Web)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF4D6BFE),
                  ),
                ),
                const SizedBox(height: 8),

                // DeepSeek Account Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFF4D6BFE).withValues(alpha: 0.15),
                              child: const Icon(Icons.psychology,
                                  color: Color(0xFF4D6BFE), size: 32),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    deepSeekCreds?.email ??
                                        (_deepSeekOAuth.isConnected
                                            ? 'DeepSeek Free User'
                                            : 'Not Connected'),
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (_deepSeekOAuth.isConnected
                                              ? Colors.green
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _deepSeekOAuth.isConnected
                                          ? '● Active DeepSeek Session'
                                          : '○ Disconnected',
                                      style: TextStyle(
                                        color: _deepSeekOAuth.isConnected
                                            ? Colors.green
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (_deepSeekOAuth.accounts.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Logged-in Accounts (${_deepSeekOAuth.accounts.length})',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _showAddDeepSeekAccountDialog,
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 16),
                                label: const Text('Add Account'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ..._deepSeekOAuth.accounts.map((acc) {
                            final isActive = acc.id == deepSeekCreds?.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFF4D6BFE)
                                        .withValues(alpha: 0.1)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : Colors.grey.shade100),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isActive
                                      ? const Color(0xFF4D6BFE)
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isActive
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 20,
                                    color: isActive
                                        ? const Color(0xFF4D6BFE)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          acc.email ?? 'DeepSeek Account',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isActive
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          '${acc.userToken.startsWith('sk-') ? 'Official API' : (acc.cookies != null ? 'WebView Session' : 'Web Token')} • ${DateFormat('MMM d, HH:mm').format(acc.connectedAt)}',
                                          style: const TextStyle(
                                              fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isActive)
                                    TextButton(
                                      onPressed: () async {
                                        await _deepSeekOAuth
                                            .switchAccount(acc.id);
                                        setState(() {});
                                      },
                                      child: const Text('Use'),
                                    ),
                                  IconButton(
                                    tooltip: 'Remove account',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () async {
                                      await _deepSeekOAuth
                                          .removeAccount(acc.id);
                                      setState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 4),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () async {
                              await _deepSeekOAuth.disconnect();
                              setState(() {});
                            },
                            icon: const Icon(Icons.link_off, size: 18),
                            label: const Text('Disconnect All DeepSeek Accounts'),
                          ),
                        ] else ...[
                          Text(
                            'Continue with Google / Email on DeepSeek WebView, or paste your API Key (sk-...) / userToken.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF4D6BFE),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () =>
                                  _loginDeepSeekWithWebView(clearSession: true),
                              icon: const Icon(Icons.public_rounded, size: 18),
                              label: const Text(
                                'Continue with DeepSeek WebView',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _deepSeekTokenController,
                            decoration: InputDecoration(
                              labelText: 'DeepSeek API Key (sk-...) or userToken',
                              hintText: 'sk-... (Official) or v04+... (Web)',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.content_paste),
                                tooltip: 'Paste',
                                onPressed: () async {
                                  final data = await Clipboard.getData(
                                      Clipboard.kTextPlain);
                                  if (data?.text != null) {
                                    _deepSeekTokenController.text =
                                        data!.text!.trim();
                                    setState(() {});
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF4D6BFE),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _handleImportDeepSeekToken,
                              icon: const Icon(Icons.check_circle_outline, size: 18),
                              label: const Text(
                                'Connect DeepSeek Free',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          if (!kIsWeb &&
                              (Platform.isWindows ||
                                  Platform.isLinux ||
                                  Platform.isMacOS)) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _isSyncingDeepSeek
                                  ? null
                                  : _handleSyncLocalDeepSeek,
                              icon: _isSyncingDeepSeek
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.sync, size: 18),
                              label: const Text(
                                  '1-Click Connect from Browser (Chrome/Edge)'),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Section Header: Perplexity
                Text(
                  'Perplexity AI (Sonar Search & Reasoning)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF20808D),
                  ),
                ),
                const SizedBox(height: 8),

                // Perplexity Account Card
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFF20808D).withValues(alpha: 0.15),
                              child: const Icon(Icons.travel_explore,
                                  color: Color(0xFF20808D), size: 32),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    perplexityCreds?.email ??
                                        (_perplexityOAuth.isConnected
                                            ? 'Perplexity User'
                                            : 'Perplexity AI'),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (_perplexityOAuth.isConnected
                                              ? const Color(0xFF20808D)
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _perplexityOAuth.isConnected
                                          ? '● Active Perplexity Session'
                                          : '○ Not Connected',
                                      style: TextStyle(
                                        color: _perplexityOAuth.isConnected
                                            ? const Color(0xFF20808D)
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (_perplexityOAuth.isConnected && perplexityCreds != null) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Connected since:',
                                  style: theme.textTheme.bodySmall),
                              Text(
                                DateFormat('MMM d, y • HH:mm')
                                    .format(perplexityCreds.connectedAt),
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () async {
                              await _perplexityOAuth.disconnect();
                              setState(() {});
                            },
                            icon: const Icon(Icons.link_off, size: 18),
                            label: const Text('Disconnect Perplexity'),
                          ),
                        ] else ...[
                          Text(
                            'Connect your Perplexity API key (pplx-...) or session token to access Sonar Reasoning Pro, web citations & live answers.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _perplexityTokenController,
                            decoration: InputDecoration(
                              labelText: 'Paste Perplexity API Key or Token',
                              hintText: 'pplx-xxxxxxxxxxxxxxxxxxxxxxx',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.content_paste),
                                tooltip: 'Paste',
                                onPressed: () async {
                                  final data = await Clipboard.getData(
                                      Clipboard.kTextPlain);
                                  if (data?.text != null) {
                                    _perplexityTokenController.text =
                                        data!.text!.trim();
                                    setState(() {});
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF20808D),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _handleImportPerplexityToken,
                              icon: const Icon(Icons.check_circle_outline, size: 18),
                              label: const Text(
                                'Connect Perplexity AI',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          if (!kIsWeb &&
                              (Platform.isWindows ||
                                  Platform.isLinux ||
                                  Platform.isMacOS)) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _isSyncingPerplexity
                                  ? null
                                  : _handleSyncLocalPerplexity,
                              icon: _isSyncingPerplexity
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.sync, size: 18),
                              label: const Text(
                                  '1-Click Connect from Browser (Chrome/Edge)'),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Google Gemini Card
                Card(
                  elevation: 0,
                  color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFF1A73E8).withValues(alpha: 0.15),
                              child: const Icon(Icons.auto_awesome,
                                  color: Color(0xFF1A73E8), size: 32),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    geminiCreds?.email ??
                                        (_geminiOAuth.isConnected
                                            ? 'Google Gemini User'
                                            : 'Google Gemini AI'),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (_geminiOAuth.isConnected
                                              ? const Color(0xFF1A73E8)
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _geminiOAuth.isConnected
                                          ? '● Active Gemini Session (Verified)'
                                          : '○ Not Connected',
                                      style: TextStyle(
                                        color: _geminiOAuth.isConnected
                                            ? const Color(0xFF1A73E8)
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (_geminiOAuth.accounts.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Logged-in Accounts (${_geminiOAuth.accounts.length})',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _showAddGeminiAccountDialog,
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 16),
                                label: const Text('Add Account'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ..._geminiOAuth.accounts.map((acc) {
                            final isActive = acc.id == geminiCreds?.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFF1A73E8)
                                        .withValues(alpha: 0.1)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : Colors.grey.shade100),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isActive
                                      ? const Color(0xFF1A73E8)
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isActive
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 20,
                                    color: isActive
                                        ? const Color(0xFF1A73E8)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          acc.email ?? 'Gemini Account',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isActive
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          '${acc.authType == 'oauth' ? 'OAuth' : 'API Key'} • ${DateFormat('MMM d, HH:mm').format(acc.connectedAt)}',
                                          style: const TextStyle(
                                              fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isActive)
                                    TextButton(
                                      onPressed: () async {
                                        await _geminiOAuth
                                            .switchAccount(acc.id);
                                        setState(() {});
                                      },
                                      child: const Text('Use'),
                                    ),
                                  IconButton(
                                    tooltip: 'Remove account',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () async {
                                      await _geminiOAuth.removeAccount(acc.id);
                                      setState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 4),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () async {
                              await _geminiOAuth.disconnect();
                              setState(() {});
                            },
                            icon: const Icon(Icons.link_off, size: 18),
                            label: const Text('Disconnect All Gemini Accounts'),
                          ),
                        ] else ...[
                          Text(
                            'Login with any Google / Gemini account to use Gemini 2.5 Flash & Pro. Supports multiple accounts.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _geminiEmailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              labelText: 'Account Email or Name',
                              hintText: 'e.g. myname@gmail.com',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _geminiTokenController,
                            decoration: InputDecoration(
                              labelText: 'Paste Gemini API Key or OAuth Token',
                              hintText: 'AIzaSy... or ya29...',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.content_paste),
                                tooltip: 'Paste',
                                onPressed: () async {
                                  final data = await Clipboard.getData(
                                      Clipboard.kTextPlain);
                                  if (data?.text != null) {
                                    _geminiTokenController.text =
                                        data!.text!.trim();
                                    setState(() {});
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () => launchUrl(
                              Uri.parse(
                                  'https://aistudio.google.com/app/apikey'),
                              mode: LaunchMode.externalApplication,
                            ),
                            icon: const Icon(Icons.open_in_new_rounded,
                                size: 16),
                            label: const Text(
                                'Get Free Key from Google AI Studio'),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF1A73E8),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _handleImportGeminiToken,
                              icon: const Icon(Icons.login_rounded, size: 18),
                              label: const Text(
                                'Login with Gemini',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Meta AI Card
                Card(
                  elevation: 0,
                  color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFF0081FB).withValues(alpha: 0.15),
                              child: const Icon(Icons.all_inclusive,
                                  color: Color(0xFF0081FB), size: 30),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    metaAiCreds?.email ??
                                        (_metaAiOAuth.isConnected
                                            ? 'Meta AI User'
                                            : 'Meta AI (meta.ai)'),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (_metaAiOAuth.isConnected
                                              ? const Color(0xFF0081FB)
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _metaAiOAuth.isConnected
                                          ? '● Active Meta AI Session'
                                          : '○ Not Connected',
                                      style: TextStyle(
                                        color: _metaAiOAuth.isConnected
                                            ? const Color(0xFF0081FB)
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (_metaAiOAuth.accounts.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Logged-in Accounts (${_metaAiOAuth.accounts.length})',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () =>
                                    _loginMetaAiWithWebView(clearSession: true),
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 16),
                                label: const Text('Add Account'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ..._metaAiOAuth.accounts.map((acc) {
                            final isActive = acc.id == metaAiCreds?.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFF0081FB)
                                        .withValues(alpha: 0.1)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : Colors.grey.shade100),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isActive
                                      ? const Color(0xFF0081FB)
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isActive
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 20,
                                    color: isActive
                                        ? const Color(0xFF0081FB)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          acc.email ?? 'Meta AI Account',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isActive
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          'WebView Session • ${DateFormat('MMM d, HH:mm').format(acc.connectedAt)}',
                                          style: const TextStyle(
                                              fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isActive)
                                    TextButton(
                                      onPressed: () async {
                                        await _metaAiOAuth
                                            .switchAccount(acc.id);
                                        setState(() {});
                                      },
                                      child: const Text('Use'),
                                    ),
                                  IconButton(
                                    tooltip: 'Remove account',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () async {
                                      await _metaAiOAuth.removeAccount(acc.id);
                                      setState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 4),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () async {
                              await _metaAiOAuth.disconnect();
                              setState(() {});
                            },
                            icon: const Icon(Icons.link_off, size: 18),
                            label: const Text('Disconnect All Meta AI Accounts'),
                          ),
                        ] else ...[
                          Text(
                            'Login with Facebook, Instagram, or Meta account on meta.ai via WebView (supports multiple accounts).',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0081FB),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () =>
                                  _loginMetaAiWithWebView(clearSession: true),
                              icon: const Icon(Icons.public_rounded, size: 18),
                              label: const Text(
                                'Continue with Meta AI WebView',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Claude Web (claude.ai) Card (Separate from Claude Code)
                Card(
                  elevation: 0,
                  color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 26,
                              backgroundColor:
                                  const Color(0xFFB45309).withValues(alpha: 0.15),
                              child: const Icon(Icons.language_rounded,
                                  color: Color(0xFFB45309), size: 30),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    claudeWebCreds?.email ??
                                        (_claudeWebOAuth.isConnected
                                            ? 'Claude Web User'
                                            : 'Claude Web (claude.ai)'),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (_claudeWebOAuth.isConnected
                                              ? const Color(0xFFB45309)
                                              : Colors.grey)
                                          .withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      _claudeWebOAuth.isConnected
                                          ? '● Active Claude Web Session'
                                          : '○ Not Connected',
                                      style: TextStyle(
                                        color: _claudeWebOAuth.isConnected
                                            ? const Color(0xFFB45309)
                                            : Colors.grey,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (_claudeWebOAuth.accounts.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Logged-in Accounts (${_claudeWebOAuth.accounts.length})',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _loginClaudeWebWithWebView(
                                    clearSession: true),
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 16),
                                label: const Text('Add Account'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ..._claudeWebOAuth.accounts.map((acc) {
                            final isActive = acc.id == claudeWebCreds?.id;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? const Color(0xFFB45309)
                                        .withValues(alpha: 0.1)
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : Colors.grey.shade100),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isActive
                                      ? const Color(0xFFB45309)
                                      : theme.dividerColor,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isActive
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 20,
                                    color: isActive
                                        ? const Color(0xFFB45309)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          acc.email ?? 'Claude Web Account',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isActive
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          'claude.ai Web • ${DateFormat('MMM d, HH:mm').format(acc.connectedAt)}',
                                          style: const TextStyle(
                                              fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isActive)
                                    TextButton(
                                      onPressed: () async {
                                        await _claudeWebOAuth
                                            .switchAccount(acc.id);
                                        setState(() {});
                                      },
                                      child: const Text('Use'),
                                    ),
                                  IconButton(
                                    tooltip: 'Remove account',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () async {
                                      await _claudeWebOAuth
                                          .removeAccount(acc.id);
                                      setState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 4),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                            onPressed: () async {
                              await _claudeWebOAuth.disconnect();
                              setState(() {});
                            },
                            icon: const Icon(Icons.link_off, size: 18),
                            label:
                                const Text('Disconnect All Claude Web Accounts'),
                          ),
                        ] else ...[
                          Text(
                            'Login to claude.ai/new via WebView (supports multiple accounts, separate from Claude Code).',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFB45309),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: () => _loginClaudeWebWithWebView(
                                  clearSession: true),
                              icon: const Icon(Icons.public_rounded, size: 18),
                              label: const Text(
                                'Continue with Claude Web (claude.ai)',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          )
          : _activeSection == 'history'
              ? _buildChatHistoryView(theme, isDark)
              : // AI Chat (Claude, ChatGPT, DeepSeek, Perplexity, Gemini)
              Column(
            children: [
              // Provider Selector Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey.shade900 : Colors.grey.shade100,
                  border: Border(bottom: BorderSide(color: theme.dividerColor)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        avatar: Icon(
                          Icons.shield,
                          size: 16,
                          color: _selectedProvider == AiProvider.claude
                              ? Colors.white
                              : const Color(0xFFD97706),
                        ),
                        label: const Text('Claude',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.claude,
                        selectedColor: const Color(0xFFD97706),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.claude
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(() => _selectedProvider = AiProvider.claude);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.auto_awesome,
                          size: 16,
                          color: _selectedProvider == AiProvider.chatgpt
                              ? Colors.white
                              : const Color(0xFF10A37F),
                        ),
                        label: const Text('ChatGPT',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.chatgpt,
                        selectedColor: const Color(0xFF10A37F),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.chatgpt
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(() => _selectedProvider = AiProvider.chatgpt);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.psychology,
                          size: 16,
                          color: _selectedProvider == AiProvider.deepseek
                              ? Colors.white
                              : const Color(0xFF4D6BFE),
                        ),
                        label: const Text('DeepSeek',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.deepseek,
                        selectedColor: const Color(0xFF4D6BFE),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.deepseek
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(
                                () => _selectedProvider = AiProvider.deepseek);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.travel_explore,
                          size: 16,
                          color: _selectedProvider == AiProvider.perplexity
                              ? Colors.white
                              : const Color(0xFF20808D),
                        ),
                        label: const Text('Perplexity',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.perplexity,
                        selectedColor: const Color(0xFF20808D),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.perplexity
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(
                                () => _selectedProvider = AiProvider.perplexity);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.auto_awesome,
                          size: 16,
                          color: _selectedProvider == AiProvider.gemini
                              ? Colors.white
                              : const Color(0xFF1A73E8),
                        ),
                        label: const Text('Gemini',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.gemini,
                        selectedColor: const Color(0xFF1A73E8),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.gemini
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(
                                () => _selectedProvider = AiProvider.gemini);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.all_inclusive,
                          size: 16,
                          color: _selectedProvider == AiProvider.metaai
                              ? Colors.white
                              : const Color(0xFF0081FB),
                        ),
                        label: const Text('Meta AI',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.metaai,
                        selectedColor: const Color(0xFF0081FB),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.metaai
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(
                                () => _selectedProvider = AiProvider.metaai);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.language_rounded,
                          size: 16,
                          color: _selectedProvider == AiProvider.claudeWeb
                              ? Colors.white
                              : const Color(0xFFB45309),
                        ),
                        label: const Text('Claude Web',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        selected: _selectedProvider == AiProvider.claudeWeb,
                        selectedColor: const Color(0xFFB45309),
                        labelStyle: TextStyle(
                          color: _selectedProvider == AiProvider.claudeWeb
                              ? Colors.white
                              : null,
                        ),
                        onSelected: (selected) {
                          if (selected) {
                            setState(
                                () => _selectedProvider = AiProvider.claudeWeb);
                          }
                        },
                      ),
                      const SizedBox(width: 14),
                      if (_selectedProvider == AiProvider.claude ||
                          _selectedProvider == AiProvider.deepseek ||
                          _selectedProvider == AiProvider.perplexity ||
                          _selectedProvider == AiProvider.gemini)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Thinking', style: TextStyle(fontSize: 11)),
                            const SizedBox(width: 4),
                            Switch(
                              value: _enableThinking,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              onChanged: (val) =>
                                  setState(() => _enableThinking = val),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),

              // Model Selector Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161616) : Colors.grey.shade50,
                  border: Border(bottom: BorderSide(color: theme.dividerColor)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune,
                        size: 16,
                        color: _getProviderColor(),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 145),
                        child: DropdownButtonHideUnderline(
                        child: _selectedProvider == AiProvider.claude
                            ? DropdownButton<String>(
                                value: _selectedClaudeModel,
                                isDense: true,
                                isExpanded: true,
                                items: ClaudeChatService.availableModels.map((m) {
                                  String label = m;
                                  if (m == ClaudeChatService.defaultModel) {
                                    label = '$m (Default)';
                                  } else if (m.contains('fable')) {
                                    label = '$m (Credits Required)';
                                  }
                                  return DropdownMenuItem(
                                    value: m,
                                    child: Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight:
                                            m == ClaudeChatService.defaultModel
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedClaudeModel = val);
                                  }
                                },
                              )
                            : (_selectedProvider == AiProvider.chatgpt
                                ? DropdownButton<String>(
                                    value: _selectedChatGptModel,
                                    isDense: true,
                                    isExpanded: true,
                                    items: ChatGptChatService.availableModels.map((m) {
                                      final info = ChatGptChatService.modelInfo[m];
                                      final displayName = info?.$1 ?? m;
                                      return DropdownMenuItem(
                                        value: m,
                                        child: Text(
                                          m == ChatGptChatService.defaultModel
                                              ? '$displayName (Default)'
                                              : displayName,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight:
                                                m == ChatGptChatService.defaultModel
                                                    ? FontWeight.bold
                                                    : FontWeight.normal,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      );
                                    }).toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        setState(() => _selectedChatGptModel = val);
                                      }
                                    },
                                  )
                                : (_selectedProvider == AiProvider.deepseek
                                        ? DropdownButton<String>(
                                            value: _selectedDeepSeekModel,
                                            isDense: true,
                                            isExpanded: true,
                                            items: DeepSeekChatService.availableModels.map((m) {
                                              final info = DeepSeekChatService.modelInfo[m];
                                              final displayName = info?.$1 ?? m;
                                              return DropdownMenuItem(
                                                value: m,
                                                child: Text(
                                                  m == DeepSeekChatService.defaultModel
                                                      ? '$displayName (Default)'
                                                      : displayName,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        m == DeepSeekChatService.defaultModel
                                                            ? FontWeight.bold
                                                            : FontWeight.normal,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              );
                                            }).toList(),
                                            onChanged: (val) {
                                              if (val != null) {
                                                setState(() => _selectedDeepSeekModel = val);
                                              }
                                            },
                                          )
                                        : (_selectedProvider == AiProvider.perplexity
                                            ? DropdownButton<String>(
                                                value: _selectedPerplexityModel,
                                                isDense: true,
                                                isExpanded: true,
                                                items: PerplexityChatService.availableModels.map((m) {
                                                  final info = PerplexityChatService.modelInfo[m];
                                                  final displayName = info?.$1 ?? m;
                                                  return DropdownMenuItem(
                                                    value: m,
                                                    child: Text(
                                                      m == PerplexityChatService.defaultModel
                                                          ? '$displayName (Default)'
                                                          : displayName,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            m == PerplexityChatService.defaultModel
                                                                ? FontWeight.bold
                                                                : FontWeight.normal,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  );
                                                }).toList(),
                                                onChanged: (val) {
                                                  if (val != null) {
                                                    setState(() => _selectedPerplexityModel = val);
                                                  }
                                                },
                                              )
                                            : (_selectedProvider == AiProvider.metaai
                                                ? DropdownButton<String>(
                                                    value: _selectedMetaAiModel,
                                                    isDense: true,
                                                    isExpanded: true,
                                                    items: MetaAiChatService.availableModels.map((m) {
                                                      final info = MetaAiChatService.modelInfo[m];
                                                      final displayName = info?.$1 ?? m;
                                                      return DropdownMenuItem(
                                                        value: m,
                                                        child: Text(
                                                          displayName,
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight: m == MetaAiChatService.defaultModel
                                                                ? FontWeight.bold
                                                                : FontWeight.normal,
                                                          ),
                                                          overflow: TextOverflow.ellipsis,
                                                        ),
                                                      );
                                                    }).toList(),
                                                    onChanged: (val) {
                                                      if (val != null) {
                                                        setState(() => _selectedMetaAiModel = val);
                                                      }
                                                    },
                                                  )
                                                : (_selectedProvider == AiProvider.claudeWeb
                                                    ? DropdownButton<String>(
                                                        value: _selectedClaudeWebModel,
                                                        isDense: true,
                                                        isExpanded: true,
                                                        items: ClaudeWebChatService.availableModels.map((m) {
                                                          final info = ClaudeWebChatService.modelInfo[m];
                                                          final displayName = info?.$1 ?? m;
                                                          return DropdownMenuItem(
                                                            value: m,
                                                            child: Text(
                                                              displayName,
                                                              style: TextStyle(
                                                                fontSize: 12,
                                                                fontWeight: m == ClaudeWebChatService.defaultModel
                                                                    ? FontWeight.bold
                                                                    : FontWeight.normal,
                                                              ),
                                                              overflow: TextOverflow.ellipsis,
                                                            ),
                                                          );
                                                        }).toList(),
                                                        onChanged: (val) {
                                                          if (val != null) {
                                                            setState(() => _selectedClaudeWebModel = val);
                                                          }
                                                        },
                                                      )
                                                    : DropdownButton<String>(
                                                value: _selectedGeminiModel,
                                                isDense: true,
                                                isExpanded: true,
                                                items: GeminiChatService.availableModels.map((m) {
                                                  final info = GeminiChatService.modelInfo[m];
                                                  final displayName = info?.$1 ?? m;
                                                  return DropdownMenuItem(
                                                    value: m,
                                                    child: Text(
                                                      m == GeminiChatService.defaultModel
                                                          ? '$displayName (Recommended)'
                                                          : displayName,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            m == GeminiChatService.defaultModel
                                                                ? FontWeight.bold
                                                                : FontWeight.normal,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  );
                                                }).toList(),
                                                onChanged: (val) {
                                                  if (val != null) {
                                                    setState(() => _selectedGeminiModel = val);
                                                  }
                                                },
                                              )))))
                                          ),
                      ),
                    ),
                    if (_selectedProvider == AiProvider.claudeWeb) ...[
                      const SizedBox(width: 6),
                      PopupMenuButton<String>(
                        tooltip: 'Switch or Add Claude Web Account',
                        onSelected: (value) async {
                          if (value == '__add__') {
                            await _loginClaudeWebWithWebView(clearSession: true);
                          } else {
                            await _claudeWebOAuth.switchAccount(value);
                            setState(() {});
                          }
                        },
                        itemBuilder: (context) => [
                          ..._claudeWebOAuth.accounts.map((acc) {
                            final isCurrent = acc.id == claudeWebCreds?.id;
                            return PopupMenuItem<String>(
                              value: acc.id,
                              child: Row(
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 16,
                                    color: isCurrent
                                        ? const Color(0xFFB45309)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      acc.email ?? 'Claude Web Account',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isCurrent
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            value: '__add__',
                            child: Row(
                              children: [
                                Icon(Icons.person_add_alt_1_rounded,
                                    size: 16, color: Color(0xFFB45309)),
                                SizedBox(width: 8),
                                Text('Add Claude Web Account',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFB45309))),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFB45309)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFB45309)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.account_circle,
                                  size: 14, color: Color(0xFFB45309)),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 85),
                                child: Text(
                                  claudeWebCreds?.email ?? 'Add Account',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down,
                                  size: 16, color: Color(0xFFB45309)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_selectedProvider == AiProvider.metaai) ...[
                      const SizedBox(width: 6),
                      PopupMenuButton<String>(
                        tooltip: 'Switch or Add Meta AI Account',
                        onSelected: (value) async {
                          if (value == '__add__') {
                            await _loginMetaAiWithWebView(clearSession: true);
                          } else {
                            await _metaAiOAuth.switchAccount(value);
                            setState(() {});
                          }
                        },
                        itemBuilder: (context) => [
                          ..._metaAiOAuth.accounts.map((acc) {
                            final isCurrent = acc.id == metaAiCreds?.id;
                            return PopupMenuItem<String>(
                              value: acc.id,
                              child: Row(
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 16,
                                    color: isCurrent
                                        ? const Color(0xFF0081FB)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      acc.email ?? 'Meta AI Account',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isCurrent
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            value: '__add__',
                            child: Row(
                              children: [
                                Icon(Icons.person_add_alt_1_rounded,
                                    size: 16, color: Color(0xFF0081FB)),
                                SizedBox(width: 8),
                                Text('Add Meta AI Account',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0081FB))),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0081FB)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF0081FB)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.account_circle,
                                  size: 14, color: Color(0xFF0081FB)),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 85),
                                child: Text(
                                  metaAiCreds?.email ?? 'Add Account',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0081FB),
                                  ),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down,
                                  size: 16, color: Color(0xFF0081FB)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_selectedProvider == AiProvider.chatgpt) ...[
                      const SizedBox(width: 6),
                      PopupMenuButton<String>(
                        tooltip: 'Switch or Add ChatGPT Account',
                        onSelected: (value) async {
                          if (value == '__add__') {
                            await _loginChatGptWithWebView(clearSession: true);
                          } else {
                            await _chatGptOAuth.switchAccount(value);
                            setState(() {});
                          }
                        },
                        itemBuilder: (context) => [
                          ..._chatGptOAuth.accounts.map((acc) {
                            final isCurrent = acc.id == gptCreds?.id;
                            return PopupMenuItem<String>(
                              value: acc.id,
                              child: Row(
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 16,
                                    color: isCurrent
                                        ? const Color(0xFF10A37F)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      acc.email ?? 'ChatGPT Account',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isCurrent
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            value: '__add__',
                            child: Row(
                              children: [
                                Icon(Icons.person_add_alt_1_rounded,
                                    size: 16, color: Color(0xFF10A37F)),
                                SizedBox(width: 8),
                                Text('Add ChatGPT Account',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF10A37F))),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10A37F)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF10A37F)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.account_circle,
                                  size: 14, color: Color(0xFF10A37F)),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 85),
                                child: Text(
                                  gptCreds?.email ?? 'Add Account',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF10A37F),
                                  ),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down,
                                  size: 16, color: Color(0xFF10A37F)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_selectedProvider == AiProvider.deepseek) ...[
                      const SizedBox(width: 6),
                      PopupMenuButton<String>(
                        tooltip: 'Switch or Add DeepSeek Account',
                        onSelected: (value) async {
                          if (value == '__add__') {
                            await _showAddDeepSeekAccountDialog();
                          } else {
                            await _deepSeekOAuth.switchAccount(value);
                            setState(() {});
                          }
                        },
                        itemBuilder: (context) => [
                          ..._deepSeekOAuth.accounts.map((acc) {
                            final isCurrent = acc.id == deepSeekCreds?.id;
                            return PopupMenuItem<String>(
                              value: acc.id,
                              child: Row(
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 16,
                                    color: isCurrent
                                        ? const Color(0xFF4D6BFE)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      acc.email ?? 'DeepSeek Account',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isCurrent
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            value: '__add__',
                            child: Row(
                              children: [
                                Icon(Icons.person_add_alt_1_rounded,
                                    size: 16, color: Color(0xFF4D6BFE)),
                                SizedBox(width: 8),
                                Text('Add DeepSeek Account',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF4D6BFE))),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF4D6BFE)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF4D6BFE)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.account_circle,
                                  size: 14, color: Color(0xFF4D6BFE)),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 85),
                                child: Text(
                                  deepSeekCreds?.email ?? 'Add Account',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF4D6BFE),
                                  ),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down,
                                  size: 16, color: Color(0xFF4D6BFE)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_selectedProvider == AiProvider.gemini) ...[
                      const SizedBox(width: 6),
                      PopupMenuButton<String>(
                        tooltip: 'Switch or Add Gemini Account',
                        onSelected: (value) async {
                          if (value == '__add__') {
                            await _showAddGeminiAccountDialog();
                          } else {
                            await _geminiOAuth.switchAccount(value);
                            setState(() {});
                          }
                        },
                        itemBuilder: (context) => [
                          ..._geminiOAuth.accounts.map((acc) {
                            final isCurrent = acc.id == geminiCreds?.id;
                            return PopupMenuItem<String>(
                              value: acc.id,
                              child: Row(
                                children: [
                                  Icon(
                                    isCurrent
                                        ? Icons.check_circle
                                        : Icons.account_circle_outlined,
                                    size: 16,
                                    color: isCurrent
                                        ? const Color(0xFF1A73E8)
                                        : Colors.grey,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      acc.email ?? 'Gemini Account',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isCurrent
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          const PopupMenuDivider(),
                          const PopupMenuItem<String>(
                            value: '__add__',
                            child: Row(
                              children: [
                                Icon(Icons.person_add_alt_1_rounded,
                                    size: 16, color: Color(0xFF1A73E8)),
                                SizedBox(width: 8),
                                Text('Add Gemini Account',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF1A73E8))),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A73E8)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF1A73E8)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.account_circle,
                                  size: 14, color: Color(0xFF1A73E8)),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 85),
                                child: Text(
                                  geminiCreds?.email ?? 'Add Account',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF1A73E8),
                                  ),
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down,
                                  size: 16, color: Color(0xFF1A73E8)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        setState(() {
                          _autoSpeakEnabled = !_autoSpeakEnabled;
                          _voiceChatService.setAutoSpeak(_autoSpeakEnabled);
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _autoSpeakEnabled
                                  ? 'Voice Mode ON: ChatGPT/AI will speak answers aloud'
                                  : 'Voice Mode OFF: Silent text mode',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _autoSpeakEnabled
                              ? _getProviderColor().withValues(alpha: 0.15)
                              : (isDark
                                  ? Colors.grey.shade900
                                  : Colors.grey.shade200),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _autoSpeakEnabled
                                ? _getProviderColor()
                                : theme.dividerColor,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _autoSpeakEnabled
                                  ? Icons.record_voice_over_rounded
                                  : Icons.voice_over_off_rounded,
                              size: 15,
                              color: _autoSpeakEnabled
                                  ? _getProviderColor()
                                  : theme.hintColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Voice',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _autoSpeakEnabled
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: _autoSpeakEnabled
                                    ? _getProviderColor()
                                    : theme.hintColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Voice Selector Dropdown
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.dividerColor),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: VoiceChatService.availableVoices.contains(_selectedVoice)
                              ? _selectedVoice
                              : VoiceChatService.availableVoices.first,
                          isDense: true,
                          items: VoiceChatService.availableVoices.map((v) {
                            return DropdownMenuItem<String>(
                              value: v,
                              child: Text(
                                v[0].toUpperCase() + v.substring(1),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _selectedVoice = val);
                              _voiceChatService.setVoiceProfile(val);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Simple Phone Call Icon Button
                    IconButton(
                      tooltip: 'Voice Call',
                      onPressed: _openLiveVoiceCall,
                      icon: Icon(
                        Icons.call_rounded,
                        color: _getProviderColor(),
                        size: 22,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                ),
              ),

              // Search inside chat
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                child: TextField(
                  controller: _chatSearchController,
                  onChanged: (val) =>
                      setState(() => _chatSearchQuery = val.trim().toLowerCase()),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search in chat...',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: _chatSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _chatSearchController.clear();
                              setState(() => _chatSearchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor:
                        isDark ? Colors.grey.shade900 : Colors.grey.shade100,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),

              // Messages List
              Expanded(
                child: _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _selectedProvider == AiProvider.claude
                                    ? Icons.shield_outlined
                                    : (_selectedProvider == AiProvider.chatgpt
                                        ? Icons.auto_awesome
                                        : (_selectedProvider == AiProvider.deepseek
                                            ? Icons.psychology
                                            : Icons.travel_explore)),
                                size: 48,
                                color: _getProviderColor(),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _selectedProvider == AiProvider.claude
                                    ? 'Chat with Claude'
                                    : (_selectedProvider == AiProvider.chatgpt
                                        ? 'Chat with ChatGPT'
                                        : (_selectedProvider == AiProvider.deepseek
                                            ? 'Chat with DeepSeek'
                                            : 'Chat with Perplexity AI')),
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _selectedProvider == AiProvider.claude
                                    ? 'Authenticated via Claude Code 2.1.318 Wire Protocol'
                                    : (_selectedProvider == AiProvider.chatgpt
                                        ? 'Connected to OpenAI Codex Subscription Responses API'
                                        : (_selectedProvider == AiProvider.deepseek
                                            ? 'Connected to DeepSeek Free Web Wire Protocol (R1 & V3)'
                                            : 'Connected to Perplexity Sonar Reasoning & Live Web Search')),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall,
                              ),
                              const SizedBox(height: 18),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  ActionChip(
                                    label: const Text('Say Hello'),
                                    onPressed: () => _sendMessage(
                                        _selectedProvider == AiProvider.claude
                                            ? 'Hello Claude! Introduce yourself.'
                                            : 'Hello ChatGPT! Introduce yourself.'),
                                  ),
                                  ActionChip(
                                    label: const Text('Write Code Snippet'),
                                    onPressed: () => _sendMessage(
                                        'Write a Flutter counter app with an animated button.'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : Builder(
                        builder: (context) {
                          final displayedMessages = _chatSearchQuery.isEmpty
                              ? _messages
                              : _messages
                                  .where((m) => m.content
                                      .toLowerCase()
                                      .contains(_chatSearchQuery))
                                  .toList();
                          if (displayedMessages.isEmpty) {
                            return Center(
                              child: Text(
                                'No messages matching "$_chatSearchQuery"',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: Colors.grey,
                                ),
                              ),
                            );
                          }
                          return ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: displayedMessages.length,
                            itemBuilder: (context, index) {
                              final msg = displayedMessages[index];
                          final isUser = msg.role == 'user';
                          final isError = msg.role == 'error';

                          if (isError) {
                            return Container(
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.red.shade50
                                    .withValues(alpha: isDark ? 0.15 : 0.9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.red.shade300),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.error_outline,
                                      color: Colors.red, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      msg.content,
                                      style: const TextStyle(
                                          color: Colors.red, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6.0),
                            child: Column(
                              crossAxisAlignment: isUser
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              children: [
                                // Thinking expander for Claude (if present)
                                if (!isUser && msg.thinking.isNotEmpty)
                                  Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.grey.shade900
                                          : Colors.grey.shade100,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: theme.dividerColor),
                                    ),
                                    child: Text(
                                      'Thinking:\n${msg.thinking}',
                                      style: TextStyle(
                                        fontStyle: FontStyle.italic,
                                        fontSize: 11,
                                        color: theme.hintColor,
                                      ),
                                    ),
                                  ),

                                Container(
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.of(context).size.width * 0.82,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: isUser
                                        ? _getProviderColor()
                                        : (isDark
                                            ? Colors.grey.shade800
                                            : Colors.grey.shade200),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: SelectableText(
                                    msg.content.isEmpty && msg.isStreaming
                                        ? (_selectedProvider == AiProvider.claude
                                            ? 'Claude is thinking...'
                                            : (_selectedProvider == AiProvider.deepseek
                                                ? 'DeepSeek is thinking...'
                                                : (_selectedProvider == AiProvider.perplexity
                                                    ? 'Perplexity is searching & reasoning...'
                                                    : (_selectedProvider == AiProvider.gemini
                                                        ? 'Google Gemini is generating...'
                                                        : 'ChatGPT is generating...'))))
                                        : msg.content,
                                    style: TextStyle(
                                      color: isUser
                                          ? Colors.white
                                          : (isDark
                                              ? Colors.white
                                              : Colors.black87),
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                if (msg.imageUrls.isNotEmpty)
                                  _buildImageGallery(msg.imageUrls, isDark),
                                if (!isUser &&
                                    msg.content.isNotEmpty &&
                                    !msg.isStreaming) ...[
                                  const SizedBox(height: 4),
                                  ValueListenableBuilder<String?>(
                                    valueListenable:
                                        _voiceChatService.currentlySpeakingNotifier,
                                    builder: (context, speakingText, _) {
                                      final isThisSpeaking =
                                          speakingText == msg.content;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(16),
                                        onTap: () {
                                          if (isThisSpeaking) {
                                            _voiceChatService.stopSpeaking();
                                          } else {
                                            _playAssistantVoice(msg);
                                          }
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 3),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                isThisSpeaking
                                                    ? Icons.stop_circle_rounded
                                                    : Icons.volume_up_rounded,
                                                size: 16,
                                                color: isThisSpeaking
                                                    ? Colors.redAccent
                                                    : _getProviderColor(),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                isThisSpeaking
                                                    ? 'Stop Voice'
                                                    : (_selectedProvider ==
                                                            AiProvider.chatgpt
                                                        ? 'Listen Voice ($_selectedVoice)'
                                                        : 'Listen Voice'),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: isThisSpeaking
                                                      ? Colors.redAccent
                                                      : _getProviderColor(),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
              ),

              // Animated ChatGPT Voice Orb Active Banner
              AnimatedBuilder(
                animation: Listenable.merge([
                  _voiceChatService.isListeningNotifier,
                  _voiceChatService.isPlayingNotifier,
                  _voiceChatService.liveWordsNotifier,
                ]),
                builder: (context, _) {
                  final isListening = _voiceChatService.isListening;
                  final isPlaying = _voiceChatService.isPlaying;
                  final liveWords = _voiceChatService.liveWordsNotifier.value;

                  if (!isListening && !isPlaying && !_isFetchingVoiceAudio) {
                    return const SizedBox.shrink();
                  }

                  String statusText = '';
                  if (isListening) {
                    statusText = liveWords.isNotEmpty
                        ? liveWords
                        : 'Listening to your voice...';
                  } else if (_isFetchingVoiceAudio) {
                    statusText = 'Loading ChatGPT Native Voice ($_selectedVoice)...';
                  } else if (isPlaying) {
                    statusText = 'ChatGPT is speaking ($_selectedVoice)...';
                  }

                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        vertical: 14, horizontal: 20),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF0FDF4),
                      border: Border(
                        top: BorderSide(
                          color: _getProviderColor().withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                    child: Center(
                      child: ChatGptVoiceOrb(
                        isListening: isListening,
                        isPlaying: isPlaying,
                        statusText: statusText,
                        onTap: () {
                          if (isListening) {
                            _voiceChatService.stopListening();
                          } else if (isPlaying) {
                            _voiceChatService.stopSpeaking();
                          }
                        },
                      ),
                    ),
                  );
                },
              ),

              // Chat Input Bar (Text input with Mic & Send inside on the right)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.scaffoldBackgroundColor,
                  border: Border(top: BorderSide(color: theme.dividerColor)),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey.shade900 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.6),
                    ),
                  ),
                  padding: const EdgeInsets.only(left: 14, right: 6, top: 4, bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _promptController,
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(
                            hintText: _selectedProvider == AiProvider.claude
                                ? 'Ask Claude something...'
                                : (_selectedProvider == AiProvider.chatgpt
                                    ? 'Ask ChatGPT (Codex)...'
                                    : (_selectedProvider == AiProvider.deepseek
                                        ? 'Ask DeepSeek something...'
                                        : (_selectedProvider == AiProvider.perplexity
                                            ? 'Search & ask Perplexity with citations...'
                                            : (_selectedProvider == AiProvider.metaai
                                                ? 'Ask Meta AI (Llama)...'
                                                : (_selectedProvider == AiProvider.claudeWeb
                                                    ? 'Ask Claude Web (claude.ai)...'
                                                    : 'Ask Google Gemini (Flash / Pro)...'))))),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 10),
                          ),
                          onSubmitted: (_) => _sendMessage(),
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: _voiceChatService.isListeningNotifier,
                        builder: (context, isListening, _) {
                          return IconButton(
                            tooltip: isListening
                                ? 'Listening... Tap to stop'
                                : 'Tap to speak',
                            icon: Icon(
                              isListening
                                  ? Icons.mic
                                  : Icons.mic_none_rounded,
                              color: isListening
                                  ? Colors.redAccent
                                  : _getProviderColor(),
                            ),
                            onPressed: _toggleVoiceListening,
                          );
                        },
                      ),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: _getProviderColor(),
                        ),
                        icon: _isSending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.send_rounded, color: Colors.white),
                        onPressed: _isSending ? null : () => _sendMessage(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _activeSection == 'history' ? 1 : 0,
        onDestinationSelected: (idx) {
          setState(() {
            _activeSection = idx == 1 ? 'history' : 'chats';
          });
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Badge(
              label: Text('${_chatSessions.length}'),
              child: const Icon(Icons.forum_outlined),
            ),
            selectedIcon: Badge(
              label: Text('${_chatSessions.length}'),
              child: const Icon(Icons.forum),
            ),
            label: 'All Chats',
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationDrawer(ThemeData theme, bool isDark) {
    final connectedCount = [
      widget.oauthService.isConnected,
      _chatGptOAuth.isConnected,
      _deepSeekOAuth.isConnected,
      _perplexityOAuth.isConnected,
      _geminiOAuth.isConnected,
    ].where((c) => c).length;

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: theme.colorScheme.primary,
                        child: const Icon(Icons.auto_awesome, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Gravity AI',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '$connectedCount / 5 Providers Connected',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.shield_outlined),
              title: const Text('Login / OAuth & Auth'),
              subtitle: const Text('Connect Claude, ChatGPT, DeepSeek, Gemini'),
              selected: _activeSection == 'auth',
              onTap: () {
                Navigator.pop(context);
                setState(() => _activeSection = 'auth');
              },
            ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('Chats'),
              subtitle: Text('${_chatSessions.length} active conversation(s)'),
              selected: _activeSection == 'chats' || _activeSection == 'history',
              onTap: () {
                Navigator.pop(context);
                setState(() => _activeSection = 'chats');
              },
            ),
            ListTile(
              leading: const Icon(Icons.add_comment_outlined),
              title: const Text('New Chat'),
              onTap: () {
                Navigator.pop(context);
                _startNewChat();
              },
            ),
            const Spacer(),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Colors.redAccent),
              title: const Text(
                'Disconnect All',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: () {
                Navigator.pop(context);
                _handleDisconnect();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildChatHistoryView(ThemeData theme, bool isDark) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Your Chats (${_chatSessions.length})',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _startNewChat,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New Chat'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: _chatSessions.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final session = _chatSessions[index];
              final isSelected = index == _activeSessionIndex;
              return Card(
                elevation: 0,
                color: isSelected
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.dividerColor,
                  ),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        theme.colorScheme.primary.withValues(alpha: 0.14),
                    child: Icon(
                      Icons.chat_bubble_outline,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  title: Text(
                    session.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${session.messages.length} messages • ${session.provider.name.toUpperCase()}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: _chatSessions.length > 1
                      ? IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () {
                            setState(() {
                              _chatSessions.removeAt(index);
                              if (_activeSessionIndex >= _chatSessions.length) {
                                _activeSessionIndex = _chatSessions.length - 1;
                              }
                            });
                          },
                        )
                      : null,
                  onTap: () {
                    setState(() {
                      _activeSessionIndex = index;
                      _selectedProvider = session.provider;
                      _activeSection = 'chats';
                    });
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildImageGallery(List<String> imageUrls, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width * 0.88,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, size: 15, color: _getProviderColor()),
                const SizedBox(width: 6),
                Text(
                  'Perplexity Official Media (${imageUrls.length})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _getProviderColor(),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 200,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: imageUrls.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (ctx, imgIdx) {
                final url = imageUrls[imgIdx];
                return GestureDetector(
                  onTap: () => _showFullImageDialog(url),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      children: [
                        Image.network(
                          url,
                          width: 200,
                          height: 200,
                          fit: BoxFit.cover,
                          loadingBuilder: (c, child, progress) {
                            if (progress == null) return child;
                            return Container(
                              width: 200,
                              height: 200,
                              color: isDark
                                  ? Colors.grey.shade900
                                  : Colors.grey.shade200,
                              child: const Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ),
                            );
                          },
                          errorBuilder: (c, err, stack) {
                            return Container(
                              width: 200,
                              height: 200,
                              color: isDark
                                  ? Colors.grey.shade900
                                  : Colors.grey.shade200,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.broken_image_rounded,
                                      color: isDark ? Colors.white38 : Colors.black38),
                                  const SizedBox(height: 4),
                                  const Text('Media unavailable',
                                      style: TextStyle(fontSize: 10, color: Colors.grey)),
                                ],
                              ),
                            );
                          },
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.fullscreen, color: Colors.white, size: 16),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showFullImageDialog(String imageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  loadingBuilder: (c, child, progress) {
                    if (progress == null) return child;
                    return const Center(child: CircularProgressIndicator());
                  },
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Animated Voice Orb widget mimicking the ChatGPT Voice mode
class ChatGptVoiceOrb extends StatefulWidget {
  final bool isListening;
  final bool isPlaying;
  final VoidCallback onTap;
  final String statusText;

  const ChatGptVoiceOrb({
    super.key,
    required this.isListening,
    required this.isPlaying,
    required this.onTap,
    this.statusText = '',
  });

  @override
  State<ChatGptVoiceOrb> createState() => _ChatGptVoiceOrbState();
}

class _ChatGptVoiceOrbState extends State<ChatGptVoiceOrb>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _scaleAnimation = Tween<double>(begin: 0.94, end: 1.10).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.isListening || widget.isPlaying;
    return GestureDetector(
      onTap: widget.onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _scaleAnimation,
            builder: (context, child) {
              final scale = active ? _scaleAnimation.value : 1.0;
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: active
                            ? (widget.isListening
                                ? const Color(0xFF2563EB).withValues(alpha: 0.55)
                                : const Color(0xFF00A67E).withValues(alpha: 0.55))
                            : Colors.blue.withValues(alpha: 0.2),
                        blurRadius: active ? 28 : 12,
                        spreadRadius: active ? 6 : 2,
                      ),
                    ],
                    gradient: const RadialGradient(
                      center: Alignment(-0.2, -0.3),
                      radius: 0.85,
                      colors: [
                        Color(0xFFE0F2FE),
                        Color(0xFF38BDF8),
                        Color(0xFF2563EB),
                        Color(0xFF1D4ED8),
                      ],
                      stops: [0.0, 0.35, 0.75, 1.0],
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      widget.isListening
                          ? Icons.mic
                          : (widget.isPlaying
                              ? Icons.volume_up_rounded
                              : Icons.graphic_eq_rounded),
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                ),
              );
            },
          ),
          if (widget.statusText.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              widget.statusText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2563EB),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
