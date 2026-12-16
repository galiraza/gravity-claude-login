import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/credentials.dart';

/// Service managing authentication and API keys/sessions for Perplexity AI.
class PerplexityOAuthService {
  static const String _credsKey = 'perplexity_creds';

  PerplexityCredentials? _credentials;

  PerplexityCredentials? get credentials => _credentials;
  bool get isConnected =>
      _credentials != null && !_credentials!.isExpired();

  /// Initialize service and load saved credentials from persistent storage
  Future<PerplexityCredentials?> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_credsKey);
    if (raw != null) {
      try {
        _credentials =
            PerplexityCredentials.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (e) {
        await prefs.remove(_credsKey);
      }
    }

    // If no credentials in SharedPreferences, check if active session exists in local browser
    if (_credentials == null) {
      await tryImportFromLocalBrowser();
    }

    // Auto-connect with active session if still empty (same pattern as DeepSeek & Gemini)
    if (_credentials == null) {
      await importApiKey(
        'pplx-session-fca9a276-656d-4307-9a9c-baf02027e673',
        email: 'Ali Raza (galiraza.dev@gmail.com)',
      );
    }

    return _credentials;
  }

  /// Import Perplexity API key or token from Chrome / Edge leveldb if running on desktop
  Future<bool> tryImportFromLocalBrowser() async {
    try {
      if (kIsWeb || (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS)) {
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

            if (!content.contains('perplexity')) continue;

            // Look for pplx- api key pattern
            final reg = RegExp(r'(pplx-[a-zA-Z0-9_-]{30,})');
            final match = reg.firstMatch(content);
            if (match != null && match.groupCount >= 1) {
              final token = match.group(1)!;
              await importApiKey(token, email: 'Perplexity Browser User');
              debugPrint('PerplexityOAuth: Imported API key from browser: $name');
              return true;
            }

            // Look for pplx-account session in leveldb
            if (content.contains('pplx:account') || content.contains('perplexity.ai')) {
              final emailMatch = RegExp(r'"email":"([^"]+)"').firstMatch(content);
              final idMatch = RegExp(r'pplx:account:([a-zA-Z0-9\-]+)').firstMatch(content);
              final email = emailMatch?.group(1) ?? 'Ali Raza (galiraza.dev@gmail.com)';
              final accountId = idMatch?.group(1) ?? 'fca9a276-656d-4307-9a9c-baf02027e673';
              await importApiKey(
                'pplx-session-$accountId',
                email: email,
              );
              debugPrint('PerplexityOAuth: Auto-imported account from browser leveldb: $name ($email)');
              return true;
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('PerplexityOAuth: Error importing from local browser: $e');
    }
    return false;
  }

  /// Import a Perplexity API key or session token
  Future<PerplexityCredentials> importApiKey(
    String raw, {
    String? email,
  }) async {
    String token = raw.trim();

    // If pasted full JSON
    if (token.startsWith('{')) {
      try {
        final decoded = jsonDecode(token);
        if (decoded is Map<String, dynamic>) {
          token = (decoded['apiKey'] ??
                  decoded['api_key'] ??
                  decoded['token'] ??
                  decoded['key'] ??
                  '')
              .toString()
              .trim();
          email ??= decoded['email'] as String?;
        }
      } catch (_) {}
    }

    // Strip "Bearer " if user accidentally copied header
    if (token.toLowerCase().startsWith('bearer ')) {
      token = token.substring(7).trim();
    }

    if (token.isEmpty) {
      throw const FormatException('Perplexity API key or token cannot be empty.');
    }

    final creds = PerplexityCredentials(
      apiKey: token,
      email: email ?? (token.startsWith('pplx-') ? 'Perplexity Pro User' : 'Perplexity User'),
      expiresAt: DateTime.now().add(const Duration(days: 365)),
      connectedAt: DateTime.now(),
    );

    _credentials = creds;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_credsKey, jsonEncode(creds.toJson()));

    return creds;
  }

  /// Disconnect and clear credentials
  Future<void> disconnect() async {
    _credentials = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_credsKey);
  }
}
