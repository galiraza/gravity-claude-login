import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gravity_login/models/credentials.dart';
import 'package:gravity_login/services/deepseek_chat_service.dart';
import 'package:gravity_login/services/deepseek_oauth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DeepSeek Models & Architecture', () {
    test('availableModels contains DeepSeek-R1 and DeepSeek-V3', () {
      expect(DeepSeekChatService.availableModels, contains('deepseek-r1'));
      expect(DeepSeekChatService.availableModels, contains('deepseek-v3'));
    });

    test('defaultModel is deepseek-r1', () {
      expect(DeepSeekChatService.defaultModel, 'deepseek-r1');
      expect(
          DeepSeekChatService.modelInfo['deepseek-r1']?.$1, 'DeepSeek-R1 (Thinking)');
      expect(DeepSeekChatService.modelInfo['deepseek-v3']?.$1, 'DeepSeek-V3 (Chat)');
    });

    test('DeepSeekCredentials serialization and expiration', () {
      final now = DateTime.now();
      final creds = DeepSeekCredentials(
        userToken: 'test-user-token-xyz',
        email: 'user@deepseek.com',
        userId: 'usr_12345',
        expiresAt: now.add(const Duration(days: 90)),
        connectedAt: now,
      );

      final jsonMap = creds.toJson();
      expect(jsonMap['userToken'], 'test-user-token-xyz');
      expect(jsonMap['email'], 'user@deepseek.com');
      expect(jsonMap['userId'], 'usr_12345');
      expect(creds.isExpired(), isFalse);

      final roundTrip = DeepSeekCredentials.fromJson(jsonMap);
      expect(roundTrip.userToken, 'test-user-token-xyz');
      expect(roundTrip.email, 'user@deepseek.com');
      expect(roundTrip.userId, 'usr_12345');
    });

    test('DeepSeekOAuthService importUserToken parses raw and JSON values', () async {
      final oauth = DeepSeekOAuthService();
      final creds1 = await oauth.importUserToken('my_raw_user_token_1234567890');
      expect(creds1.userToken, 'my_raw_user_token_1234567890');

      final creds2 = await oauth.importUserToken(
          '{"userToken": "json_token_999", "email": "test@mail.com"}');
      expect(creds2.userToken, 'json_token_999');
      expect(creds2.email, 'test@mail.com');
    });
  });
}
