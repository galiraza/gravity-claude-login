import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'claude_chat_service.dart'; // Reusing ChatMessage
import 'deepseek_oauth_service.dart';
import 'deepseek_pow_solver.dart';

/// Service implementing real-time streaming chat with DeepSeek.
/// Supports both:
/// 1. Official DeepSeek API (https://api.deepseek.com/chat/completions) using `sk-...` keys (100% ban safe).
/// 2. Real Browser Wire Protocol (https://chat.deepseek.com/api/v0) with genuine headers, PoW validation, and bot shields.
class DeepSeekChatService {
  final DeepSeekOAuthService oauthService;
  final String apiBase;

  static const String defaultApiBase = 'https://chat.deepseek.com/api/v0';
  static const String officialApiUrl = 'https://api.deepseek.com/chat/completions';

  DeepSeekChatService({
    required this.oauthService,
    this.apiBase = defaultApiBase,
  });

  /// Available models on DeepSeek
  static const List<String> availableModels = [
    'deepseek-r1',
    'deepseek-v3',
  ];

  /// Human-friendly display metadata
  static const Map<String, (String name, String desc)> modelInfo = {
    'deepseek-r1': (
      'DeepSeek-R1 (Thinking)',
      'Open reasoning model with real-time chain-of-thought'
    ),
    'deepseek-v3': (
      'DeepSeek-V3 (Chat)',
      'Ultra-fast flagship model for everyday conversations'
    ),
  };

  /// Default model
  static const String defaultModel = 'deepseek-r1';

  String? _currentSessionId;
  String? get currentSessionId => _currentSessionId;

  int? _lastResponseMessageId;
  int? get lastResponseMessageId => _lastResponseMessageId;

  String? _activeAccountId;

  /// Genuine browser headers matching the WebView/Browser session
  Map<String, String> _buildBrowserHeaders(String userToken, {String? cookies}) {
    final isMobileSession = cookies != null && cookies.isNotEmpty;
    return {
      'Authorization': 'Bearer $userToken',
      'Content-Type': 'application/json',
      'Accept': '*/*',
      'Accept-Language': 'en-US,en;q=0.9',
      'Origin': 'https://chat.deepseek.com',
      'Referer': 'https://chat.deepseek.com/',
      'User-Agent': isMobileSession
          ? 'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
          : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36',
      'sec-ch-ua': isMobileSession
          ? '"Google Chrome";v="131", "Chromium";v="131", "Not_A Brand";v="24"'
          : '"Not(A:Brand";v="99", "Google Chrome";v="133", "Chromium";v="133"',
      'sec-ch-ua-mobile': isMobileSession ? '?1' : '?0',
      'sec-ch-ua-platform': isMobileSession ? '"Android"' : '"Windows"',
      'Sec-Fetch-Dest': 'empty',
      'Sec-Fetch-Mode': 'cors',
      'Sec-Fetch-Site': 'same-origin',
      'x-client-platform': 'web',
      'x-client-version': '1.0.0-always',
      'x-app-version': '20241129.1',
      'x-client-locale': 'en_US',
      if (isMobileSession) 'Cookie': cookies,
    };
  }

