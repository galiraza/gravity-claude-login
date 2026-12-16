import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'claude_oauth_service.dart';

class ChatMessage {
  final String role; // 'user', 'assistant', or 'error'
  String content;
  String thinking;
  bool isStreaming;
  List<String> imageUrls;

  ChatMessage({
    required this.role,
    required this.content,
    this.thinking = '',
    this.isStreaming = false,
    List<String>? imageUrls,
  }) : imageUrls = imageUrls ?? [];

  Map<String, dynamic> toApiMessage() => {
        'role': role,
        'content': content,
      };
}

/// Service implementing Claude Messages API contract as described in ali-code.md
class ClaudeChatService {
  final ClaudeOAuthService oauthService;
  final String sessionId = _generateSessionId();

  static const String apiUrl = 'https://api.anthropic.com/v1/messages?beta=true';

  ClaudeChatService({required this.oauthService});

  static String _generateSessionId() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Claude Code CLI version (matching official Claude Code 2.1.318 binary)
  static const String claudeCodeVersion = '2.1.318';

  /// Available Claude models verified directly from Anthropic Messages API (GET /v1/models).
  /// Note: claude-sonnet-5-5 is the default model for Claude Code 2.1.x accounts.
  static const List<String> availableModels = [
    'claude-sonnet-5-5',
    'claude-opus-5-5',
    'claude-haiku-5-5',
    'claude-haiku-4-5',
    'claude-fable-5-1',
    'claude-sonnet-5',
    'claude-opus-5',
    'claude-fable-5',
    'claude-opus-4-8',
    'claude-opus-4-7',
    'claude-sonnet-4-6',
    'claude-opus-4-6',
    'claude-opus-4-5-20251101',
    'claude-haiku-4-5-20251001',
  ];

  /// Standard Claude Code aliases mapped to their underlying model IDs
  static const Map<String, String> modelAliases = {
    'sonnet': 'claude-sonnet-5-5',
    'opus': 'claude-opus-5-5',
    'haiku': 'claude-haiku-5-5',
    'fable': 'claude-fable-5-1',
  };

  /// Default model universally available across standard and subscriber tiers
  static const String defaultModel = 'claude-sonnet-5-5';

  /// Fallback model for rate-limited account tiers
  static const String fallbackModel = 'claude-haiku-4-5';

  /// Resolves aliases like 'sonnet', 'haiku', 'opus', 'fable' to model identifiers
  static String resolveModel(String model) {
    final lower = model.trim().toLowerCase();
    return modelAliases[lower] ?? model.trim();
  }

  /// Compute truncated SHA-256 content hash required for x-anthropic-billing-header
  static String computeContentHash(List<ChatMessage> conversation) {
    final lastUserMsg = conversation.lastWhere(
      (m) => m.role == 'user',
      orElse: () => ChatMessage(role: 'user', content: ''),
    );
    final bytes = utf8.encode(lastUserMsg.content);
    final digest = sha256.convert(bytes);
    return digest.toString().substring(0, 5);
  }

  /// Betas are computed, not constant (Section 4 of ali-code.md & Claude Code 2.1.318)
  @visibleForTesting
  static List<String> betasFor(String model, bool thinkingOn) {
    final resolved = resolveModel(model);
    final b = <String>[
      'claude-code-20250219',
      'oauth-2025-04-20',
      'interleaved-thinking-2025-05-14',
      'context-management-2025-06-27',
      'prompt-caching-scope-2026-01-05',
      'per-turn-control-2026-07-01',
      'mid-conversation-tool-changes-2026-07-01',
      'inline-tools-2026-09-15',
      'advisor-tool-2026-03-01',
      'thinking-token-count-2026-05-13',
      'advanced-tool-use-2025-11-20',
      'mid-conversation-system-clear-at-2026-08-21',
      'effort-2025-11-24',
      'thinking-binding-controls-2026-08-01',
      'extended-cache-ttl-2025-04-11',
      'cache-diagnosis-2026-04-07',
      'message-threads-2026-08-12',
    ];
    if (RegExp(r'opus-4-|opus-5|1m').hasMatch(resolved)) {
      b.add('context-1m-2025-08-07');
    }
    return b;
  }

  /// Thinking is model-dependent (Claude 5.x uses adaptive, legacy 4.x/3.x uses budget_tokens)
  @visibleForTesting
  static Map<String, dynamic>? thinkingFor(String model, bool enabled) {
    final resolved = resolveModel(model);
    final isLegacy = RegExp(r'haiku-4|sonnet-4|opus-4|3-\d').hasMatch(resolved);
    if (isLegacy) {
      if (!enabled) return null;
      return {'type': 'enabled', 'budget_tokens': 1024, 'display': 'summarized'};
    }
    return {'type': 'adaptive', 'display': enabled ? 'summarized' : 'omitted'};
  }

  /// Output configuration for effort on Claude 5.x models
  @visibleForTesting
  static Map<String, dynamic>? outputConfigFor(String model) {
    final resolved = resolveModel(model);
    final isLegacy = RegExp(r'haiku-4|sonnet-4|opus-4|3-\d').hasMatch(resolved);
    if (isLegacy) return null;
    return {'effort': 'medium'};
  }

  /// Build system prompt containing the required billing header block and persona
  @visibleForTesting
  static List<Map<String, dynamic>> systemPromptFor(String billingHeaderValue) {
    return [
      {
        'type': 'text',
        'text': 'x-anthropic-billing-header: $billingHeaderValue',
      },
      {
        'type': 'text',
        'text': "You are Claude Code, Anthropic's official CLI for Claude.",
      },
    ];
  }

