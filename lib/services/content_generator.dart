import 'dart:convert';
import '../models/social_content.dart';
import 'claude_chat_service.dart';

class GeneratedPost {
  final String body;
  final String hashtags;

  const GeneratedPost({required this.body, required this.hashtags});
}

/// Writes social posts with Claude, using the signed-in account.
class ContentGenerator {
  final ClaudeChatService chatService;

  // Enough for the longest batch: 5 LinkedIn posts of ~750 tokens each.
  static const int _maxTokens = 4096;

  ContentGenerator({required this.chatService});

  Future<List<GeneratedPost>> generate({
    required SocialProfile profile,
    required String topic,
    required int count,
    required String model,
  }) async {
    final stream = chatService.sendMessageStream(
      conversation: [
        ChatMessage(role: 'user', content: buildPrompt(profile: profile, topic: topic, count: count)),
      ],
      model: model,
      maxTokens: _maxTokens,
    );

    var reply = '';
    await for (final msg in stream) {
      reply = msg.content;
    }
    return parsePosts(reply);
  }

  static String buildPrompt({
    required SocialProfile profile,
    required String topic,
    required int count,
  }) {
    final platform = profile.platform;
    final voice = profile.voice.trim();
    return [
      'Write $count distinct ${platform.label} post(s) for the account ${profile.handle}.',
      'Topic: $topic',
      if (voice.isNotEmpty) 'Account voice and audience: $voice',
      'Use the length and style that perform well on ${platform.label}. '
          'Body and hashtags together must stay under ${platform.maxLength} characters.',
      'Reply with only a JSON array and no other text, in this form:',
      '[{"body": "post text without hashtags", "hashtags": ["#tag"]}]',
    ].join('\n');
  }

  /// Throws a [FormatException] if the reply holds no usable posts, for example
  /// when it was cut off before the closing bracket.
  static List<GeneratedPost> parsePosts(String reply) {
    final start = reply.indexOf('[');
    final end = reply.lastIndexOf(']');
    if (start == -1 || end <= start) {
      throw const FormatException('Claude did not return any posts. Please try again.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(reply.substring(start, end + 1));
    } on FormatException {
      throw const FormatException('Claude returned an unreadable reply. Please try again.');
    }

    final posts = <GeneratedPost>[];
    for (final item in decoded is List ? decoded : const []) {
      if (item is! Map) continue;
      final body = item['body'];
      if (body is! String || body.trim().isEmpty) continue;
      posts.add(GeneratedPost(body: body.trim(), hashtags: _normalizeHashtags(item['hashtags'])));
    }
    if (posts.isEmpty) {
      throw const FormatException('Claude did not return any posts. Please try again.');
    }
    return posts;
  }

  static String _normalizeHashtags(Object? raw) {
    final tags = raw is List ? raw.whereType<String>() : (raw is String ? raw.split(RegExp(r'\s+')) : const <String>[]);
    return tags
        .map((t) => t.trim().replaceFirst(RegExp(r'^#+'), ''))
        .where((t) => t.isNotEmpty)
        .map((t) => '#$t')
        .join(' ');
  }
}