  /// Create a new chat session on chat.deepseek.com
  Future<String> createChatSession(String userToken, {String? cookies}) async {
    final url = Uri.parse('$apiBase/chat_session/create');
    final resp = await http.post(
      url,
      headers: _buildBrowserHeaders(userToken, cookies: cookies),
      body: jsonEncode({'character_id': null}),
    );

    if (resp.statusCode != 200) {
      throw Exception(
          'Failed to create DeepSeek chat session (${resp.statusCode}): ${resp.body}');
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final code = data['code'];
    if (code != null && code != 0) {
      final msg = data['msg'] ?? 'UNKNOWN_ERROR';
      throw Exception(
          'DeepSeek session error ($code): $msg. Token may be invalid or expired.');
    }

    final bizData = data['data']?['biz_data'] as Map<String, dynamic>?;
    final chatSession = bizData?['chat_session'] as Map<String, dynamic>?;
    final sessionId = (chatSession?['id'] ?? bizData?['id'] ?? data['data']?['id']) as String?;
    if (sessionId == null || sessionId.isEmpty) {
      throw Exception('DeepSeek did not return a valid session ID');
    }

    _currentSessionId = sessionId;
    return sessionId;
  }

  /// Request and solve Proof-of-Work challenge required by DeepSeek
  Future<String?> _solvePoWChallenge(String userToken, {String? cookies}) async {
    try {
      final powUrl = Uri.parse('$apiBase/chat/create_pow_challenge');
      final resp = await http.post(
        powUrl,
        headers: _buildBrowserHeaders(userToken, cookies: cookies),
        body: jsonEncode({'target_path': '/api/v0/chat/completion'}),
      );

      if (resp.statusCode != 200) {
        debugPrint('DeepSeek PoW request failed: ${resp.statusCode}');
        return null;
      }

      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      if (json['code'] != null && json['code'] != 0) {
        debugPrint('DeepSeek PoW server rejected token: ${json['msg']}');
        return null;
      }

      final challengeData =
          json['data']?['biz_data']?['challenge'] as Map<String, dynamic>?;
      if (challengeData == null) return null;

      final algorithm = challengeData['algorithm'] as String? ?? 'DeepSeekHashV1';
      final challenge = challengeData['challenge'] as String;
      final salt = challengeData['salt'] as String;
      final signature = challengeData['signature'] as String;
      final difficulty = (challengeData['difficulty'] as num).toDouble();
      final expireAt = challengeData['expire_at'] as int;

      final answer = await DeepSeekPoWSolver.solve(
        challenge: challenge,
        salt: salt,
        expireAt: expireAt,
        difficulty: difficulty,
      );

      if (answer == null) {
        debugPrint('DeepSeek PoW solver returned null');
        return null;
      }

      final payload = {
        'algorithm': algorithm,
        'challenge': challenge,
        'salt': salt,
        'answer': answer,
        'signature': signature,
        'target_path': '/api/v0/chat/completion',
      };

      return base64Encode(utf8.encode(jsonEncode(payload)));
    } catch (e) {
      debugPrint('DeepSeek PoW solve error: $e');
      return null;
    }
  }

  /// Main message stream dispatcher: routes to Official API or Web Wire Protocol
  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
    bool? enableThinking,
  }) async* {
    final creds = oauthService.credentials;
    if (creds == null || creds.isExpired()) {
      throw Exception(
          'Not connected to DeepSeek or session expired. Please connect in Accounts tab.');
    }

    final keyOrToken = creds.userToken.trim();

    // Check if user provided an Official API Key (starts with sk-)
    if (keyOrToken.startsWith('sk-')) {
      yield* _streamOfficialApi(conversation, model, keyOrToken, enableThinking);
      return;
    }

    if (_activeAccountId != creds.id) {
      _activeAccountId = creds.id;
      _currentSessionId = null;
      _lastResponseMessageId = null;
    }

    // Real Browser Web Wire Protocol with strict anti-ban verification
    yield* _streamWebWireProtocol(
      conversation,
      model,
      keyOrToken,
      enableThinking,
      cookies: creds.cookies,
    );
  }

  /// Official DeepSeek API (https://api.deepseek.com/chat/completions)
  /// Guaranteed 100% ban-safe (like Gemini & Perplexity Official)
  Stream<ChatMessage> _streamOfficialApi(
    List<ChatMessage> conversation,
    String model,
    String apiKey,
    bool? enableThinking,
  ) async* {
    final isReasoner = enableThinking ??
        (model == 'deepseek-r1' ||
            model.contains('r1') ||
            model.contains('reasoner'));
    final apiModel = isReasoner ? 'deepseek-reasoner' : 'deepseek-chat';

    final messages = conversation
        .where((m) => m.content.trim().isNotEmpty)
        .map((m) {
      return {
        'role': m.role == 'assistant' ? 'assistant' : 'user',
        'content': m.content,
      };
    }).toList();

    final body = jsonEncode({
      'model': apiModel,
      'messages': messages,
      'stream': true,
    });

    final request = http.Request('POST', Uri.parse(officialApiUrl))
      ..headers.addAll({
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
      })
      ..body = body;

    final client = http.Client();
    http.StreamedResponse streamedResponse;

    try {
      streamedResponse = await client.send(request);
    } catch (e) {
      client.close();
      throw Exception('DeepSeek Official API connection failed: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final err = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception('DeepSeek API Error (${streamedResponse.statusCode}): $err');
    }

    final responseBuffer = StringBuffer();
    final thinkingBuffer = StringBuffer();

    try {
      String buffer = '';
      await for (final chunk in streamedResponse.stream.transform(utf8.decoder)) {
        buffer += chunk;
        final lines = buffer.split('\n');
        buffer = lines.removeLast();

        for (final line in lines) {
          final trimmed = line.trim();
          if (trimmed.isEmpty || trimmed.startsWith(':')) continue;

          if (trimmed.startsWith('data:')) {
            final dataStr = trimmed.substring(5).trim();
            if (dataStr == '[DONE]') break;

            try {
              final json = jsonDecode(dataStr) as Map<String, dynamic>;
              final choices = json['choices'] as List<dynamic>?;
              if (choices != null && choices.isNotEmpty) {
                final delta = choices[0]['delta'] as Map<String, dynamic>?;
                if (delta != null) {
                  // Reasoning content (DeepSeek R1 thinking)
                  final reasoning = delta['reasoning_content'] as String?;
                  if (reasoning != null && reasoning.isNotEmpty) {
                    thinkingBuffer.write(reasoning);
                    yield ChatMessage(
                      role: 'assistant',
                      content: responseBuffer.toString(),
                      thinking: thinkingBuffer.toString(),
                      isStreaming: true,
                    );
                  }

                  // Main response content
                  final content = delta['content'] as String?;
                  if (content != null && content.isNotEmpty) {
                    responseBuffer.write(content);
                    yield ChatMessage(
                      role: 'assistant',
                      content: responseBuffer.toString(),
                      thinking: thinkingBuffer.toString(),
                      isStreaming: true,
                    );
                  }
                }
              }
            } catch (_) {}
          }
        }
      }
    } finally {
      client.close();
      yield ChatMessage(
        role: 'assistant',
        content: responseBuffer.toString(),
        thinking: thinkingBuffer.toString(),
        isStreaming: false,
      );
    }
  }

  /// Real Web Wire Protocol with genuine browser emulation, conversational memory, and anti-ban safeguards
  Stream<ChatMessage> _streamWebWireProtocol(
    List<ChatMessage> conversation,
    String model,
    String userToken,
    bool? enableThinking, {
    String? cookies,
  }) async* {
    // If starting a brand new conversation (single user message), reset session
    if (conversation.length <= 1) {
      _lastResponseMessageId = null;
      _currentSessionId = null;
    }

    // 1. Ensure valid chat session exists
    if (_currentSessionId == null || _currentSessionId!.isEmpty) {
      try {
        await createChatSession(userToken, cookies: cookies);
      } catch (e) {
        throw Exception(
            'Cannot start DeepSeek session: $e. Check if your token is valid or expired.');
      }
    }

    final isR1 = enableThinking ??
        (model == 'deepseek-r1' ||
            model.contains('r1') ||
            model.contains('reasoner'));

    // 2. Solve PoW Challenge - STRICT ANTI-BAN ENFORCEMENT
    // DeepSeek immediately bans accounts that send completion requests without PoW!
    final powHeader = await _solvePoWChallenge(userToken, cookies: cookies);
    if (powHeader == null) {
      throw Exception(
        'DeepSeek security verification (PoW challenge) could not be resolved. '
        'Request halted to protect your account from being banned. '
        'Please ensure you are running on Android with WebView active, or use an Official DeepSeek API Key (sk-...).',
      );
    }

    // 3. Human-like timing delay (prevents instant bot pattern detection)
    await Future.delayed(const Duration(milliseconds: 600));

    final url = Uri.parse('$apiBase/chat/completion');
    final headers = _buildBrowserHeaders(userToken, cookies: cookies);
    headers['x-ds-pow-response'] = powHeader;

    // Build prompt & determine parent_message_id for conversational and tool-call memory
    String prompt;
    final parentId = conversation.length > 1 ? _lastResponseMessageId : null;

    if (conversation.isEmpty) {
      prompt = '';
    } else if (conversation.length > 1 && parentId == null) {
      // If we don't have a parent response ID in this session (e.g. session was newly created mid-chat),
      // format prior conversation into context so DeepSeek has full context for tools, actions, and memory.
      final sb = StringBuffer();
      for (var i = 0; i < conversation.length - 1; i++) {
        final m = conversation[i];
        final sender = m.role == 'assistant' ? 'Assistant' : 'User';
        sb.writeln('$sender: ${m.content}');
      }
      sb.writeln('\nUser: ${conversation.last.content}');
      prompt = sb.toString();
    } else {
      prompt = conversation.last.content;
    }

    final bodyMap = <String, dynamic>{
      'chat_session_id': _currentSessionId!,
      'parent_message_id': parentId,
      'prompt': prompt,
      'ref_file_ids': [],
      'thinking_enabled': isR1,
      'search_enabled': false,
    };

    final request = http.Request('POST', url)
      ..headers.addAll(headers)
      ..body = jsonEncode(bodyMap);

    final client = http.Client();
    http.StreamedResponse streamedResponse;

    try {
      streamedResponse = await client.send(request);
    } catch (e) {
      client.close();
      throw Exception('DeepSeek network connection failed: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final errorBody = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception(
          'DeepSeek Completion failed (${streamedResponse.statusCode}): $errorBody');
    }

    final responseBuffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    String currentFragmentType = isR1 ? 'THINK' : 'RESPONSE';

    try {
      String buffer = '';
      await for (final chunk in streamedResponse.stream.transform(utf8.decoder)) {
        buffer += chunk;

        // Check if server returned a JSON error inside 200 OK (e.g. invalid token / ban)
        final trimmedBuffer = buffer.trim();
        if (trimmedBuffer.startsWith('{') && trimmedBuffer.contains('"code":')) {
          try {
            final json = jsonDecode(trimmedBuffer) as Map<String, dynamic>;
            final code = json['code'];
            if (code != null && code != 0) {
              final msg = json['msg'] ?? 'Unknown DeepSeek Error';
              throw Exception('DeepSeek Error ($code): $msg');
            }
          } catch (e) {
            if (e is Exception) rethrow;
          }
        }

        final lines = buffer.split('\n');
        buffer = lines.removeLast(); // Keep incomplete trailing fragment

        for (final line in lines) {
          final trimmed = line.trim();
          if (trimmed.isEmpty || trimmed.startsWith(':')) continue;

          if (trimmed.startsWith('data:')) {
            final dataStr = trimmed.substring(5).trim();
            if (dataStr == '[DONE]') break;

            try {
              final json = jsonDecode(dataStr) as Map<String, dynamic>;

              // 1. Capture response_message_id for conversational and tool-call context
              if (json.containsKey('response_message_id')) {
                final rid = json['response_message_id'];
                if (rid is int) {
                  _lastResponseMessageId = rid;
                }
              }

              // 2. Initial response payload containing first fragment:
              // {"v": {"response": {"message_id": 2, "fragments": [{"type": "THINK"|"RESPONSE", "content": "..."}]}}}
              if (json['v'] is Map) {
                final vMap = json['v'] as Map<String, dynamic>;
                final respMap = vMap['response'] as Map<String, dynamic>?;
                if (respMap != null) {
                  if (respMap['message_id'] is int) {
                    _lastResponseMessageId = respMap['message_id'] as int;
                  }
                  final fragments = respMap['fragments'] as List<dynamic>?;
                  if (fragments != null && fragments.isNotEmpty) {
                    final firstFrag = fragments.first as Map<String, dynamic>?;
                    if (firstFrag != null) {
                      currentFragmentType =
                          firstFrag['type'] as String? ?? 'RESPONSE';
                      final initContent =
                          firstFrag['content'] as String? ?? '';
                      if (initContent.isNotEmpty) {
                        if (currentFragmentType == 'THINK') {
                          thinkingBuffer.write(initContent);
                        } else {
                          responseBuffer.write(initContent);
                        }
                        yield ChatMessage(
                          role: 'assistant',
                          content: responseBuffer.toString(),
                          thinking: thinkingBuffer.toString(),
                          isStreaming: true,
                        );
                      }
                    }
                  }
                }
              }

              final p = json['p'] as String?;
              final v = json['v'];

              // 3. Fragment transition event (e.g. thinking finished -> real response begins):
              // {"p": "response/fragments", "v": [{"type": "THINK", ...}, {"type": "RESPONSE", "content": "..."}]}
              if (p == 'response/fragments' && v is List && v.isNotEmpty) {
                final lastFrag = v.last as Map<String, dynamic>?;
                if (lastFrag != null) {
                  currentFragmentType =
                      lastFrag['type'] as String? ?? 'RESPONSE';
                  final initContent = lastFrag['content'] as String? ?? '';
                  if (initContent.isNotEmpty) {
                    if (currentFragmentType == 'THINK') {
                      thinkingBuffer.write(initContent);
                    } else {
                      responseBuffer.write(initContent);
                    }
                    yield ChatMessage(
                      role: 'assistant',
                      content: responseBuffer.toString(),
                      thinking: thinkingBuffer.toString(),
                      isStreaming: true,
                    );
                  }
                }
                continue;
              }

              // 4. Status or metadata updates - ignore FINISHED, CANCELLED, elapsed_secs, batch
              if (p == 'response/status' ||
                  v == 'FINISHED' ||
                  v == 'CANCELLED' ||
                  p == 'response/fragments/-1/elapsed_secs' ||
                  (p == 'response' && json['o'] == 'BATCH')) {
                continue;
              }

              // 5. Append stream chunks:
              // {"p": "response/fragments/-1/content", "o": "APPEND", "v": "..."}
              // or {"v": "..."}
              if (v is String && v.isNotEmpty) {
                if (currentFragmentType == 'THINK') {
                  thinkingBuffer.write(v);
                } else {
                  responseBuffer.write(v);
                }
                yield ChatMessage(
                  role: 'assistant',
                  content: responseBuffer.toString(),
                  thinking: thinkingBuffer.toString(),
                  isStreaming: true,
                );
              }
            } catch (_) {
              // Ignore ping or metadata lines
            }
          }
        }
      }
    } finally {
      client.close();
      yield ChatMessage(
        role: 'assistant',
        content: responseBuffer.toString(),
        thinking: thinkingBuffer.toString(),
        isStreaming: false,
      );
    }
  }

  void resetSession() {
    _currentSessionId = null;
    _lastResponseMessageId = null;
  }
}
