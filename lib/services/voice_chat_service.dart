import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Service managing Speech-to-Text and Text-to-Speech for ChatGPT-like Voice Chat.
class VoiceChatService {
  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  static const MethodChannel _audioChannel =
      MethodChannel('com.example.gravity_login/audio');

  bool _speechInitialized = false;
  bool _isListening = false;
  bool _isPlaying = false;
  bool _autoSpeakEnabled = false;
  String? _currentlySpeakingText;

  bool get isListening => _isListening;
  bool get isPlaying => _isPlaying;
  bool get autoSpeakEnabled => _autoSpeakEnabled;
  bool get isSpeechAvailable => _speechInitialized;
  String? get currentlySpeakingText => _currentlySpeakingText;

  final ValueNotifier<bool> isListeningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isPlayingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> currentlySpeakingNotifier =
      ValueNotifier<String?>(null);
  final ValueNotifier<String> liveWordsNotifier = ValueNotifier<String>('');

  VoiceChatService() {
    _initTts();
    _initAudioChannel();
  }

  void _initAudioChannel() {
    _audioChannel.setMethodCallHandler((call) async {
      if (call.method == 'onPlaybackComplete') {
        _isPlaying = false;
        _currentlySpeakingText = null;
        isPlayingNotifier.value = false;
        currentlySpeakingNotifier.value = null;
      }
    });
  }

  void setAutoSpeak(bool enabled) {
    _autoSpeakEnabled = enabled;
  }

  static const List<String> availableVoices = [
    'breeze',
    'cove',
    'ember',
    'juniper',
    'sol',
    'vale',
  ];

  Future<void> setVoiceProfile(String voice) async {
    try {
      await _selectNaturalVoice(voice);
      switch (voice.toLowerCase()) {
        case 'breeze':
          await _tts.setPitch(1.12);
          await _tts.setSpeechRate(0.52);
          break;
        case 'cove':
          await _tts.setPitch(0.92);
          await _tts.setSpeechRate(0.49);
          break;
        case 'ember':
          await _tts.setPitch(1.04);
          await _tts.setSpeechRate(0.54);
          break;
        case 'juniper':
          await _tts.setPitch(1.16);
          await _tts.setSpeechRate(0.50);
          break;
        case 'sol':
          await _tts.setPitch(1.00);
          await _tts.setSpeechRate(0.51);
          break;
        case 'vale':
          await _tts.setPitch(0.88);
          await _tts.setSpeechRate(0.47);
          break;
        default:
          await _tts.setPitch(1.0);
          await _tts.setSpeechRate(0.5);
      }
    } catch (e) {
      debugPrint('VoiceChatService setVoiceProfile error: $e');
    }
  }