  /// Send a message stream, handling SSE events and thinking blocks
  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
    bool enableThinking = false,
    int? maxTokens,
  }) async* {
    final resolvedModel = resolveModel(model);
    final creds = await oauthService.getValidCredentials();
    if (creds == null) {
      throw Exception('Not connected or authorization has expired. Please sign in again.');
    }

    final billingHeaderValue = 'cc_version=$claudeCodeVersion.0; cc_entrypoint=cli; cch=00000;';
    final betas = betasFor(resolvedModel, enableThinking);
    final headers = {
      'content-type': 'application/json',
      'authorization': 'Bearer ${creds.accessToken}',
      'anthropic-beta': betas.join(','),
      'accept': 'application/json',
      'anthropic-version': '2023-06-01',
      'anthropic-dangerous-direct-browser-access': 'true',
      'user-agent': 'claude-cli/$claudeCodeVersion (external, cli)',
      'x-app': 'cli',
      'x-claude-code-session-id': sessionId,
      'x-anthropic-billing-header': billingHeaderValue,
    };

    final cleanMessages = conversation
        .where((m) => m.role == 'user' || m.role == 'assistant')
        .map((m) => m.toApiMessage())
        .toList();

    final isLegacy = RegExp(r'haiku-4|sonnet-4|opus-4|3-\d').hasMatch(resolvedModel);
    final bodyMap = <String, dynamic>{
      'model': resolvedModel,
      'messages': cleanMessages,
      'max_tokens': maxTokens ?? ((isLegacy && enableThinking) ? 2048 : 1000),
      'system': systemPromptFor(billingHeaderValue),
      'stream': true,
    };

    final thinkingConfig = thinkingFor(resolvedModel, enableThinking);
    if (thinkingConfig != null) {
      bodyMap['thinking'] = thinkingConfig;
    }

    final outputConfig = outputConfigFor(resolvedModel);
    if (outputConfig != null) {
      bodyMap['output_config'] = outputConfig;
    }

    debugPrint('ClaudeChat: POST $apiUrl with model $resolvedModel');

    final client = http.Client();
    final request = http.Request('POST', Uri.parse(apiUrl));
    headers.forEach((k, v) => request.headers[k] = v);
    request.body = jsonEncode(bodyMap);

    http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await client.send(request);
    } catch (e) {
      client.close();
      throw Exception('Network connection error: $e');
    }

    final ctype = streamedResponse.headers['content-type'] ?? '';
    debugPrint('ClaudeChat: response status ${streamedResponse.statusCode}, ctype: $ctype');

    // Handle non-200 responses (Section 6: Non-2xx on stream:true is JSON)
    if (streamedResponse.statusCode != 200 || !ctype.contains('text/event-stream')) {
      final errBody = await streamedResponse.stream.bytesToString();
      client.close();

      debugPrint('ClaudeChat: Error body: $errBody');
      String msg = 'API error (${streamedResponse.statusCode})';
      try {
        final errJson = jsonDecode(errBody) as Map<String, dynamic>;
        final errType = errJson['error']?['type'];
        final errMsg = errJson['error']?['message'];
        final errDetails = errJson['error']?['details'];
        final errCode = errDetails is Map ? errDetails['error_code'] : null;

        if (errCode == 'credits_required' || (errMsg != null && errMsg.toString().contains('credits are required'))) {
          msg = 'Usage credits are required for $resolvedModel. Fable models run on usage credits billed separately from Claude Pro subscriptions. Please choose "claude-sonnet-5-5", "claude-opus-5-5", or "claude-haiku-5-5".';
        } else if (streamedResponse.statusCode == 429 || errType == 'rate_limit_error') {
          msg = 'Rate limit reached (429) for $resolvedModel on your Claude account tier. '
              'Please select "$fallbackModel" from the dropdown above to continue chatting.';
        } else if (errMsg != null) {
          msg = errMsg.toString();
        }
      } catch (_) {}
      throw Exception(msg);
    }

    final assistantMsg = ChatMessage(role: 'assistant', content: '', isStreaming: true);
    yield assistantMsg;

    // Parse SSE frames
    String buffer = '';
    try {
      await for (final chunk in streamedResponse.stream.transform(utf8.decoder)) {
        buffer += chunk;
        while (buffer.contains('\n\n')) {
          final splitIndex = buffer.indexOf('\n\n');
          final frame = buffer.substring(0, splitIndex).trim();
          buffer = buffer.substring(splitIndex + 2);

          if (frame.isEmpty) continue;

          for (final rawLine in frame.split('\n')) {
            final line = rawLine.trim();
            if (line.startsWith('data:')) {
              final dataStr = line.substring(5).trim();
              if (dataStr == '[DONE]') continue;
              try {
                final d = jsonDecode(dataStr) as Map<String, dynamic>;
                final type = d['type'] as String?;

                if (type == 'content_block_delta') {
                  final delta = d['delta'] as Map<String, dynamic>?;
                  final deltaType = delta?['type'] as String?;

                  if (deltaType == 'text_delta') {
                    assistantMsg.content += delta?['text'] ?? '';
                    yield assistantMsg;
                  } else if (deltaType == 'thinking_delta') {
                    assistantMsg.thinking += delta?['thinking'] ?? '';
                    yield assistantMsg;
                  }
                }
              } catch (_) {
                // Ignore malformed/unparseable frames
              }
            }
          }
        }
      }
    } finally {
      assistantMsg.isStreaming = false;
      yield assistantMsg;
      client.close();
      debugPrint('ClaudeChat: stream finished, content length: ${assistantMsg.content.length}');
    }
  }
}
