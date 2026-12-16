import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'claude_chat_service.dart'; // ChatMessage
import 'gemini_oauth_service.dart';

/// Service implementing real-time streaming chat with Google Gemini AI.
/// Calls streamGenerateContent SSE endpoint directly.
class GeminiChatService {
  final GeminiOAuthService oauthService;
  final String baseEndpoint;

  static const String defaultEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  GeminiChatService({
    required this.oauthService,
    this.baseEndpoint = defaultEndpoint,
  });

  /// Available Gemini models
  static const List<String> availableModels = [
    'gemini-2.5-flash',
    'gemini-2.5-pro',
    'gemini-2.0-flash',
    'gemini-1.5-pro',
    'gemini-1.5-flash',
  ];

  /// Human-friendly display metadata
  static const Map<String, (String name, String desc)> modelInfo = {
    'gemini-2.5-flash': (
      'Gemini 2.5 Flash',
      'Ultra-fast, high-efficiency multimodal model (Recommended)'
    ),
    'gemini-2.5-pro': (
      'Gemini 2.5 Pro',
      'Google flagship reasoning model for complex tasks and coding'
    ),
    'gemini-2.0-flash': (
      'Gemini 2.0 Flash',
      'Next-generation low-latency model for real-time interactions'
    ),
    'gemini-1.5-pro': (
      'Gemini 1.5 Pro',
      'Deep analytical reasoning with 1M context window'
    ),
    'gemini-1.5-flash': (
      'Gemini 1.5 Flash',
      'Fast, versatile model for everyday tasks and summaries'
    ),
  };

  /// Default model
  static const String defaultModel = 'gemini-2.5-flash';

