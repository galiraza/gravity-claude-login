import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/credentials.dart';

/// Service implementing OAuth + PKCE for ChatGPT accounts via OpenAI Auth (Codex wire contract).
class ChatGptOAuthService {
  static const String clientId = 'app_EMoamEEZ73f0CkXaXp7hrann';
  static const String authorizeUrl = 'https://auth.openai.com/oauth/authorize';
  static const String redirectUri = 'http://localhost:1455/auth/callback';
  static const String tokenUrl = 'https://auth.openai.com/oauth/token';
  static const String scopes = 'openid profile email offline_access';

  static const String _credsKey = 'chatgpt_creds';
  static const String _accountsKey = 'chatgpt_accounts_list';
  static const String _activeAccountIdKey = 'chatgpt_active_account_id';
  static const String _pendingKey = 'chatgpt_pending_oauth';
  static const int refreshSkewMs = 10 * 60 * 1000; // 10 minutes

  final List<ChatGptCredentials> _accounts = [];
  String? _activeAccountId;
  Completer<void>? _refreshLock;

  List<ChatGptCredentials> get accounts => List.unmodifiable(_accounts);
  String? get activeAccountId => _activeAccountId;

  ChatGptCredentials? get activeAccount {
    if (_accounts.isEmpty) return null;
    if (_activeAccountId != null) {
      for (final acc in _accounts) {
        if (acc.id == _activeAccountId) return acc;
      }
    }
    return _accounts.first;
  }

  ChatGptCredentials? get credentials => activeAccount;
  bool get isConnected =>
      activeAccount != null && !activeAccount!.isRefreshTokenExpired();

  /// Initialize service and load saved credentials from persistent storage or local Codex
  Future<ChatGptCredentials?> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _accounts.clear();

