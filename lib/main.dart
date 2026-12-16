import 'package:flutter/material.dart';
import 'screens/connected_screen.dart';
import 'screens/login_screen.dart';
import 'services/claude_oauth_service.dart';
import 'services/chatgpt_oauth_service.dart';
import 'services/deepseek_oauth_service.dart';
import 'services/perplexity_oauth_service.dart';
import 'services/gemini_oauth_service.dart';
import 'services/metaai_oauth_service.dart';
import 'services/claude_web_oauth_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final claudeOAuth = ClaudeOAuthService();
  await claudeOAuth.initialize();

  final chatGptOAuth = ChatGptOAuthService();
  await chatGptOAuth.initialize();

  final deepSeekOAuth = DeepSeekOAuthService();
  await deepSeekOAuth.initialize();

  final perplexityOAuth = PerplexityOAuthService();
  await perplexityOAuth.initialize();

  final geminiOAuth = GeminiOAuthService();
  await geminiOAuth.initialize();

  final metaAiOAuth = MetaAiOAuthService();
  await metaAiOAuth.initialize();

  final claudeWebOAuth = ClaudeWebOAuthService();
  await claudeWebOAuth.initialize();

  runApp(GravityClaudeApp(
    claudeOAuthService: claudeOAuth,
    chatGptOAuthService: chatGptOAuth,
    deepSeekOAuthService: deepSeekOAuth,
    perplexityOAuthService: perplexityOAuth,
    geminiOAuthService: geminiOAuth,
    metaAiOAuthService: metaAiOAuth,
    claudeWebOAuthService: claudeWebOAuth,
  ));
}

class GravityClaudeApp extends StatefulWidget {
  final ClaudeOAuthService claudeOAuthService;
  final ChatGptOAuthService chatGptOAuthService;
  final DeepSeekOAuthService deepSeekOAuthService;
  final PerplexityOAuthService perplexityOAuthService;
  final GeminiOAuthService geminiOAuthService;
  final MetaAiOAuthService metaAiOAuthService;
  final ClaudeWebOAuthService claudeWebOAuthService;

  const GravityClaudeApp({
    super.key,
    required this.claudeOAuthService,
    required this.chatGptOAuthService,
    required this.deepSeekOAuthService,
    required this.perplexityOAuthService,
    required this.geminiOAuthService,
    required this.metaAiOAuthService,
    required this.claudeWebOAuthService,
  });

  @override
  State<GravityClaudeApp> createState() => _GravityClaudeAppState();
}

class _GravityClaudeAppState extends State<GravityClaudeApp> {
  late bool _isConnected;

  @override
  void initState() {
    super.initState();
    _isConnected = widget.claudeOAuthService.isConnected ||
        widget.chatGptOAuthService.isConnected ||
        widget.deepSeekOAuthService.isConnected ||
        widget.perplexityOAuthService.isConnected ||
        widget.geminiOAuthService.isConnected ||
        widget.metaAiOAuthService.isConnected ||
        widget.claudeWebOAuthService.isConnected;
  }

  void _refreshAuthState() {
    setState(() {
      _isConnected = widget.claudeOAuthService.isConnected ||
          widget.chatGptOAuthService.isConnected ||
          widget.deepSeekOAuthService.isConnected ||
          widget.perplexityOAuthService.isConnected ||
          widget.geminiOAuthService.isConnected ||
          widget.metaAiOAuthService.isConnected ||
          widget.claudeWebOAuthService.isConnected;
    });
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFFD97706); // Warm Claude Amber / Terracotta
    final colorSchemeLight = ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.light,
    );
    final colorSchemeDark = ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.dark,
    );

    return MaterialApp(
      title: 'Gravity AI Login (Claude, ChatGPT & DeepSeek)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorSchemeLight,
        scaffoldBackgroundColor: const Color(0xFFFBFBFB),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: Color(0xFF1E1E1E),
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
          iconTheme: IconThemeData(color: Color(0xFF1E1E1E)),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: colorSchemeDark,
        scaffoldBackgroundColor: const Color(0xFF121212),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
          iconTheme: IconThemeData(color: Colors.white),
        ),
      ),
      themeMode: ThemeMode.system,
      home: _isConnected
          ? ConnectedScreen(
              oauthService: widget.claudeOAuthService,
              chatGptOAuthService: widget.chatGptOAuthService,
              deepSeekOAuthService: widget.deepSeekOAuthService,
              perplexityOAuthService: widget.perplexityOAuthService,
              geminiOAuthService: widget.geminiOAuthService,
              metaAiOAuthService: widget.metaAiOAuthService,
              claudeWebOAuthService: widget.claudeWebOAuthService,
              onLogout: _refreshAuthState,
            )
          : LoginScreen(
              oauthService: widget.claudeOAuthService,
              chatGptOAuthService: widget.chatGptOAuthService,
              geminiOAuthService: widget.geminiOAuthService,
              deepSeekOAuthService: widget.deepSeekOAuthService,
              metaAiOAuthService: widget.metaAiOAuthService,
              claudeWebOAuthService: widget.claudeWebOAuthService,
              onLoginSuccess: _refreshAuthState,
            ),
    );
  }
}
