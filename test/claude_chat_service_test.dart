import 'package:flutter_test/flutter_test.dart';
import 'package:gravity_login/services/claude_chat_service.dart';

void main() {
  group('ClaudeChatService Models & Aliases', () {
    test('availableModels includes the active Anthropic models', () {
      expect(ClaudeChatService.availableModels, contains('claude-haiku-4-5'));
      expect(ClaudeChatService.availableModels, contains('claude-sonnet-5-5'));
      expect(ClaudeChatService.availableModels, contains('claude-opus-5-5'));
      expect(ClaudeChatService.availableModels, contains('claude-haiku-5-5'));
      expect(ClaudeChatService.availableModels, contains('claude-fable-5-1'));
    });

    test('defaultModel is claude-sonnet-5-5 and fallbackModel is claude-haiku-4-5', () {
      expect(ClaudeChatService.defaultModel, 'claude-sonnet-5-5');
      expect(ClaudeChatService.fallbackModel, 'claude-haiku-4-5');
      expect(ClaudeChatService.availableModels.first, ClaudeChatService.defaultModel);
      expect(ClaudeChatService.claudeCodeVersion, '2.1.318');
    });

    test('resolveModel resolves Claude Code aliases properly', () {
      expect(ClaudeChatService.resolveModel('sonnet'), 'claude-sonnet-5-5');
      expect(ClaudeChatService.resolveModel('opus'), 'claude-opus-5-5');
      expect(ClaudeChatService.resolveModel('haiku'), 'claude-haiku-5-5');
      expect(ClaudeChatService.resolveModel('fable'), 'claude-fable-5-1');

      // Case-insensitivity and whitespace
      expect(ClaudeChatService.resolveModel(' SONNET '), 'claude-sonnet-5-5');
      expect(ClaudeChatService.resolveModel('Haiku'), 'claude-haiku-5-5');

      // Pass-through for full model names
      expect(
        ClaudeChatService.resolveModel('claude-sonnet-5-5'),
        'claude-sonnet-5-5',
      );
      expect(
        ClaudeChatService.resolveModel('claude-haiku-4-5'),
        'claude-haiku-4-5',
      );
    });

    test('computeContentHash generates 5-char hex digest', () {
      final hash = ClaudeChatService.computeContentHash([
        ChatMessage(role: 'user', content: 'Hello'),
      ]);
      expect(hash.length, 5);
      expect(RegExp(r'^[0-9a-f]{5}$').hasMatch(hash), isTrue);
    });

    test('betasFor includes required OAuth and Claude Code headers', () {
      final betas = ClaudeChatService.betasFor('claude-sonnet-5-5', false);
      expect(betas, contains('claude-code-20250219'));
      expect(betas, contains('oauth-2025-04-20'));
      expect(betas, contains('interleaved-thinking-2025-05-14'));
      expect(betas, contains('prompt-caching-scope-2026-01-05'));

      // Alias resolution
      final aliasBetas = ClaudeChatService.betasFor('sonnet', false);
      expect(aliasBetas, contains('claude-code-20250219'));
      expect(aliasBetas, contains('oauth-2025-04-20'));

      // Opus 1m context beta
      final opusBetas = ClaudeChatService.betasFor('claude-opus-5-5', false);
      expect(opusBetas, contains('context-1m-2025-08-07'));
    });

    test('thinkingFor configures adaptive vs legacy thinking appropriately', () {
      // Disabled on 5.x models uses omitted display
      expect(ClaudeChatService.thinkingFor('claude-sonnet-5-5', false)?['display'], 'omitted');

      // Latest 5.5 / 5.x models use adaptive thinking
      final sonnet55 = ClaudeChatService.thinkingFor('claude-sonnet-5-5', true);
      expect(sonnet55?['type'], 'adaptive');
      expect(sonnet55?['display'], 'summarized');

      final haiku55 = ClaudeChatService.thinkingFor('claude-haiku-5-5', true);
      expect(haiku55?['type'], 'adaptive');

      final opus55 = ClaudeChatService.thinkingFor('claude-opus-5-5', true);
      expect(opus55?['type'], 'adaptive');

      // Aliases also use adaptive thinking
      final sonnetAlias = ClaudeChatService.thinkingFor('sonnet', true);
      expect(sonnetAlias?['type'], 'adaptive');

      // Legacy 4.x models use budget_tokens when enabled, null when disabled
      expect(ClaudeChatService.thinkingFor('claude-haiku-4-5', false), isNull);
      final haiku45 = ClaudeChatService.thinkingFor('claude-haiku-4-5', true);
      expect(haiku45?['type'], 'enabled');
      expect(haiku45?['budget_tokens'], 1024);
    });

    test('outputConfigFor configures medium effort on 5.x models and null on legacy', () {
      expect(ClaudeChatService.outputConfigFor('claude-sonnet-5-5')?['effort'], 'medium');
      expect(ClaudeChatService.outputConfigFor('claude-opus-5-5')?['effort'], 'medium');
      expect(ClaudeChatService.outputConfigFor('claude-haiku-4-5'), isNull);
    });

    test('systemPromptFor includes billing header block and persona block', () {
      final prompt = ClaudeChatService.systemPromptFor('cc_version=2.1.318.0; cc_entrypoint=cli; cch=00000;');
      expect(prompt.length, 2);
      expect(prompt[0]['text'], contains('x-anthropic-billing-header:'));
      expect(prompt[0]['text'], contains('2.1.318'));
      expect(prompt[1]['text'], contains("Claude Code"));
    });
  });
}
