import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/credentials.dart';

/// Service managing authentication and multiple accounts for Google Gemini.
class GeminiOAuthService {
  static const String _credsKey = 'gemini_creds';
  static const String _accountsKey = 'gemini_accounts_list';
  static const String _activeAccountIdKey = 'gemini_active_account_id';
  static const String defaultVerifiedKey =
      String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');

  final List<GeminiCredentials> _accounts = [];
  String? _activeAccountId;

  List<GeminiCredentials> get accounts => List.unmodifiable(_accounts);
  String? get activeAccountId => _activeAccountId;

  GeminiCredentials? get activeAccount {
    if (_accounts.isEmpty) return null;
    if (_activeAccountId != null) {
      for (final acc in _accounts) {
        if (acc.id == _activeAccountId) return acc;
      }
    }
    return _accounts.first;
  }

  /// Backward-compatible getter returning the currently active Gemini account
  GeminiCredentials? get credentials => activeAccount;

  bool get isConnected =>
      activeAccount != null && !activeAccount!.isExpired();

  /// Initialize service and load all saved Gemini accounts from persistent storage.
  Future<GeminiCredentials?> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _accounts.clear();

    final rawList = prefs.getString(_accountsKey);
    if (rawList != null) {
      try {
        final decoded = jsonDecode(rawList);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _accounts.add(GeminiCredentials.fromJson(item));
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
      final rawLegacy = prefs.getString(_credsKey);
      if (rawLegacy != null) {
        try {
          final legacy = GeminiCredentials.fromJson(
              jsonDecode(rawLegacy) as Map<String, dynamic>);
          _accounts.add(legacy);
          _activeAccountId = legacy.id;
          await _persist();
        } catch (_) {
          await prefs.remove(_credsKey);
        }
      }
    }

    // Auto-connect with verified key if no accounts exist yet
    if (_accounts.isEmpty) {
      await importApiKey(
        defaultVerifiedKey,
        email: 'Google Gemini Pro / Flash User',
      );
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

  /// Add or update a Google Gemini account (API key, OAuth Bearer token, or Gemini Web session)
  Future<GeminiCredentials> importApiKey(
    String raw, {
    String? email,
    String? authType,
    String? cookies,
    String? bl,
    String? fsid,
  }) async {
    String token = raw.trim();

    // If pasted JSON
    if (token.startsWith('{')) {
      try {
        final decoded = jsonDecode(token);
        if (decoded is Map<String, dynamic>) {
          token = (decoded['apiKey'] ??
                  decoded['key'] ??
                  decoded['access_token'] ??
                  decoded['snlm0e'] ??
                  token) as String;
          email ??= decoded['email'] as String?;
          cookies ??= decoded['cookies'] as String?;
          bl ??= decoded['bl'] as String?;
          fsid ??= decoded['fsid'] as String?;
        }
      } catch (_) {}
    }

    token = token.trim();
    if (token.isEmpty) {
      throw Exception('Gemini token/key cannot be empty');
    }

    final resolvedAuthType = authType ??
        (cookies != null && cookies.isNotEmpty
            ? 'gemini_web'
            : (token.startsWith('ya29.') ? 'oauth' : 'api_key'));
    final cleanEmail = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : 'Gemini Account ${_accounts.length + 1}';

    // Update existing account if same key or same email
    final existingIdx = _accounts.indexWhere(
      (a) =>
          a.apiKey == token ||
          (a.email != null &&
              a.email!.toLowerCase() == cleanEmail.toLowerCase()),
    );

    final now = DateTime.now();
    final creds = GeminiCredentials(
      id: existingIdx >= 0 ? _accounts[existingIdx].id : null,
      apiKey: token,
      email: cleanEmail,
      authType: resolvedAuthType,
      cookies: cookies,
      bl: bl,
      fsid: fsid,
      expiresAt: now.add(const Duration(days: 365)),
      connectedAt: now,
    );

    if (existingIdx >= 0) {
      _accounts[existingIdx] = creds;
    } else {
      _accounts.add(creds);
    }
    _activeAccountId = creds.id;
    await _persist();

    debugPrint(
        'GeminiOAuth: Connected account ${creds.email} (${creds.authType}), total=${_accounts.length}');
    return creds;
  }

  /// Switch the active Gemini account
  Future<void> switchAccount(String accountId) async {
    final exists = _accounts.any((a) => a.id == accountId);
    if (!exists) return;
    _activeAccountId = accountId;
    await _persist();
    debugPrint('GeminiOAuth: Switched active account to $accountId');
  }

  /// Remove a specific Gemini account
  Future<void> removeAccount(String accountId) async {
    _accounts.removeWhere((a) => a.id == accountId);
    if (_activeAccountId == accountId) {
      _activeAccountId = _accounts.isNotEmpty ? _accounts.first.id : null;
    }
    await _persist();
    debugPrint('GeminiOAuth: Removed account $accountId, remaining=${_accounts.length}');
  }

  /// Disconnect all Gemini accounts
  Future<void> disconnect() async {
    _accounts.clear();
    _activeAccountId = null;
    await _persist();
    debugPrint('GeminiOAuth: Disconnected and removed all Gemini accounts');
  }
}