  /// Stream message using Google Gemini streamGenerateContent API
  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
    bool? enableThinking,
  }) async* {
    final creds = oauthService.credentials;
    if (creds == null || creds.isExpired()) {
      throw Exception(
          'Not connected to Google Gemini or session expired. Please connect in Login / OAuth & Auth.');
    }

    if (creds.authType == 'gemini_web') {
      yield* _sendGeminiWebStream(
        conversation: conversation,
        snlm0e: creds.apiKey,
        cookies: creds.cookies ?? '',
        bl: creds.bl,
        fsid: creds.fsid,
      );
      return;
    }

    final apiKey = creds.apiKey;
    final resolvedModel = model.trim().isEmpty ? defaultModel : model.trim();

    // Format messages for Gemini API
    String? systemInstruction;
    final contents = <Map<String, dynamic>>[];

    for (final m in conversation) {
      final text = m.content.trim();
      if (text.isEmpty) continue;

      if (m.role == 'system') {
        systemInstruction = (systemInstruction == null)
            ? text
            : '$systemInstruction\n\n$text';
        continue;
      }

      final geminiRole = (m.role == 'assistant') ? 'model' : 'user';

      // Gemini requires alternating turns: merge if consecutive turns have same role
      if (contents.isNotEmpty && contents.last['role'] == geminiRole) {
        final parts = contents.last['parts'] as List<Map<String, dynamic>>;
        parts.add({'text': text});
      } else {
        contents.add({
          'role': geminiRole,
          'parts': <Map<String, dynamic>>[
            {'text': text}
          ],
        });
      }
    }

    if (contents.isEmpty || contents.first['role'] != 'user') {
      contents.insert(0, {
        'role': 'user',
        'parts': <Map<String, dynamic>>[
          {'text': 'Hello'}
        ],
      });
    }

    final bodyMap = <String, dynamic>{
      'contents': contents,
      'generationConfig': {
        'temperature': 0.7,
      },
    };

    if (systemInstruction != null && systemInstruction.isNotEmpty) {
      bodyMap['systemInstruction'] = {
        'parts': [
          {'text': systemInstruction}
        ]
      };
    }

    final isOAuth = creds.authType == 'oauth' || apiKey.startsWith('ya29.');
    final url = Uri.parse(
      isOAuth
          ? '$baseEndpoint/$resolvedModel:streamGenerateContent?alt=sse'
          : '$baseEndpoint/$resolvedModel:streamGenerateContent?alt=sse&key=$apiKey',
    );

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
    };
    if (isOAuth) {
      headers['Authorization'] = 'Bearer $apiKey';
    } else {
      headers['x-goog-api-key'] = apiKey;
    }

    final request = http.Request('POST', url)
      ..headers.addAll(headers)
      ..body = jsonEncode(bodyMap);

    final client = http.Client();
    http.StreamedResponse streamedResponse;

    try {
      streamedResponse = await client.send(request);
    } catch (e) {
      client.close();
      throw Exception('Network error connecting to Gemini API: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final errBody = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception('Gemini error (${streamedResponse.statusCode}): $errBody');
    }

    var accumulatedContent = '';

    try {
      final lines = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final rawJson = line.substring(5).trim();
        if (rawJson.isEmpty || rawJson == '[DONE]') continue;

        try {
          final data = jsonDecode(rawJson) as Map<String, dynamic>;
          final candidates = data['candidates'] as List?;
          if (candidates != null && candidates.isNotEmpty) {
            final candidate = candidates[0] as Map<String, dynamic>;
            final content = candidate['content'] as Map<String, dynamic>?;
            if (content != null) {
              final parts = content['parts'] as List?;
              if (parts != null) {
                for (final p in parts) {
                  if (p is Map<String, dynamic> && p['text'] != null) {
                    accumulatedContent += p['text'] as String;
                  }
                }
              }
            }
          }

          yield ChatMessage(
            role: 'assistant',
            content: accumulatedContent,
            isStreaming: true,
          );
        } catch (e) {
          debugPrint('Gemini SSE parse warning: $e');
        }
      }
    } finally {
      client.close();
    }
  }

  /// Stream message using Gemini Web (gemini.google.com) session cookies & SNlM0e
  Stream<ChatMessage> _sendGeminiWebStream({
    required List<ChatMessage> conversation,
    required String snlm0e,
    required String cookies,
    String? bl,
    String? fsid,
  }) async* {
    // Build prompt from recent conversation
    final buffer = StringBuffer();
    for (final m in conversation) {
      final text = m.content.trim();
      if (text.isEmpty) continue;
      if (conversation.length == 1) {
        buffer.write(text);
      } else {
        buffer.writeln('${m.role == 'assistant' ? 'Assistant' : 'User'}: $text');
      }
    }
    final prompt = buffer.toString().trim();
    if (prompt.isEmpty) return;

    final reqId = (DateTime.now().millisecondsSinceEpoch % 900000) + 100000;
    final resolvedBl = (bl != null && bl.isNotEmpty)
        ? bl
        : 'boq_assistant-bard-web-server_20250219.06_p0';
    final queryParams = <String, String>{
      'bl': resolvedBl,
      if (fsid != null && fsid.isNotEmpty) 'f.sid': fsid,
      'hl': 'en',
      '_reqid': '$reqId',
      'rt': 'c',
    };

    final uri = Uri.https(
      'gemini.google.com',
      '/_/BardChatUi/data/assistant.lamda.BardFrontendService/StreamGenerate',
      queryParams,
    );

    final innerPayload = jsonEncode([
      [prompt],
      null,
      null,
    ]);
    final fReq = jsonEncode([null, innerPayload]);
    final body =
        'f.req=${Uri.encodeQueryComponent(fReq)}&at=${Uri.encodeQueryComponent(snlm0e)}&';

    final request = http.Request('POST', uri)
      ..headers.addAll({
        'Cookie': cookies,
        'Origin': 'https://gemini.google.com',
        'Referer': 'https://gemini.google.com/',
        'X-Same-Domain': '1',
        'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      })
      ..body = body;

    final client = http.Client();
    http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await client.send(request);
    } catch (e) {
      client.close();
      throw Exception('Network error connecting to Gemini Web: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final errBody = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception(
          'Gemini Web error (${streamedResponse.statusCode}): $errBody');
    }

    var latestText = '';
    try {
      final lines = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('[[')) continue;
        try {
          final outer = jsonDecode(trimmed);
          if (outer is! List) continue;
          for (final item in outer) {
            if (item is List &&
                item.length >= 3 &&
                item[0] == 'wrb.fr' &&
                item[2] is String) {
              final inner = jsonDecode(item[2] as String);
              if (inner is List && inner.length > 4 && inner[4] is List) {
                final candidates = inner[4] as List;
                if (candidates.isNotEmpty && candidates[0] is List) {
                  final firstCand = candidates[0] as List;
                  if (firstCand.length > 1 &&
                      firstCand[1] is List &&
                      (firstCand[1] as List).isNotEmpty) {
                    final text = (firstCand[1] as List)[0];
                    if (text is String && text.isNotEmpty) {
                      latestText = text;
                      yield ChatMessage(
                        role: 'assistant',
                        content: latestText,
                        isStreaming: true,
                      );
                    }
                  }
                }
              }
            }
          }
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }
}
