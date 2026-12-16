import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'claude_chat_service.dart'; // ChatMessage
import 'claude_web_oauth_service.dart';

/// Service implementing real-time streaming chat with Claude Web (https://claude.ai).
/// Completely separate from ClaudeChatService (Claude Code).
class ClaudeWebChatService {
  final ClaudeWebOAuthService oauthService;

  ClaudeWebChatService({required this.oauthService});

  static const List<String> availableModels = [
    'claude-sonnet-5-5',
    'auto',
    'claude-sonnet-4-6',
    'claude-opus-4-6',
    'claude-haiku-4-5-20251001',
  ];

  static const Map<String, (String name, String desc)> modelInfo = {
    'claude-sonnet-5-5': (
      'Claude Sonnet 5.5 (Default)',
      'Latest Sonnet 5.5 model with Medium effort'
    ),
    'auto': (
      'Claude Auto (Latest)',
      'Automatically uses the latest available model on your claude.ai account'
    ),
    'claude-sonnet-4-6': (
      'Claude Sonnet 4.6 (Web)',
      'Latest fast & smart model on claude.ai'
    ),
    'claude-opus-4-6': (
      'Claude Opus 4.6 (Web)',
      'Flagship deep reasoning model on claude.ai'
    ),
    'claude-haiku-4-5-20251001': (
      'Claude Haiku 4.5 (Web)',
      'Ultra-fast lightweight model on claude.ai'
    ),
  };

  static const String defaultModel = 'claude-sonnet-5-5';

  String? _conversationUuid;
  String? _activeAccountId;

  Map<String, String> _buildHeaders(String cookies) {
    return {
      'Cookie': cookies,
      'Origin': 'https://claude.ai',
      'Referer': 'https://claude.ai/new',
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream, application/json',
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
    };
  }

  String _generateUuidV4() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
        '${hex(bytes[4])}${hex(bytes[5])}-'
        '${hex(bytes[6])}${hex(bytes[7])}-'
        '${hex(bytes[8])}${hex(bytes[9])}-'
        '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
  }

  Future<String> _resolveOrgId(String cookies, String? cachedOrgId) async {
    if (cachedOrgId != null && cachedOrgId.isNotEmpty) return cachedOrgId;
    final resp = await http.get(
      Uri.parse('https://claude.ai/api/organizations'),
      headers: _buildHeaders(cookies),
    );
    if (resp.statusCode != 200) {
      throw Exception(
          'Claude Web org lookup failed (${resp.statusCode}): ${resp.body}');
    }
    final orgs = jsonDecode(resp.body) as List;
    if (orgs.isEmpty) {
      throw Exception('No Claude Web organization found for this account.');
    }
    final first = orgs.first as Map<String, dynamic>;
    return (first['uuid'] ?? first['id']) as String;
  }

  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
  }) async* {
    final creds = oauthService.credentials;
    if (creds == null || creds.isExpired()) {
      throw Exception(
          'Not connected to Claude Web. Sign in via WebView in Login / OAuth & Auth.');
    }

    if (_activeAccountId != creds.id) {
      _activeAccountId = creds.id;
      _conversationUuid = null;
    }

    if (conversation.length <= 1) {
      _conversationUuid = null;
    }

    final prompt =
        conversation.isNotEmpty ? conversation.last.content.trim() : '';
    if (prompt.isEmpty) return;

    final orgId = await _resolveOrgId(creds.cookies, creds.orgId);

    if (_conversationUuid == null) {
      final newUuid = _generateUuidV4();
      final createResp = await http.post(
        Uri.parse(
            'https://claude.ai/api/organizations/$orgId/chat_conversations'),
        headers: _buildHeaders(creds.cookies),
        body: jsonEncode({
          'uuid': newUuid,
          'name': '',
        }),
      );
      if (createResp.statusCode != 200 && createResp.statusCode != 201) {
        throw Exception(
            'Failed to create Claude Web conversation (${createResp.statusCode}): ${createResp.body}');
      }
      _conversationUuid = newUuid;
    }

    final url = Uri.parse(
      'https://claude.ai/api/organizations/$orgId/chat_conversations/$_conversationUuid/completion',
    );

    Future<http.StreamedResponse> sendCompletion(
        http.Client c, String? modelOverride,
        {bool includeEffort = true}) {
      final payload = <String, dynamic>{
        'prompt': prompt,
        'timezone': 'Asia/Karachi',
        if (modelOverride != null && modelOverride != 'auto')
          'model': modelOverride,
        if (includeEffort) 'effort': 'medium',
        'attachments': [],
        'files': [],
      };
      final req = http.Request('POST', url)
        ..headers.addAll(_buildHeaders(creds.cookies))
        ..body = jsonEncode(payload);
      return c.send(req);
    }

    var client = http.Client();
    http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await sendCompletion(client, model);
    } catch (e) {
      client.close();
      throw Exception('Network error connecting to Claude Web: $e');
    }

    if ((streamedResponse.statusCode == 400 ||
            streamedResponse.statusCode == 403) &&
        model != 'auto') {
      final errBody = await streamedResponse.stream.bytesToString();
      if (errBody.contains('model_not_available') ||
          errBody.contains('effort') ||
          errBody.contains('invalid')) {
        client.close();
        client = http.Client();
        streamedResponse =
            await sendCompletion(client, null, includeEffort: false);
      } else {
        client.close();
        throw Exception(
            'Claude Web error (${streamedResponse.statusCode}): $errBody');
      }
    }

    if (streamedResponse.statusCode != 200) {
      final errBody = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception(
          'Claude Web error (${streamedResponse.statusCode}): $errBody');
    }

    var accumulated = '';
    try {
      final lines = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final rawJson = line.substring(5).trim();
        if (rawJson.isEmpty) continue;
        try {
          final data = jsonDecode(rawJson) as Map<String, dynamic>;
          final completion = data['completion'] as String?;
          if (completion != null && completion.isNotEmpty) {
            accumulated += completion;
            yield ChatMessage(
              role: 'assistant',
              content: accumulated,
              isStreaming: true,
            );
          }
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }
}
