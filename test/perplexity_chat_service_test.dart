import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gravity_login/models/credentials.dart';
import 'package:gravity_login/services/perplexity_chat_service.dart';
import 'package:gravity_login/services/perplexity_oauth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Perplexity Models & Architecture', () {
    test('availableModels contains Sonar Reasoning and Search models', () {
      expect(PerplexityChatService.availableModels, contains('sonar-reasoning-pro'));
      expect(PerplexityChatService.availableModels, contains('sonar-reasoning'));
      expect(PerplexityChatService.availableModels, contains('sonar-pro'));
      expect(PerplexityChatService.availableModels, contains('sonar'));
      expect(PerplexityChatService.availableModels, contains('sonar-image'));
    });

    test('defaultModel is sonar-reasoning-pro', () {
      expect(PerplexityChatService.defaultModel, 'sonar-reasoning-pro');
      expect(
        PerplexityChatService.modelInfo['sonar-reasoning-pro']?.$1,
        'Sonar Reasoning Pro (Thinking)',
      );
      expect(
        PerplexityChatService.modelInfo['sonar']?.$1,
        'Sonar (Fast Search)',
      );
    });

    test('PerplexityCredentials serialization and expiration', () {
      final now = DateTime.now();
      final creds = PerplexityCredentials(
        apiKey: 'pplx-test-api-key-1234567890',
        email: 'pro@perplexity.ai',
        expiresAt: now.add(const Duration(days: 365)),
        connectedAt: now,
      );

      final jsonMap = creds.toJson();
      expect(jsonMap['apiKey'], 'pplx-test-api-key-1234567890');
      expect(jsonMap['email'], 'pro@perplexity.ai');
      expect(creds.isExpired(), isFalse);

      final roundTrip = PerplexityCredentials.fromJson(jsonMap);
      expect(roundTrip.apiKey, 'pplx-test-api-key-1234567890');
      expect(roundTrip.email, 'pro@perplexity.ai');
    });

    test('PerplexityOAuthService importApiKey parses raw keys and JSON values', () async {
      final oauth = PerplexityOAuthService();
      final creds1 = await oauth.importApiKey('pplx-my-secret-key-999');
      expect(creds1.apiKey, 'pplx-my-secret-key-999');
      expect(oauth.isConnected, isTrue);

      final creds2 = await oauth.importApiKey(
          '{"apiKey": "pplx-json-key-888", "email": "dev@pplx.ai"}');
      expect(creds2.apiKey, 'pplx-json-key-888');
      expect(creds2.email, 'dev@pplx.ai');

      final creds3 = await oauth.importApiKey('Bearer pplx-bearer-key-777');
      expect(creds3.apiKey, 'pplx-bearer-key-777');
    });

    test('PerplexityOAuthService disconnect clears credentials', () async {
      final oauth = PerplexityOAuthService();
      await oauth.importApiKey('pplx-test-key');
      expect(oauth.isConnected, isTrue);

      await oauth.disconnect();
      expect(oauth.isConnected, isFalse);
      expect(oauth.credentials, isNull);
    });
  });
}