  Future<void> _selectNaturalVoice(String profile) async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return;
      final enUsVoices = raw
          .whereType<Map>()
          .map((m) => Map<String, String>.from(
              m.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))))
          .where((v) => (v['locale'] ?? '').toLowerCase() == 'en-us')
          .toList();
      if (enUsVoices.isEmpty) return;

      // Prefer Google network/neural voices over robotic offline voices
      final networkVoices = enUsVoices
          .where((v) => (v['name'] ?? '').toLowerCase().contains('network'))
          .toList();
      final pool = networkVoices.isNotEmpty ? networkVoices : enUsVoices;
      final idx = availableVoices.indexOf(profile.toLowerCase());
      final chosen = pool[(idx >= 0 ? idx : 0) % pool.length];
      await _tts.setVoice({
        'name': chosen['name'] ?? '',
        'locale': chosen['locale'] ?? 'en-US',
      });
    } catch (_) {}
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5); // Natural conversational pace
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);

      _tts.setStartHandler(() {
        _isPlaying = true;
        isPlayingNotifier.value = true;
      });

      _tts.setCompletionHandler(() {
        _isPlaying = false;
        _currentlySpeakingText = null;
        isPlayingNotifier.value = false;
        currentlySpeakingNotifier.value = null;
      });

      _tts.setCancelHandler(() {
        _isPlaying = false;
        _currentlySpeakingText = null;
        isPlayingNotifier.value = false;
        currentlySpeakingNotifier.value = null;
      });

      _tts.setErrorHandler((msg) {
        _isPlaying = false;
        _currentlySpeakingText = null;
        isPlayingNotifier.value = false;
        currentlySpeakingNotifier.value = null;
        debugPrint('TTS Error: $msg');
      });
    } catch (e) {
      debugPrint('VoiceChatService TTS init error: $e');
    }
  }

  Future<bool> initSpeech() async {
    if (_speechInitialized) return true;
    try {
      _speechInitialized = await _speech.initialize(
        onError: (val) {
          debugPrint('STT Error: ${val.errorMsg}');
          _isListening = false;
          isListeningNotifier.value = false;
        },
        onStatus: (val) {
          debugPrint('STT Status: $val');
          if (val == 'done' || val == 'notListening') {
            _isListening = false;
            isListeningNotifier.value = false;
          }
        },
      );
      return _speechInitialized;
    } catch (e) {
      debugPrint('VoiceChatService STT init error: $e');
      return false;
    }
  }

  /// Start listening to microphone and transcribing user voice
  Future<void> startListening({
    required Function(String recognizedWords, bool isFinal) onResult,
    String? localeId,
  }) async {
    if (!_speechInitialized) {
      final ok = await initSpeech();
      if (!ok) {
        throw Exception(
            'Microphone permission not granted or speech recognition unavailable');
      }
    }

    // Stop TTS if speaking so mic doesn't pick up speaker audio
    if (_isPlaying) {
      await stopSpeaking();
    }

    _isListening = true;
    isListeningNotifier.value = true;
    liveWordsNotifier.value = '';

    try {
      await _audioChannel.invokeMethod('muteBeep', {'durationMs': 600});
    } catch (_) {}

    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        liveWordsNotifier.value = result.recognizedWords;
        onResult(result.recognizedWords, result.finalResult);
        if (result.finalResult) {
          _isListening = false;
          isListeningNotifier.value = false;
        }
      },
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        partialResults: true,
        autoPunctuation: true,
      ),
    );
  }

  /// Stop listening to microphone
  Future<void> stopListening() async {
    if (_isListening) {
      try {
        await _audioChannel.invokeMethod('muteBeep', {'durationMs': 450});
      } catch (_) {}
      await _speech.stop();
      _isListening = false;
      isListeningNotifier.value = false;
    }
  }

  /// Speak text aloud using natural voice
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    try {
      // If already speaking this text, stop
      if (_isPlaying && _currentlySpeakingText == text) {
        await stopSpeaking();
        return;
      }

      // If speaking something else, stop it first
      if (_isPlaying) {
        await stopSpeaking();
      }

      final cleanText = _cleanMarkdownForSpeech(text);
      _currentlySpeakingText = text;
      _isPlaying = true;
      isPlayingNotifier.value = true;
      currentlySpeakingNotifier.value = text;
      await _tts.speak(cleanText);
    } catch (e) {
      debugPrint('TTS speak error: $e');
      _isPlaying = false;
      _currentlySpeakingText = null;
      isPlayingNotifier.value = false;
      currentlySpeakingNotifier.value = null;
    }
  }

  /// Play ChatGPT genuine native voice audio (AAC byte stream)
  Future<void> playAudioBytes(Uint8List bytes, {String? identifier}) async {
    if (bytes.isEmpty) return;
    if (_isPlaying) {
      await stopSpeaking();
    }
    try {
      _isPlaying = true;
      _currentlySpeakingText = identifier;
      isPlayingNotifier.value = true;
      currentlySpeakingNotifier.value = identifier;
      await _audioChannel.invokeMethod('playBytes', {'bytes': bytes});
    } catch (e) {
      debugPrint('VoiceChatService playAudioBytes error: $e');
      _isPlaying = false;
      _currentlySpeakingText = null;
      isPlayingNotifier.value = false;
      currentlySpeakingNotifier.value = null;
    }
  }

  /// Stop active speech playback
  Future<void> stopSpeaking() async {
    try {
      await _audioChannel.invokeMethod('stop');
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (e) {
      debugPrint('TTS stop error: $e');
    }
    _isPlaying = false;
    _currentlySpeakingText = null;
    isPlayingNotifier.value = false;
    currentlySpeakingNotifier.value = null;
  }

  /// Clean code blocks and markdown symbols so reading aloud sounds natural
  String _cleanMarkdownForSpeech(String markdown) {
    var text = markdown;
    // Replace code blocks with "Code snippet omitted"
    text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' [code block] ');
    // Remove inline backticks
    text = text.replaceAll('`', '');
    // Remove markdown headers
    text = text.replaceAll(RegExp(r'^#+\s*', multiLine: true), '');
    // Remove bold/italic markers
    text = text.replaceAll(RegExp(r'\*\*|\*|__|_'), '');
    // Remove markdown link syntax [label](url) -> label
    text = text.replaceAllMapped(
        RegExp(r'\[([^\]]+)\]\([^\)]+\)'), (m) => m.group(1) ?? '');
    return text.trim();
  }

  void dispose() {
    _speech.stop();
    _tts.stop();
    isListeningNotifier.dispose();
    isPlayingNotifier.dispose();
    currentlySpeakingNotifier.dispose();
    liveWordsNotifier.dispose();
  }
}
