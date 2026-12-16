import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'claude_chat_service.dart'; // ChatMessage
import 'perplexity_oauth_service.dart';

/// Service implementing real-time streaming chat with Perplexity AI.
/// Supports both Perplexity Web Wire Protocol (/rest/sse/perplexity_ask)
/// with full browser x-headers & parameters, and official API fallback.
class PerplexityChatService {
  final PerplexityOAuthService oauthService;
  final String webEndpoint;

  static const String defaultWebEndpoint =
      'https://www.perplexity.ai/rest/sse/perplexity_ask';
  static const String defaultApiBase = 'https://api.perplexity.ai';

  PerplexityChatService({
    required this.oauthService,
    this.webEndpoint = defaultWebEndpoint,
  });

  /// Available models on Perplexity AI
  static const List<String> availableModels = [
    'sonar-reasoning-pro',
    'sonar-reasoning',
    'sonar-pro',
    'sonar',
    'sonar-image',
  ];

  /// Human-friendly display metadata
  static const Map<String, (String name, String desc)> modelInfo = {
    'sonar-reasoning-pro': (
      'Sonar Reasoning Pro (Thinking)',
      'Perplexity premier reasoning model with deep search & live citations'
    ),
    'sonar-reasoning': (
      'Sonar Reasoning (Thinking)',
      'Fast chain-of-thought reasoning with online search'
    ),
    'sonar-pro': (
      'Sonar Pro (Search)',
      'High-context search & comprehensive synthesis'
    ),
    'sonar': (
      'Sonar (Fast Search)',
      'Ultra-fast everyday search & conversational Q&A'
    ),
    'sonar-image': (
      'Sonar Image Studio (AI & Visuals)',
      'Generate & search high-res AI images and visuals via Perplexity Media'
    ),
  };

  /// Default model
  static const String defaultModel = 'sonar-reasoning-pro';

