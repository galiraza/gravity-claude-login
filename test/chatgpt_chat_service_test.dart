import 'package:flutter_test/flutter_test.dart';
import 'package:gravity_login/models/credentials.dart';
import 'package:gravity_login/services/chatgpt_chat_service.dart';
import 'package:gravity_login/services/chatgpt_oauth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ChatGPT Models & Architecture', () {
    test('availableModels contains the active ChatGPT models', () {
      expect(ChatGptChatService.availableModels, contains('gpt-6-luna'));
      expect(ChatGptChatService.availableModels, contains('gpt-5.6-terra'));
      expect(ChatGptChatService.availableModels, contains('gpt-5.6-luna'));
      expect(ChatGptChatService.availableModels, contains('gpt-reserve'));
    });

    test('defaultModel is gpt-6-luna', () {
      expect(ChatGptChatService.defaultModel, 'gpt-6-luna');
      expect(ChatGptChatService.modelInfo['gpt-6-luna']?.$1, 'GPT-6 Luna');
    });

    test('ChatGptOAuthService constants and PKCE generation', () async {
      final oauth = ChatGptOAuthService();
      expect(ChatGptOAuthService.clientId, 'app_EMoamEEZ73f0CkXaXp7hrann');
      expect(ChatGptOAuthService.authorizeUrl, 'https://auth.openai.com/api/accounts/authorize');
      expect(ChatGptOAuthService.tokenUrl, 'https://auth.openai.com/oauth/token');

      final url = await oauth.startAuthorization();
      expect(url, contains('auth.openai.com/api/accounts/authorize'));
      expect(url, contains('client_id=app_EMoamEEZ73f0CkXaXp7hrann'));
      expect(url, contains('code_challenge='));
      expect(url, contains('code_challenge_method=S256'));
    });

    test('ChatGptCredentials serialization and expiration', () {
      final now = DateTime.now();
      final creds = ChatGptCredentials(
        accessToken: 'test-access',
        refreshToken: 'test-refresh',
        accountId: 'acc-12345',
        expiresAt: now.add(const Duration(hours: 1)),
        refreshTokenExpiresAt: now.add(const Duration(days: 30)),
        connectedAt: now,
        email: 'test@openai.com',
      );

      final jsonMap = creds.toJson();
      expect(jsonMap['accessToken'], 'test-access');
      expect(jsonMap['accountId'], 'acc-12345');

      final deserialized = ChatGptCredentials.fromJson(jsonMap);
      expect(deserialized.accessToken, 'test-access');
      expect(deserialized.accountId, 'acc-12345');
      expect(deserialized.isExpiringSoon(const Duration(minutes: 5)), isFalse);
    });
  });
}
