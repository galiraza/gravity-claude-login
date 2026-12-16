import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'claude_chat_service.dart'; // ChatMessage
import 'metaai_oauth_service.dart';

/// Service implementing chat with Meta AI (https://www.meta.ai) using extracted WebView session.
class MetaAiChatService {
  static const MethodChannel _metaAiChannel =
      MethodChannel('com.example.gravity_login/metaai');
  final MetaAiOAuthService oauthService;

  MetaAiChatService({required this.oauthService});

  static const List<String> availableModels = [
    'meta-ai-default',
    'llama-4-maverick',
    'llama-3.3-70b',
  ];

  static const Map<String, (String name, String desc)> modelInfo = {
    'meta-ai-default': (
      'Meta AI (Auto)',
      'Default Meta AI model with web search'
    ),
    'llama-4-maverick': (
      'Llama 4 Maverick',
      'Latest flagship multimodal Llama model'
    ),
    'llama-3.3-70b': (
      'Llama 3.3 70B',
      'High-speed open reasoning model'
    ),
  };

  static const String defaultModel = 'meta-ai-default';

  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
  }) async* {
    final creds = oauthService.credentials;
    if (creds == null || creds.isExpired()) {
      throw Exception(
          'Not connected to Meta AI. Please sign in with Meta AI WebView.');
    }

    final prompt = conversation.isNotEmpty ? conversation.last.content.trim() : '';
    if (prompt.isEmpty) return;

    if (!kIsWeb && Platform.isAndroid) {
      final rawBody = await _metaAiChannel
          .invokeMethod<String>(
            'sendPrompt',
            {
              'prompt': prompt,
              'cookies': creds.cookies,
              'lsd': creds.lsd ?? '',
              'fbDtsg': creds.fbDtsg ?? '',
            },
          )
          .timeout(const Duration(seconds: 30));
      if (rawBody == null || rawBody.trim().isEmpty) {
        throw Exception('Meta AI returned an empty response.');
      }

      String latestText = '';
      for (final line in const LineSplitter().convert(rawBody)) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('{')) continue;
        try {
          final json = jsonDecode(trimmed) as Map<String, dynamic>;
          final node = json['data']?['node'];
          final botMsg = node?['bot_response_message'];
          final snippet = botMsg?['snippet'] as String?;
          if (snippet != null && snippet.isNotEmpty) {
            latestText = snippet;
          }
        } catch (_) {}
      }

      if (latestText.isEmpty) {
        latestText = rawBody.trim();
      }

      yield ChatMessage(
        role: 'assistant',
        content: latestText,
        isStreaming: false,
      );
      return;
    }

    final uri = Uri.parse('https://www.meta.ai/api/graphql/');
    final variables = jsonEncode({
      'message': {'sensitive_string_value': prompt},
      'externalConversationId': null,
      'offlineThreadingId': DateTime.now().millisecondsSinceEpoch.toString(),
      'suggestedPromptIndex': null,
      'flashVideoRecapInput': {'images': []},
      'flashPreviewInput': null,
      'promptPrefix': null,
      'entrypoint': 'ABRA__CHAT_INPUT',
      'icebreaker_type': 'TEXT',
      '__relay_internal__pv__AbraDebugDevOnlyrelayprovider': false,
      '__relay_internal__pv__AbraHasNuxMessageComposerrelayprovider': false,
      '__relay_internal__pv__AbraSurfaceNuxIDrelayprovider': '12177',
      '__relay_internal__pv__AbraFileUploadsEnabledrelayprovider': false,
    });

    final formFields = <String, String>{
      'fb_api_caller_class': 'RelayModern',
      'fb_api_req_friendly_name': 'useAbraSendMessageMutation',
      'variables': variables,
      'doc_id': '8572984839405988',
      if (creds.lsd != null && creds.lsd!.isNotEmpty) 'lsd': creds.lsd!,
      if (creds.fbDtsg != null && creds.fbDtsg!.isNotEmpty)
        'fb_dtsg': creds.fbDtsg!,
    };

    final request = http.Request('POST', uri)
      ..headers.addAll({
        'Cookie': creds.cookies,
        'Origin': 'https://www.meta.ai',
        'Referer': 'https://www.meta.ai/',
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        if (creds.lsd != null && creds.lsd!.isNotEmpty)
          'X-FB-LSD': creds.lsd!,
        'X-FB-Friendly-Name': 'useAbraSendMessageMutation',
      })
      ..bodyFields = formFields;

    final client = http.Client();
    http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await client.send(request);
    } catch (e) {
      client.close();
      throw Exception('Network error connecting to Meta AI: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final errBody = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception('Meta AI error (${streamedResponse.statusCode}): $errBody');
    }

    var latestText = '';
    try {
      final lines = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('{')) continue;
        try {
          final json = jsonDecode(trimmed) as Map<String, dynamic>;
          final node = json['data']?['node'];
          final botMsg = node?['bot_response_message'];
          final snippet = botMsg?['snippet'] as String?;
          if (snippet != null && snippet.isNotEmpty) {
            latestText = snippet;
            yield ChatMessage(
              role: 'assistant',
              content: latestText,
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