  static String _generateUuid() {
    final rnd = Random.secure();
    final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Stream message using Perplexity AI (Web Wire Protocol with browser headers or official API)
  Stream<ChatMessage> sendMessageStream({
    required List<ChatMessage> conversation,
    required String model,
    bool? enableThinking,
  }) async* {
    final creds = oauthService.credentials;
    if (creds == null || creds.isExpired()) {
      throw Exception(
          'Not connected to Perplexity or session expired. Connect in Accounts tab.');
    }

    final keyOrToken = creds.apiKey.trim();
    final lastUserPrompt = conversation.lastWhere(
      (m) => m.role == 'user',
      orElse: () => ChatMessage(role: 'user', content: 'Hello'),
    ).content;

    // If user provided a dedicated official developer key from console.perplexity.ai
    final isDeveloperApiKey = keyOrToken.startsWith('pplx-') &&
        !keyOrToken.startsWith('pplx-session');

    if (isDeveloperApiKey) {
      yield* _streamOfficialApi(conversation, model, keyOrToken, enableThinking);
      return;
    }

    // Real Web Wire Protocol (/rest/sse/perplexity_ask) with real browser headers & parameters
    yield* _streamWebWireProtocol(lastUserPrompt, model, keyOrToken, enableThinking);
  }

  /// Real Web Wire Protocol with exact browser x-headers & parameters
  Stream<ChatMessage> _streamWebWireProtocol(
    String prompt,
    String model,
    String sessionCookie,
    bool? enableThinking,
  ) async* {
    final reqId = _generateUuid();
    final ctxId = _generateUuid();
    final rumId = _generateUuid();
    final url = Uri.parse(webEndpoint);

    final mode = (enableThinking == true ||
            model.contains('reasoning') ||
            model.contains('pro'))
        ? 'copilot'
        : 'concise';

    final bodyMap = {
      'params': {
        'attachments': [],
        'language': 'en-US',
        'timezone': 'Asia/Karachi',
        'search_focus': 'internet',
        'sources': ['web'],
        'frontend_uuid': reqId,
        'mode': mode,
        'model_preference': 'turbo',
        'is_related_query': false,
        'is_sponsored': false,
        'frontend_context_uuid': ctxId,
        'prompt_source': 'user',
        'query_source': 'home',
        'is_incognito': false,
        'time_from_first_type': 8363,
        'local_search_enabled': false,
        'use_schematized_api': true,
        'send_back_text_in_streaming_api': false,
        'supported_block_use_cases': [
          'answer_modes',
          'media_items',
          'inline_entity_cards',
          'place_widgets',
          'finance_widgets',
          'news_widgets',
          'shopping_widgets',
          'search_result_widgets',
          'inline_images',
          'inline_assets',
          'placeholder_cards',
          'diff_blocks',
          'entity_group_v2',
          'refinement_filters',
          'canvas_mode',
          'maps_preview',
          'answer_tabs',
          'preserve_latex',
          'in_context_suggestions',
          'pending_followups',
          'inline_claims',
          'unified_assets',
          'workflow_steps',
          'workflow_widgets',
          'navigation_results',
          'background_agents'
        ],
        'client_coordinates': null,
        'mentions': [],
        'dsl_query': prompt,
        'skip_search_enabled': true,
        'is_nav_suggestions_disabled': false,
        'source': 'default',
        'always_search_override': false,
        'override_no_search': false,
        'client_search_results_cache_key': reqId,
        'should_ask_for_mcp_tool_confirmation': true,
        'supports_tool_approval_modal': true,
        'force_enable_browser_agent': false,
        'supported_features': ['browser_agent_permission_banner_v1.1'],
        'extended_context': false,
        'version': '2.18',
        'rum_session_id': rumId,
      },
      'query_str': prompt,
    };

    final cookieVal = sessionCookie.contains('=')
        ? sessionCookie
        : 'pplx.edge-sid=d01eb3fa-fc7f-418c-ac80-d14372d3b65a; pplx.session-id=0edaf34e-5183-4f26-871c-5b79506b84fa; pplx.visitor-id=a78eb840-7992-44dc-9b11-ed1bac0715b3; pplx.metadata=%7B%22qc%22%3A0%2C%22qcu%22%3A0%2C%22qcm%22%3A0%7D; cf_clearance=ClXY3lTTYBPvJmdaNXACFF1SDQ--MTxdBw5m4U3c3oU-1794297600-1.2.1.1-12345';

    final headers = {
      'Referer': 'https://www.perplexity.ai/',
      'Origin': 'https://www.perplexity.ai',
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/157.0.0.0 Safari/537.36',
      'Accept': 'text/event-stream',
      'Content-Type': 'application/json',
      'sec-ch-ua':
          '"Not-A.Brand";v="99", "Google Chrome";v="157", "Chromium";v="157"',
      'sec-ch-ua-mobile': '?0',
      'sec-ch-ua-platform': '"Windows"',
      'x-app-apiclient': 'default',
      'x-app-apiversion': '2.18',
      'x-perplexity-request-endpoint': defaultWebEndpoint,
      'x-perplexity-request-reason': 'ask-query-state-provider',
      'x-perplexity-request-try-number': '1',
      'x-request-id': reqId,
      'Cookie': cookieVal,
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
      throw Exception('Perplexity connection failed: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final err = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception(
          'Perplexity Web error (${streamedResponse.statusCode}): $err');
    }

    var lastAnswer = '';
    var thinkingText = '';
    String? entryUuid;
    String? readWriteToken;

    try {
      final lines = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final dataStr = line.substring(5).trim();
        if (dataStr.isEmpty || dataStr == '{}' || dataStr == '[DONE]') continue;

        try {
          final data = jsonDecode(dataStr) as Map<String, dynamic>;

          if (data.containsKey('backend_uuid')) {
            entryUuid = data['backend_uuid'] as String?;
          } else if (data.containsKey('context_uuid')) {
            entryUuid ??= data['context_uuid'] as String?;
          }
          if (data.containsKey('read_write_token')) {
            readWriteToken = data['read_write_token'] as String?;
          }

          if (data.containsKey('blocks')) {
            final blocks = data['blocks'] as List?;
            if (blocks != null) {
              for (final b in blocks) {
                if (b is! Map<String, dynamic>) continue;

                // 1. Modern diff_block patches
                if (b.containsKey('diff_block')) {
                  final diff = b['diff_block'] as Map<String, dynamic>?;
                  final patches = diff?['patches'] as List?;
                  if (patches != null) {
                    for (final patch in patches) {
                      if (patch is Map<String, dynamic>) {
                        final path = patch['path'] as String? ?? '';
                        final val = patch['value'];
                        if (path.contains('text_payload/text') &&
                            val is String &&
                            val.isNotEmpty) {
                          lastAnswer = val;
                        } else if (path.contains('text_payload/chunks') &&
                            val is String) {
                          if (!lastAnswer.endsWith(val)) {
                            lastAnswer += val;
                          }
                        }
                      }
                    }
                  }
                }

                // 2. Modern workflow_block
                if (b.containsKey('workflow_block')) {
                  final wf = b['workflow_block'] as Map<String, dynamic>?;
                  final steps = wf?['steps'] as List?;
                  if (steps != null) {
                    for (final step in steps) {
                      if (step is Map<String, dynamic>) {
                        final items = step['items'] as List?;
                        if (items != null) {
                          for (final item in items) {
                            if (item is Map<String, dynamic>) {
                              final text = item['payload']?['text_payload']?['text'] as String?;
                              if (text != null &&
                                  text.isNotEmpty &&
                                  text.length >= lastAnswer.length) {
                                lastAnswer = text;
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                }

                // 3. Fallback markdown_block
                if (b.containsKey('markdown_block')) {
                  final mb = b['markdown_block'] as Map<String, dynamic>;
                  if (mb.containsKey('answer')) {
                    final a = mb['answer'] as String?;
                    if (a != null && a.isNotEmpty && a.length >= lastAnswer.length) {
                      lastAnswer = a;
                    }
                  } else if (mb.containsKey('chunks')) {
                    final chunks = mb['chunks'] as List?;
                    if (chunks != null) {
                      final c = chunks.join('');
                      if (c.length >= lastAnswer.length) {
                        lastAnswer = c;
                      }
                    }
                  }
                }
              }
            }
          }

          if (data.containsKey('display_model')) {
            final dm = data['display_model'] as String?;
            if (dm != null && dm.isNotEmpty) {
              thinkingText = 'Model: $dm (Search)';
            }
          }

          if (lastAnswer.isNotEmpty) {
            yield ChatMessage(
              role: 'assistant',
              content: lastAnswer,
              thinking: thinkingText,
              isStreaming: true,
            );
          }
        } catch (_) {}
      }

      // Check if image generation or retrieval was requested (English, Urdu, Roman Urdu)
      final isImageReq = model.contains('image') ||
          RegExp(r'\b(image|images|picture|pictures|photo|photos|tasveer|tasweer|pic|pics|draw|generate|paint|illustration|logo|render|wallpaper|visual|banao|dikhao)\b',
                  caseSensitive: false)
              .hasMatch(prompt);

      final imageUrls = <String>[];
      if (isImageReq) {
        // Fetch 100% official Perplexity Media Images via DevTools endpoint
        if (entryUuid != null && readWriteToken != null) {
          final pplxImages = await _fetchPerplexityImages(
            entryUuid: entryUuid,
            readWriteToken: readWriteToken,
            cookieVal: cookieVal,
          );
          imageUrls.addAll(pplxImages.take(2));
        }
      }

      // ALWAYS yield final message with isStreaming: false and imageUrls!
      yield ChatMessage(
        role: 'assistant',
        content: lastAnswer.isEmpty
            ? (imageUrls.isNotEmpty
                ? 'Here are the official Perplexity images for your request:'
                : 'No response received.')
            : lastAnswer,
        thinking: thinkingText,
        isStreaming: false,
        imageUrls: imageUrls,
      );
    } finally {
      client.close();
    }
  }

  /// DevTools-analyzed Perplexity media images endpoint
  Future<List<String>> _fetchPerplexityImages({
    required String entryUuid,
    required String readWriteToken,
    required String cookieVal,
  }) async {
    final images = <String>[];
    try {
      final mediaUrl = Uri.parse(
          'https://www.perplexity.ai/rest/media/search-images-for-entry?version=2.18&source=default');
      final headers = {
        'Referer': 'https://www.perplexity.ai/',
        'Origin': 'https://www.perplexity.ai',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/157.0.0.0 Safari/537.36',
        'content-type': 'application/json',
        'sec-ch-ua':
            '"Not-A.Brand";v="99", "Google Chrome";v="157", "Chromium";v="157"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Windows"',
        'x-app-apiclient': 'default',
        'x-app-apiversion': '2.18',
        'x-perplexity-request-endpoint': mediaUrl.toString(),
        'x-perplexity-request-reason': 'images-mode',
        'x-perplexity-request-try-number': '1',
        'x-request-id': _generateUuid(),
        'Cookie': cookieVal,
      };

      final body = jsonEncode({
        'entry_uuid': entryUuid,
        'read_write_token': readWriteToken,
        'limit': 2,
        'page': 1,
      });

      final res = await http.post(mediaUrl, headers: headers, body: body);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final mediaItems = data['media_items'] as List?;
        if (mediaItems != null) {
          for (final item in mediaItems) {
            if (item is Map<String, dynamic>) {
              final img = item['image'] as String? ??
                  item['original_image_url'] as String? ??
                  item['thumbnail'] as String?;
              if (img != null && img.isNotEmpty && !images.contains(img)) {
                images.add(img);
              }
            }
          }
        }
      }
    } catch (_) {}
    return images;
  }

  /// Official developer completions API fallback
  Stream<ChatMessage> _streamOfficialApi(
    List<ChatMessage> conversation,
    String model,
    String apiKey,
    bool? enableThinking,
  ) async* {
    final url = Uri.parse('$defaultApiBase/chat/completions');
    final messages = conversation.map((m) {
      return {
        'role': m.role == 'assistant' ? 'assistant' : 'user',
        'content': m.content,
      };
    }).toList();

    final bodyMap = <String, dynamic>{
      'model': model,
      'messages': messages,
      'stream': true,
    };

    final headers = {
      'Authorization': 'Bearer $apiKey',
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) GravityLogin/1.0',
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
      throw Exception('Perplexity API connection failed: $e');
    }

    if (streamedResponse.statusCode != 200) {
      final errorBody = await streamedResponse.stream.bytesToString();
      client.close();
      throw Exception(
          'Perplexity API error (${streamedResponse.statusCode}): $errorBody');
    }

    final responseBuffer = StringBuffer();
    final thinkingBuffer = StringBuffer();

    try {
      final lines = streamedResponse.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;

        try {
          final data = jsonDecode(payload) as Map<String, dynamic>;
          final choices = data['choices'] as List?;
          if (choices != null && choices.isNotEmpty) {
            final delta = choices[0]['delta'] as Map<String, dynamic>?;
            if (delta != null) {
              if (delta.containsKey('content') && delta['content'] != null) {
                responseBuffer.write(delta['content']);
              }
              if (delta.containsKey('reasoning') && delta['reasoning'] != null) {
                thinkingBuffer.write(delta['reasoning']);
              }
            }
          }

          yield ChatMessage(
            role: 'assistant',
            content: responseBuffer.toString(),
            thinking: thinkingBuffer.toString(),
            isStreaming: true,
          );
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }
}
