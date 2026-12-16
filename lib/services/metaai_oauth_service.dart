import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/credentials.dart';

/// Service managing authentication and multiple accounts for Meta AI (meta.ai).
class MetaAiOAuthService {
  static const String _accountsKey = 'metaai_accounts_list';
  static const String _activeAccountIdKey = 'metaai_active_account_id';

  final List<MetaAiCredentials> _accounts = [];
  String? _activeAccountId;

  List<MetaAiCredentials> get accounts => List.unmodifiable(_accounts);
  String? get activeAccountId => _activeAccountId;

  MetaAiCredentials? get activeAccount {
    if (_accounts.isEmpty) return null;
    if (_activeAccountId != null) {
      for (final acc in _accounts) {
        if (acc.id == _activeAccountId) return acc;
      }
    }
    return _accounts.first;
  }

  MetaAiCredentials? get credentials => activeAccount;
  bool get isConnected =>
      activeAccount != null && !activeAccount!.isExpired();

  Future<MetaAiCredentials?> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _accounts.clear();

    final rawList = prefs.getString(_accountsKey);
    if (rawList != null) {
      try {
        final decoded = jsonDecode(rawList);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _accounts.add(MetaAiCredentials.fromJson(item));
            }
          }
        }
      } catch (_) {
        await prefs.remove(_accountsKey);
      }
    }

    _activeAccountId = prefs.getString(_activeAccountIdKey);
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
  }

  Future<MetaAiCredentials> importSession({
    required String cookies,
    String? lsd,
    String? fbDtsg,
    String? email,
  }) async {
    final cleanCookies = cookies.trim();
    if (cleanCookies.isEmpty) {
      throw Exception('Meta AI session cookies cannot be empty');
    }

    final cleanEmail = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : 'Meta AI Account ${_accounts.length + 1}';

    final existingIdx = _accounts.indexWhere(
      (a) =>
          a.cookies == cleanCookies ||
          (a.email != null &&
              a.email!.toLowerCase() == cleanEmail.toLowerCase()),
    );

    final now = DateTime.now();
    final creds = MetaAiCredentials(
      id: existingIdx >= 0 ? _accounts[existingIdx].id : null,
      cookies: cleanCookies,
      lsd: lsd,
      fbDtsg: fbDtsg,
      email: cleanEmail,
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
        'MetaAiOAuth: Connected account ${creds.email}, total=${_accounts.length}');
    return creds;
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

  Future<void> disconnect() async {
    _accounts.clear();
    _activeAccountId = null;
    await _persist();
  }
}
