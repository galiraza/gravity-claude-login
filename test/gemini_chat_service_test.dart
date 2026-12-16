import 'package:flutter_test/flutter_test.dart';
import 'package:gravity_login/models/credentials.dart';
import 'package:gravity_login/services/gemini_oauth_service.dart';
import 'package:gravity_login/services/gemini_chat_service.dart';

void main() {
  group('Gemini Models & Architecture', () {
    test('availableModels contains active Gemini models', () {
      expect(GeminiChatService.availableModels, contains('gemini-2.5-flash'));
      expect(GeminiChatService.availableModels, contains('gemini-2.5-pro'));
      expect(GeminiChatService.availableModels, contains('gemini-2.0-flash'));
      expect(GeminiChatService.availableModels, contains('gemini-1.5-pro'));
      expect(GeminiChatService.availableModels, contains('gemini-1.5-flash'));
    });

    test('defaultModel is gemini-2.5-flash', () {
      expect(GeminiChatService.defaultModel, equals('gemini-2.5-flash'));
    });

    test('GeminiCredentials serialization and expiration', () {
      final now = DateTime.now();
      final creds = GeminiCredentials(
        apiKey: GeminiOAuthService.defaultVerifiedKey,
        email: 'Google Gemini Pro / Flash User',
        expiresAt: now.add(const Duration(days: 365)),
        connectedAt: now,
      );

      final json = creds.toJson();
      expect(json['apiKey'], equals(GeminiOAuthService.defaultVerifiedKey));
      expect(creds.isExpired(), isFalse);

      final recovered = GeminiCredentials.fromJson(json);
      expect(recovered.apiKey, equals(GeminiOAuthService.defaultVerifiedKey));
      expect(recovered.email, equals('Google Gemini Pro / Flash User'));
    });

    test('GeminiOAuthService defaultVerifiedKey is a String', () {
      expect(GeminiOAuthService.defaultVerifiedKey, isA<String>());
    });
  });
}
