import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/credentials.dart';

/// Service managing authentication and multiple accounts for DeepSeek Web / API.
class DeepSeekOAuthService {
  static const String _credsKey = 'deepseek_creds';
  static const String _accountsKey = 'deepseek_accounts_list';
  static const String _activeAccountIdKey = 'deepseek_active_account_id';

  final List<DeepSeekCredentials> _accounts = [];
  String? _activeAccountId;

  List<DeepSeekCredentials> get accounts => List.unmodifiable(_accounts);
  String? get activeAccountId => _activeAccountId;

  DeepSeekCredentials? get activeAccount {
    if (_accounts.isEmpty) return null;
    if (_activeAccountId != null) {
      for (final acc in _accounts) {
        if (acc.id == _activeAccountId) return acc;
      }
    }
    return _accounts.first;
  }

  DeepSeekCredentials? get credentials => activeAccount;
  bool get isConnected =>
      activeAccount != null && !activeAccount!.isExpired();

  /// Initialize service and load saved DeepSeek accounts from persistent storage
  Future<DeepSeekCredentials?> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _accounts.clear();

    final rawList = prefs.getString(_accountsKey);
    if (rawList != null) {
      try {
        final decoded = jsonDecode(rawList);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _accounts.add(DeepSeekCredentials.fromJson(item));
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
          final legacy = DeepSeekCredentials.fromJson(
              jsonDecode(rawLegacy) as Map<String, dynamic>);
          _accounts.add(legacy);
          _activeAccountId = legacy.id;
          await _persist();
        } catch (_) {
          await prefs.remove(_credsKey);
        }
      }
    }

    // If no credentials in SharedPreferences, check if active session exists in local browser
    if (_accounts.isEmpty) {
      await tryImportFromLocalBrowser();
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

  /// Import userToken from Chrome / Edge leveldb if running on desktop
  Future<bool> tryImportFromLocalBrowser() async {
    try {
      if (kIsWeb ||
          (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS)) {
        return false;
      }

      final home = Platform.environment['USERPROFILE'] ??
          Platform.environment['HOME'] ??
          '';
      if (home.isEmpty) return false;

      final browserPaths = [
        '$home\\AppData\\Local\\Google\\Chrome\\User Data\\Default\\Local Storage\\leveldb',
        '$home\\AppData\\Local\\Microsoft\\Edge\\User Data\\Default\\Local Storage\\leveldb',
      ];

      for (final bp in browserPaths) {
        final dir = Directory(bp);
        if (!await dir.exists()) continue;

        final files = dir.listSync();
        for (final file in files) {
          if (file is! File) continue;
          final name = file.path.toLowerCase();
          if (!name.endsWith('.ldb') && !name.endsWith('.log')) continue;

          try {
            final bytes = await file.readAsBytes();
            final content = String.fromCharCodes(bytes);

            if (!content.contains('chat.deepseek.com')) continue;

            final reg = RegExp(r'userToken.*?([A-Za-z0-9_\+\/\=]{30,})');
            final match = reg.firstMatch(content);
            if (match != null && match.groupCount >= 1) {
              final token = match.group(1)!;
              await importUserToken(token, email: 'DeepSeek Web User');
              debugPrint('DeepSeekOAuth: Imported token from browser: $name');
              return true;
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('DeepSeekOAuth: Error importing from local browser: $e');
    }
    return false;
  }

  /// Add or update a DeepSeek account (userToken or Official API Key sk-...)
  Future<DeepSeekCredentials> importUserToken(
    String raw, {
    String? email,
    String? userId,
    String? cookies,
  }) async {
    String token = raw.trim();

    // If pasted full JSON
    if (token.startsWith('{')) {
      try {
        final map = jsonDecode(token) as Map<String, dynamic>;
        token = (map['userToken'] ??
                map['apiKey'] ??
                map['token'] ??
                map['value'] ??
                map['user_token']) as String? ??
            token;
        email ??= map['email'] as String?;
        userId ??= map['id'] as String? ?? map['userId'] as String?;
        cookies ??= map['cookies'] as String?;
      } catch (_) {}
    }

    token = token.trim();
    if (token.isEmpty) {
      throw Exception('Invalid DeepSeek credentials. Value is empty.');
    }

    final isApiKey = token.startsWith('sk-');
    final cleanEmail = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : (isApiKey
            ? 'DeepSeek API Key ${_accounts.length + 1}'
            : 'DeepSeek Account ${_accounts.length + 1}');

    final existingIdx = _accounts.indexWhere(
      (a) =>
          a.userToken == token ||
          (a.email != null &&
              a.email!.toLowerCase() == cleanEmail.toLowerCase()),
    );

    final now = DateTime.now();
    final creds = DeepSeekCredentials(
      id: existingIdx >= 0 ? _accounts[existingIdx].id : null,
      userToken: token,
      email: cleanEmail,
      userId: userId,
      cookies: cookies,
      expiresAt: now.add(const Duration(days: 30)),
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
        'DeepSeekOAuth: Connected account ${creds.email}, total=${_accounts.length}');
    return creds;
  }

  /// Switch active DeepSeek account
  Future<void> switchAccount(String accountId) async {
    final exists = _accounts.any((a) => a.id == accountId);
    if (!exists) return;
    _activeAccountId = accountId;
    await _persist();
    debugPrint('DeepSeekOAuth: Switched active account to $accountId');
  }

  /// Remove a specific DeepSeek account
  Future<void> removeAccount(String accountId) async {
    _accounts.removeWhere((a) => a.id == accountId);
    if (_activeAccountId == accountId) {
      _activeAccountId = _accounts.isNotEmpty ? _accounts.first.id : null;
    }
    await _persist();
    debugPrint(
        'DeepSeekOAuth: Removed account $accountId, remaining=${_accounts.length}');
  }

  /// Disconnect all DeepSeek accounts
  Future<void> disconnect() async {
    _accounts.clear();
    _activeAccountId = null;
    await _persist();
    debugPrint('DeepSeekOAuth: Disconnected and removed all DeepSeek accounts');
  }
}
