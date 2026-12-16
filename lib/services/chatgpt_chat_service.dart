import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'claude_chat_service.dart'; // Re-use ChatMessage
import 'chatgpt_oauth_service.dart';

/// Service implementing the ChatGPT Codex Responses API contract
class ChatGptChatService {
  static const MethodChannel _realtimeChannel =
      MethodChannel('com.example.gravity_login/realtime_voice');
  final ChatGptOAuthService oauthService;

  static const String apiUrl = 'https://chatgpt.com/backend-api/codex/responses';

  ChatGptChatService({required this.oauthService});

  /// Available ChatGPT models verified from /backend-api/codex/models
  static const List<String> availableModels = [
    'gpt-6-luna',
    'gpt-5.6-terra',
    'gpt-5.6-luna',
    'gpt-reserve',
  ];

  /// Human-readable model information
  static const Map<String, (String, String)> modelInfo = {
    'gpt-6-luna': (
      'GPT-6 Luna',
      'Most advanced reasoning & agentic model for complex coding and deep problem solving (Default)'
    ),
    'gpt-5.6-terra': (
      'GPT-5.6 Terra',
      'High-performance flagship model with deep reasoning'
    ),
    'gpt-5.6-luna': (
      'GPT-5.6 Luna',
      'Fast, efficient model for everyday tasks'
    ),
    'gpt-reserve': (
      'GPT-Reserve',
      'Fast and affordable agentic coding model'
    ),
  };

  /// Default model
  static const String defaultModel = 'gpt-6-luna';

  /// Opens the native fullscreen Realtime Voice Mode inside the app
  Future<void> openRealtimeVoiceMode({String voice = 'cove'}) async {
    try {
      final creds = await oauthService.getValidCredentials();
      await _realtimeChannel.invokeMethod('openVoiceMode', {
        'token': creds?.accessToken ?? '',
        'voice': voice,
      });
    } catch (e) {
      debugPrint('ChatGptChatService openRealtimeVoiceMode error: $e');
    }
  }