    final rawList = prefs.getString(_accountsKey);
    if (rawList != null) {
      try {
        final decoded = jsonDecode(rawList);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _accounts.add(ChatGptCredentials.fromJson(item));
            }
          }
        }
      } catch (e) {
        await prefs.remove(_accountsKey);
      }
    }

    _activeAccountId = prefs.getString(_activeAccountIdKey);

    // Migrate legacy single credential if present
    if (_accounts.isEmpty) {
      final raw = prefs.getString(_credsKey);
      if (raw != null) {
        try {
          final legacy =
              ChatGptCredentials.fromJson(jsonDecode(raw) as Map<String, dynamic>);
          _accounts.add(legacy);
          _activeAccountId = legacy.id;
          await _persist();
        } catch (e) {
          await prefs.remove(_credsKey);
        }
      }
    }

    // If no credentials in SharedPreferences, check if active credentials exist in ~/.codex/auth.json
    if (_accounts.isEmpty) {
      await tryImportFromLocalCodex();
    }

    if (_activeAccountId == null && _accounts.isNotEmpty) {
      _activeAccountId = _accounts.first.id;
      await _persist();
    }

    return activeAccount;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _accountsKey,
      jsonEncode(_accounts.map((a) => a.toJson()).toList()),
    );
    if (_activeAccountId != null) {
      await prefs.setString(_activeAccountIdKey, _activeAccountId!);
    } else {
      await prefs.remove(_activeAccountIdKey);
    }

    final current = activeAccount;
    if (current != null) {
      await prefs.setString(_credsKey, jsonEncode(current.toJson()));
    } else {
      await prefs.remove(_credsKey);
    }
  }

  Future<void> _upsertAccount(ChatGptCredentials creds) async {
    final idx = _accounts.indexWhere(
      (a) =>
          (creds.accountId != null &&
              creds.accountId!.isNotEmpty &&
              a.accountId == creds.accountId) ||
          (creds.email != null &&
              creds.email!.isNotEmpty &&
              a.email?.toLowerCase() == creds.email!.toLowerCase()),
    );
    if (idx >= 0) {
      _accounts[idx] = creds.copyWith(id: _accounts[idx].id);
      _activeAccountId = _accounts[idx].id;
    } else {
      _accounts.add(creds);
      _activeAccountId = creds.id;
    }
    await _persist();
  }

  Future<void> switchAccount(String accountId) async {
    if (!_accounts.any((a) => a.id == accountId)) return;
    _activeAccountId = accountId;
    await _persist();
  }

  Future<void> removeAccount(String accountId) async {
    _accounts.removeWhere((a) => a.id == accountId);
    if (_activeAccountId == accountId) {
      _activeAccountId = _accounts.isNotEmpty ? _accounts.first.id : null;
    }
    await _persist();
  }

  /// Check if local system has ~/.codex/auth.json with valid ChatGPT tokens
  Future<bool> tryImportFromLocalCodex() async {
    try {
      if (kIsWeb || (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS)) {
        return false;
      }
      final home = Platform.environment['USERPROFILE'] ??
          Platform.environment['HOME'] ??
          '';
      if (home.isEmpty) return false;

      final codexAuthPath = '$home/.codex/auth.json';
      final file = File(codexAuthPath);
      if (!await file.exists()) return false;

      final content = await file.readAsString();
      final data = jsonDecode(content) as Map<String, dynamic>;
      final tokens = data['tokens'];
      if (tokens is Map<String, dynamic>) {
        final accessToken = tokens['access_token'] as String?;
        final refreshToken = tokens['refresh_token'] as String?;
        final accountId = tokens['account_id'] as String?;
        final idToken = tokens['id_token'] as String?;

        if (accessToken != null && refreshToken != null) {
          final now = DateTime.now();
          final creds = ChatGptCredentials(
            accessToken: accessToken,
            refreshToken: refreshToken,
            idToken: idToken,
            accountId: accountId,
            expiresAt: now.add(const Duration(hours: 12)),
            refreshTokenExpiresAt: now.add(const Duration(days: 30)),
            connectedAt: now,
            email: 'ChatGPT Subscriber',
          );
          await _upsertAccount(creds);
          debugPrint('ChatGptOAuth: Successfully imported credentials from ~/.codex/auth.json');
          return true;
        }
      }
    } catch (e) {
      debugPrint('ChatGptOAuth: Could not import from local Codex: $e');
    }
    return false;
  }

  /// Helper to generate base64url encoded cryptographically secure random bytes
  String _randomB64([int length = 32]) {
    final rnd = Random.secure();
    final bytes = List<int>.generate(length, (_) => rnd.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Helper to calculate SHA-256 base64url string without padding
  String _sha256B64(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }

  /// Step 1: Start OAuth PKCE flow
  Future<String> startAuthorization() async {
    final verifier = _randomB64(32);
    final state = _randomB64(32);
    final pending = PendingOAuthState(
      verifier: verifier,
      state: state,
      createdAt: DateTime.now(),
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingKey, jsonEncode(pending.toJson()));

    final codeChallenge = _sha256B64(verifier);

    final uri = Uri.parse(authorizeUrl).replace(queryParameters: {
      'response_type': 'code',
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'scope': scopes,
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      'state': state,
      'id_token_add_organizations': 'true',
      'codex_cli_simplified_flow': 'true',
    });

    return uri.toString();
  }

  /// Get currently stored pending state, if any
  Future<PendingOAuthState?> getPendingState() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingKey);
    if (raw == null) return null;
    try {
      return PendingOAuthState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Step 2: Exchange callback string (code or URL with code#state or code?state)
  Future<ChatGptCredentials> exchangeCode(String pasted) async {
    String code = '';
    String state = '';

    final trimmed = pasted.trim();

    if (trimmed.contains('auth.openai.com/api/accounts/authorize')) {
      throw Exception(
        'Aap ne login page ka link paste kiya hai. Pehle browser mein sign-in mukammal karein, uske baad browser jo redirect URL (jisme code= hota hai) open karega woh link yahan paste karein.',
      );
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        code = uri.queryParameters['code'] ?? '';
        state = uri.queryParameters['state'] ?? '';
        if (code.isEmpty && uri.fragment.isNotEmpty) {
          final fragParams = Uri.splitQueryString(uri.fragment);
          code = fragParams['code'] ?? '';
          state = fragParams['state'] ?? '';
        }
      }
    }

    if (code.isEmpty) {
      final parts = trimmed.split('#');
      code = parts.isNotEmpty ? parts[0].trim() : '';
      state = parts.length > 1 ? parts[1].trim() : '';
    }

    if (code.isEmpty) {
      throw Exception('Authorization code not found. Please paste the callback URL containing code=.');
    }

    final prefs = await SharedPreferences.getInstance();
    final pendingRaw = prefs.getString(_pendingKey);
    if (pendingRaw == null) {
      throw Exception('No pending authorization found. Tap "Connect with ChatGPT" first.');
    }

    final pending =
        PendingOAuthState.fromJson(jsonDecode(pendingRaw) as Map<String, dynamic>);

    if (state.isNotEmpty && pending.state != state) {
      throw Exception('State verification failed. Returned state does not match pending request.');
    }

    if (pending.isExpired) {
      await prefs.remove(_pendingKey);
      throw Exception('Authorization request expired (>600s). Please start authorization again.');
    }

    await prefs.remove(_pendingKey);

    final response = await http.post(
      Uri.parse(tokenUrl),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': pending.verifier,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Token exchange failed (${response.statusCode}): ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final accessToken = data['access_token'] as String;
    final refreshToken = data['refresh_token'] as String;
    final expiresIn = (data['expires_in'] as int?) ?? (12 * 3600);
    final idToken = data['id_token'] as String?;

    String? accountId;
    String email = 'ChatGPT Free User';
    try {
      final parts = accessToken.split('.');
      if (parts.length >= 2) {
        final normalized = base64Url.normalize(parts[1]);
        final claims = jsonDecode(utf8.decode(base64Url.decode(normalized)))
            as Map<String, dynamic>;
        final authBlock = claims['https://api.openai.com/auth'];
        if (authBlock is Map) {
          accountId = authBlock['chatgpt_account_id'] as String?;
          final plan = authBlock['chatgpt_plan_type'] as String?;
          if (plan != null) email = 'ChatGPT $plan User';
        }
        final profBlock = claims['https://api.openai.com/profile'];
        if (profBlock is Map && profBlock['email'] != null) {
          email = profBlock['email'] as String;
        }
      }
    } catch (_) {}

    final now = DateTime.now();
    final newCreds = ChatGptCredentials(
      accessToken: accessToken,
      refreshToken: refreshToken,
      idToken: idToken,
      accountId: accountId,
      expiresAt: now.add(Duration(seconds: expiresIn)),
      refreshTokenExpiresAt: now.add(const Duration(days: 30)),
      connectedAt: now,
      email: email,
    );

    await _upsertAccount(newCreds);
    return activeAccount!;
  }

  /// Import tokens or auth json directly
  Future<ChatGptCredentials> importDirectSession(String rawInput) async {
    final trimmed = rawInput.trim();
    String? access;
    String? refresh;
    String? acct;
    String? email;

    try {
      final jsonMap = jsonDecode(trimmed) as Map<String, dynamic>;
      if (jsonMap.containsKey('tokens')) {
        final t = jsonMap['tokens'] as Map<String, dynamic>;
        access = t['access_token'] as String?;
        refresh = t['refresh_token'] as String?;
        acct = t['account_id'] as String?;
      } else {
        access = (jsonMap['accessToken'] ?? jsonMap['access_token']) as String?;
        refresh =
            (jsonMap['refreshToken'] ?? jsonMap['refresh_token']) as String?;
        acct = (jsonMap['accountId'] ?? jsonMap['account_id']) as String?;
        email = jsonMap['email'] as String?;
      }
    } catch (_) {
      if (trimmed.startsWith('eyJ')) {
        access = trimmed;
      }
    }

    if (access == null || access.isEmpty) {
      throw Exception('Invalid token format. Please paste valid tokens or auth JSON.');
    }

    try {
      final parts = access.split('.');
      if (parts.length >= 2) {
        final normalized = base64Url.normalize(parts[1]);
        final claims = jsonDecode(utf8.decode(base64Url.decode(normalized)))
            as Map<String, dynamic>;
        final authBlock = claims['https://api.openai.com/auth'];
        if (authBlock is Map && acct == null) {
          acct = authBlock['chatgpt_account_id'] as String?;
        }
        final profBlock = claims['https://api.openai.com/profile'];
        if (profBlock is Map && profBlock['email'] != null && email == null) {
          email = profBlock['email'] as String;
        }
      }
    } catch (_) {}

    final now = DateTime.now();
    final creds = ChatGptCredentials(
      accessToken: access,
      refreshToken: refresh ?? 'session_imported',
      accountId: acct,
      expiresAt: now.add(const Duration(days: 10)),
      refreshTokenExpiresAt: now.add(const Duration(days: 30)),
      connectedAt: now,
      email: email ?? 'ChatGPT User',
    );

    await _upsertAccount(creds);
    return activeAccount!;
  }

  /// Get valid credentials, refreshing if expiring soon
  Future<ChatGptCredentials?> getValidCredentials({bool forceRefresh = false}) async {
    var current = activeAccount;
    if (current == null) {
      await initialize();
      current = activeAccount;
      if (current == null) return null;
    }

    if (!forceRefresh && !current.isExpiringSoon(const Duration(milliseconds: refreshSkewMs))) {
      return current;
    }

    if (current.isRefreshTokenExpired()) {
      debugPrint('ChatGptOAuth: Refresh token has expired. Manual re-login required.');
      return null;
    }

    while (_refreshLock != null) {
      await _refreshLock!.future;
    }

    current = activeAccount;
    if (current == null) return null;
    if (!forceRefresh && !current.isExpiringSoon(const Duration(milliseconds: refreshSkewMs))) {
      return current;
    }

    _refreshLock = Completer<void>();
    try {
      final refreshed = await _performRefresh(current);
      if (refreshed != null) {
        await _upsertAccount(refreshed);
      }
      return activeAccount;
    } finally {
      final lock = _refreshLock;
      _refreshLock = null;
      lock?.complete();
    }
  }

  Future<ChatGptCredentials?> _performRefresh(ChatGptCredentials current) async {
    try {
      final response = await http.post(
        Uri.parse(tokenUrl),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'grant_type': 'refresh_token',
          'client_id': clientId,
          'refresh_token': current.refreshToken,
        }),
      );

      if (response.statusCode != 200) {
        debugPrint('ChatGptOAuth: Refresh failed: ${response.statusCode} ${response.body}');
        return null;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final now = DateTime.now();
      final expiresIn = (data['expires_in'] as int?) ?? (12 * 3600);

      return current.copyWith(
        accessToken: data['access_token'] as String,
        refreshToken: (data['refresh_token'] as String?) ?? current.refreshToken,
        idToken: (data['id_token'] as String?) ?? current.idToken,
        expiresAt: now.add(Duration(seconds: expiresIn)),
      );
    } catch (e) {
      debugPrint('ChatGptOAuth: Refresh error: $e');
      return null;
    }
  }

  /// Disconnect and clear all ChatGPT credentials
  Future<void> disconnect() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_credsKey);
    await prefs.remove(_accountsKey);
    await prefs.remove(_activeAccountIdKey);
    await prefs.remove(_pendingKey);
    _accounts.clear();
    _activeAccountId = null;
  }
}