  /// Send message stream using OpenAI Codex Responses API with ChatGPT subscription
  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
  }) async* {
    final creds = await oauthService.getValidCredentials();
    if (creds == null) {
      throw Exception('Not connected to ChatGPT or session expired. Please sign in again.');
    }

    final headers = {
      'Authorization': 'Bearer ${creds.accessToken}',
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      'User-Agent': 'OpenAI-Codex/0.164.0 (Windows NT 10.0; Win64; x64)',
    };
    if (creds.accountId != null && creds.accountId!.isNotEmpty) {
      headers['chatgpt-account-id'] = creds.accountId!;
    }

    // Build input items for the Responses API
    final inputList = <Map<String, dynamic>>[];
    for (final m in conversation) {
      if (m.role != 'user' && m.role != 'assistant') continue;
      final type = m.role == 'assistant' ? 'output_text' : 'input_text';
      inputList.add({
        'role': m.role,
        'content': [
          {
            'type': type,
            'text': m.content,
          }
        ],
      });
    }

    // The Responses API strictly enforces store: false for Codex client
    final bodyMap = <String, dynamic>{
      'model': model,
      'store': false,
      'stream': true,
      'input': inputList,
    };

    debugPrint('ChatGptChat: POST $apiUrl with model $model');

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
    debugPrint('ChatGptChat: response status ${streamedResponse.statusCode}, ctype: $ctype');

    if (streamedResponse.statusCode != 200) {
      final errBody = await streamedResponse.stream.bytesToString();
      client.close();
      debugPrint('ChatGptChat: Error body: $errBody');

      String msg = 'ChatGPT error (${streamedResponse.statusCode})';
      try {
        final errJson = jsonDecode(errBody) as Map<String, dynamic>;
        final detail = errJson['detail'] ?? errJson['error']?['message'];
        if (detail != null) {
          msg = detail.toString();
        }
      } catch (_) {}
      throw Exception(msg);
    }

    final assistantMsg = ChatMessage(
      role: 'assistant',
      content: '',
      isStreaming: true,
    );

    try {
      final lineStream = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lineStream) {
        if (!line.startsWith('data:')) continue;
        final dataStr = line.substring(5).trim();
        if (dataStr.isEmpty || dataStr == '[DONE]') continue;

        Map<String, dynamic> event;
        try {
          event = jsonDecode(dataStr) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }

        final eventType = event['type'] as String?;

        // Streaming text delta
        if (eventType == 'response.output_text.delta') {
          final delta = event['delta'] as String?;
          if (delta != null && delta.isNotEmpty) {
            assistantMsg.content += delta;
            yield assistantMsg;
          }
        } else if (eventType == 'response.output_item.done') {
          final item = event['item'] as Map<String, dynamic>?;
          if (item != null && item['content'] is List) {
            final contents = item['content'] as List;
            for (final c in contents) {
              if (c is Map && c['type'] == 'output_text') {
                final fullText = c['text'] as String?;
                if (fullText != null && fullText.isNotEmpty) {
                  assistantMsg.content = fullText;
                }
              }
            }
          }
          yield assistantMsg;
        } else if (eventType == 'response.completed') {
          assistantMsg.isStreaming = false;
          yield assistantMsg;
        }
      }
    } finally {
      client.close();
    }

    assistantMsg.isStreaming = false;
    yield assistantMsg;
  }

  /// Fetch neural voice audio bytes using OpenAI TTS / Voice synthesis
  Future<Uint8List?> fetchNativeVoiceAudio({
    required String text,
    String voice = 'cove',
  }) async {
    try {
      final creds = await oauthService.getValidCredentials();
      if (creds == null) return null;

      // Map ChatGPT voice names to OpenAI TTS voices
      const voiceMap = {
        'breeze': 'nova',
        'cove': 'onyx',
        'ember': 'echo',
        'juniper': 'shimmer',
        'sol': 'alloy',
        'vale': 'fable',
      };
      final ttsVoice = voiceMap[voice.toLowerCase()] ?? 'onyx';

      final resp = await http.post(
        Uri.parse('https://api.openai.com/v1/audio/speech'),
        headers: {
          'Authorization': 'Bearer ${creds.accessToken}',
          'Content-Type': 'application/json',
          if (creds.accountId != null && creds.accountId!.isNotEmpty)
            'chatgpt-account-id': creds.accountId!,
        },
        body: jsonEncode({
          'model': 'tts-1',
          'input': text,
          'voice': ttsVoice,
          'response_format': 'aac',
        }),
      );

      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        return resp.bodyBytes;
      }
      debugPrint(
          'ChatGptChatService fetchNativeVoiceAudio status=${resp.statusCode}');
    } catch (e) {
      debugPrint('ChatGptChatService fetchNativeVoiceAudio error: $e');
    }
    return null;
  }

  static final Random _rng = Random.secure();

  static String _uuidV4() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    return '${hex(bytes[0])}${hex(bytes[1])}${hex(bytes[2])}${hex(bytes[3])}-'
        '${hex(bytes[4])}${hex(bytes[5])}-'
        '${hex(bytes[6])}${hex(bytes[7])}-'
        '${hex(bytes[8])}${hex(bytes[9])}-'
        '${hex(bytes[10])}${hex(bytes[11])}${hex(bytes[12])}${hex(bytes[13])}${hex(bytes[14])}${hex(bytes[15])}';
  }

  /// Run the authenticated 3-step ChatGPT voice pipeline:
  /// 1. POST /backend-api/sentinel/chat-requirements -> sentinel token
  /// 2. POST /backend-api/conversation -> SSE reply (conversation_id + message_id + text)
  /// 3. GET /backend-api/synthesize -> real ChatGPT neural .aac audio
  Future<ChatGptVoiceTurnResult> sendVoiceTurnAndSynthesize({
    required String prompt,
    String voice = 'cove',
    String? conversationId,
    String? parentMessageId,
  }) async {
    final creds = await oauthService.getValidCredentials();
    if (creds == null) {
      throw Exception('Not authenticated with ChatGPT.');
    }

    const ua =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';
    final baseHeaders = <String, String>{
      'Authorization': 'Bearer ${creds.accessToken}',
      'User-Agent': ua,
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      if (creds.accountId != null && creds.accountId!.isNotEmpty)
        'chatgpt-account-id': creds.accountId!,
    };

    // 1. Sentinel chat-requirements token
    final sentResp = await http
        .post(
          Uri.parse('https://chatgpt.com/backend-api/sentinel/chat-requirements'),
          headers: baseHeaders,
          body: jsonEncode({
            'conversation_mode_kind': 'primary_assistant',
            'model': 'auto',
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (sentResp.statusCode == 200) {
      final sentJson = jsonDecode(sentResp.body);
      final sentToken = sentJson['token'] as String?;
      if (sentToken != null && sentToken.isNotEmpty) {
        baseHeaders['openai-sentinel-chat-requirements-token'] = sentToken;
      }
    } else {
      debugPrint(
          'ChatGptVoice sentinel status=${sentResp.statusCode} body=${sentResp.body}');
    }

    // 2. Send conversation turn
    final msgId = _uuidV4();
    final parentId = parentMessageId ?? _uuidV4();
    final payload = <String, dynamic>{
      'action': 'next',
      'messages': [
        {
          'id': msgId,
          'author': {'role': 'user'},
          'content': {
            'content_type': 'text',
            'parts': [prompt],
          },
        }
      ],
      'model': 'auto',
      'parent_message_id': parentId,
      'timezone_offset_min': -DateTime.now().timeZoneOffset.inMinutes,
      'conversation_mode': {'kind': 'primary_assistant'},
      if (conversationId != null && conversationId.isNotEmpty)
        'conversation_id': conversationId,
    };

    final req = http.Request(
      'POST',
      Uri.parse('https://chatgpt.com/backend-api/conversation'),
    );
    req.headers.addAll(baseHeaders);
    req.body = jsonEncode(payload);

    final client = http.Client();
    String? convId = conversationId;
    String? respMsgId;
    String assistantText = '';

    try {
      final streamedResp =
          await client.send(req).timeout(const Duration(seconds: 30));
      if (streamedResp.statusCode != 200) {
        final errBody = await streamedResp.stream.bytesToString();
        throw Exception(
            'ChatGPT conversation failed (${streamedResp.statusCode}): $errBody');
      }

      await for (final line in streamedResp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final dataStr = line.substring(5).trim();
        if (dataStr == '[DONE]') break;
        try {
          final j = jsonDecode(dataStr);
          if (j is! Map<String, dynamic>) continue;
          if (j['conversation_id'] is String) {
            convId = j['conversation_id'] as String;
          }
          final msg = j['message'];
          if (msg is Map<String, dynamic>) {
            final authorRole = msg['author']?['role'] as String?;
            if (authorRole == 'user') continue;
            if (msg['id'] is String) {
              respMsgId = msg['id'] as String;
            }
            final parts = msg['content']?['parts'];
            if (parts is List && parts.isNotEmpty) {
              assistantText = parts.map((e) => e?.toString() ?? '').join();
            }
          }
        } catch (_) {}
      }
    } finally {
      client.close();
    }

    // 3. Synthesize real neural voice audio (.aac)
    Uint8List? audioBytes;
    if (convId != null && respMsgId != null && assistantText.trim().isNotEmpty) {
      final synthUrl = Uri.parse(
        'https://chatgpt.com/backend-api/synthesize'
        '?conversation_id=${Uri.encodeQueryComponent(convId)}'
        '&message_id=${Uri.encodeQueryComponent(respMsgId)}'
        '&voice=${Uri.encodeQueryComponent(voice.toLowerCase())}'
        '&format=aac',
      );
      final synthHeaders = <String, String>{
        'Authorization': 'Bearer ${creds.accessToken}',
        'User-Agent': ua,
        'Accept': '*/*',
        if (creds.accountId != null && creds.accountId!.isNotEmpty)
          'chatgpt-account-id': creds.accountId!,
      };
      final sResp = await http
          .get(synthUrl, headers: synthHeaders)
          .timeout(const Duration(seconds: 20));
      if (sResp.statusCode == 200 && sResp.bodyBytes.length > 500) {
        audioBytes = sResp.bodyBytes;
      } else {
        debugPrint(
            'ChatGptVoice synthesize status=${sResp.statusCode} len=${sResp.bodyBytes.length}');
      }
    }

    return ChatGptVoiceTurnResult(
      text: assistantText,
      audioBytes: audioBytes,
      conversationId: convId,
      messageId: respMsgId,
    );
  }
}

class ChatGptVoiceTurnResult {
  final String text;
  final Uint8List? audioBytes;
  final String? conversationId;
  final String? messageId;

  const ChatGptVoiceTurnResult({
    required this.text,
    this.audioBytes,
    this.conversationId,
    this.messageId,
  });
}
