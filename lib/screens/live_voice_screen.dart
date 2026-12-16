import 'dart:async';
import 'package:flutter/material.dart';
import '../services/claude_chat_service.dart'; // ChatMessage
import '../services/chatgpt_chat_service.dart';
import '../services/voice_chat_service.dart';

enum LiveVoiceState { idle, listening, thinking, speaking }

/// Fullscreen Hands-Free Live Voice Call Screen mimicking ChatGPT Voice Mode
class LiveVoiceScreen extends StatefulWidget {
  final ChatGptChatService chatGptService;
  final VoiceChatService voiceService;
  final List<ChatMessage> conversationHistory;
  final String selectedVoice;
  final Function(String voice)? onVoiceChanged;
  final Function(List<ChatMessage> updatedHistory)? onSaveConversation;

  const LiveVoiceScreen({
    super.key,
    required this.chatGptService,
    required this.voiceService,
    required this.conversationHistory,
    this.selectedVoice = 'breeze',
    this.onVoiceChanged,
    this.onSaveConversation,
  });

  @override
  State<LiveVoiceScreen> createState() => _LiveVoiceScreenState();
}

class _LiveVoiceScreenState extends State<LiveVoiceScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _glowAnimation;

  LiveVoiceState _state = LiveVoiceState.idle;
  String _activeVoice = 'breeze';
  bool _isMuted = false;
  bool _isDisposed = false;

  String _lastUserTranscript = '';
  String _lastAssistantResponse = '';
  String _liveSpokenWords = '';
  Timer? _silenceTimer;

  final List<ChatMessage> _liveHistory = [];

  @override
  void initState() {
    super.initState();
    _activeVoice = widget.selectedVoice;
    _liveHistory.addAll(widget.conversationHistory);

    // If there's existing history, display latest exchange
    for (int i = _liveHistory.length - 1; i >= 0; i--) {
      if (_liveHistory[i].role == 'assistant' && _lastAssistantResponse.isEmpty) {
        _lastAssistantResponse = _liveHistory[i].content;
      }
      if (_liveHistory[i].role == 'user' && _lastUserTranscript.isEmpty) {
        _lastUserTranscript = _liveHistory[i].content;
      }
      if (_lastUserTranscript.isNotEmpty && _lastAssistantResponse.isNotEmpty) {
        break;
      }
    }

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 0.92, end: 1.15).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );

    _glowAnimation = Tween<double>(begin: 0.4, end: 0.95).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );

    // Listen to native audio playback completion to automatically resume listening
    widget.voiceService.isPlayingNotifier.addListener(_onPlaybackStateChanged);

    // Auto-start live voice loop on launch
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isDisposed) {
        _startListeningTurn();
      }
    });
  }

  void _onPlaybackStateChanged() {
    if (_isDisposed) return;
    if (!widget.voiceService.isPlaying && _state == LiveVoiceState.speaking) {
      debugPrint('LiveVoice: Playback complete. Auto-resuming listening loop...');
      // Small delay for natural turn-taking pause
      Future.delayed(const Duration(milliseconds: 400), () {
        if (!_isDisposed && !_isMuted) {
          _startListeningTurn();
        }
      });
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _silenceTimer?.cancel();
    widget.voiceService.isPlayingNotifier.removeListener(_onPlaybackStateChanged);
    widget.voiceService.stopSpeaking();
    widget.voiceService.stopListening();
    _animController.dispose();
    widget.onSaveConversation?.call(_liveHistory);
    super.dispose();
  }

  /// State 1: Listen to user hands-free
  Future<void> _startListeningTurn() async {
    if (_isDisposed || _isMuted) return;

    setState(() {
      _state = LiveVoiceState.listening;
      _liveSpokenWords = '';
    });

    try {
      await widget.voiceService.startListening(
        onResult: (words, isFinal) {
          if (_isDisposed) return;
          setState(() {
            _liveSpokenWords = words;
          });

          // Reset silence timer on new spoken words
          _silenceTimer?.cancel();

          if (isFinal && words.trim().isNotEmpty) {
            _handleUserFinishedSpeaking(words.trim());
          } else if (words.trim().isNotEmpty) {
            // If user pauses speaking for 1.8 seconds, treat turn as complete
            _silenceTimer = Timer(const Duration(milliseconds: 1800), () {
              if (!_isDisposed &&
                  _state == LiveVoiceState.listening &&
                  _liveSpokenWords.trim().isNotEmpty) {
                _handleUserFinishedSpeaking(_liveSpokenWords.trim());
              }
            });
          }
        },
      );
    } catch (e) {
      debugPrint('LiveVoice listening error: $e');
    }
  }

  /// State 2: User finished speaking, send to ChatGPT
  Future<void> _handleUserFinishedSpeaking(String prompt) async {
    if (_isDisposed || _state != LiveVoiceState.listening) return;
    _silenceTimer?.cancel();

    await widget.voiceService.stopListening();

    final userMsg = ChatMessage(role: 'user', content: prompt);
    final assistantMsg = ChatMessage(role: 'assistant', content: '', isStreaming: true);

    setState(() {
      _state = LiveVoiceState.thinking;
      _lastUserTranscript = prompt;
      _liveSpokenWords = '';
      _liveHistory.add(userMsg);
      _liveHistory.add(assistantMsg);
    });

    try {
      final stream = widget.chatGptService.sendMessageStream(
        conversation: _liveHistory.where((m) => m != assistantMsg).toList(),
        model: ChatGptChatService.defaultModel,
      );

      await for (final chunk in stream) {
        if (_isDisposed) break;
        setState(() {
          assistantMsg.content = chunk.content;
          _lastAssistantResponse = chunk.content;
        });
      }

      assistantMsg.isStreaming = false;
      if (!_isDisposed && assistantMsg.content.trim().isNotEmpty) {
        await _speakAssistantReply(assistantMsg.content);
      } else if (!_isDisposed) {
        _startListeningTurn();
      }
    } catch (e) {
      debugPrint('LiveVoice AI error: $e');
      if (!_isDisposed) {
        setState(() {
          _lastAssistantResponse = 'Sorry, could you repeat that?';
          _state = LiveVoiceState.idle;
        });
        await _speakAssistantReply(_lastAssistantResponse);
      }
    }
  }

  /// State 3: Speak back using selected natural voice profile
  Future<void> _speakAssistantReply(String text) async {
    if (_isDisposed) return;

    setState(() {
      _state = LiveVoiceState.speaking;
    });

    await widget.voiceService.setVoiceProfile(_activeVoice);
    if (!_isDisposed) {
      await widget.voiceService.speak(text);
    }
  }

  void _toggleMute() {
    setState(() {
      _isMuted = !_isMuted;
    });
    if (_isMuted) {
      widget.voiceService.stopListening();
      widget.voiceService.stopSpeaking();
      setState(() => _state = LiveVoiceState.idle);
    } else {
      _startListeningTurn();
    }
  }

  void _interruptSpeaking() {
    widget.voiceService.stopSpeaking();
    _startListeningTurn();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgGradient = isDark
        ? const LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF020617)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          )
        : const LinearGradient(
            colors: [Color(0xFFF8FAFC), Color(0xFFE2E8F0)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          );

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: bgGradient),
        child: SafeArea(
          child: Column(
            children: [
              // Header with Voice Selector & Close Button
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Voice Selector Pill
                    PopupMenuButton<String>(
                      initialValue: _activeVoice,
                      tooltip: 'Select Voice',
                      onSelected: (voice) {
                        setState(() => _activeVoice = voice);
                        widget.voiceService.setVoiceProfile(voice);
                        widget.onVoiceChanged?.call(voice);
                      },
                      itemBuilder: (context) => VoiceChatService.availableVoices.map((v) {
                        return PopupMenuItem(
                          value: v,
                          child: Row(
                            children: [
                              Icon(
                                Icons.graphic_eq,
                                size: 18,
                                color: v == _activeVoice
                                    ? const Color(0xFF2563EB)
                                    : Colors.grey,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                v[0].toUpperCase() + v.substring(1),
                                style: TextStyle(
                                  fontWeight: v == _activeVoice
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.blue.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.graphic_eq,
                                size: 16, color: Color(0xFF38BDF8)),
                            const SizedBox(width: 6),
                            Text(
                              _activeVoice[0].toUpperCase() +
                                  _activeVoice.substring(1),
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.arrow_drop_down, size: 18),
                          ],
                        ),
                      ),
                    ),

                    // Live Status Indicator
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: _getStatusColor().withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _getStatusColor(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _getStatusLabel(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _getStatusColor(),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Switch to Realtime WebRTC Voice
                    IconButton(
                      tooltip: 'Realtime Voice Mode',
                      icon: const Icon(Icons.record_voice_over_rounded, size: 22),
                      onPressed: () {
                        widget.voiceService.stopListening();
                        widget.voiceService.stopSpeaking();
                        widget.chatGptService.openRealtimeVoiceMode();
                      },
                    ),

                    // Close (End Call) Button
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 28),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 4),

              // Conversation Area (Subtle text like in the ChatGPT screenshot)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Spacer(),

                      // User Transcript (Top Right Bubble)
                      if (_lastUserTranscript.isNotEmpty) ...[
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.of(context).size.width * 0.75,
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: const Color(0xFF2563EB).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              _lastUserTranscript,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],

                      // Assistant Live Response (Left Text)
                      if (_lastAssistantResponse.isNotEmpty) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SelectableText(
                            _lastAssistantResponse,
                            style: TextStyle(
                              fontSize: 17,
                              height: 1.45,
                              color: isDark ? Colors.white : Colors.black87,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],

                      // Live Speech Transcribing Indicator
                      if (_state == LiveVoiceState.listening &&
                          _liveSpokenWords.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            _liveSpokenWords,
                            style: TextStyle(
                              fontSize: 15,
                              fontStyle: FontStyle.italic,
                              color: Colors.blue.shade300,
                            ),
                          ),
                        ),
                      ],

                      const Spacer(),
                    ],
                  ),
                ),
              ),

              // Central Animated ChatGPT Voice Orb (Exact match to screenshot)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: GestureDetector(
                  onTap: () {
                    if (_state == LiveVoiceState.speaking) {
                      _interruptSpeaking();
                    } else if (_state == LiveVoiceState.listening) {
                      if (_liveSpokenWords.trim().isNotEmpty) {
                        _handleUserFinishedSpeaking(_liveSpokenWords.trim());
                      }
                    } else {
                      _startListeningTurn();
                    }
                  },
                  child: AnimatedBuilder(
                    animation: _animController,
                    builder: (context, child) {
                      final scale = _state == LiveVoiceState.idle
                          ? 1.0
                          : _scaleAnimation.value;
                      final glow = _state == LiveVoiceState.idle
                          ? 0.2
                          : _glowAnimation.value;

                      return Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 130,
                          height: 130,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF38BDF8)
                                    .withValues(alpha: glow),
                                blurRadius: 40,
                                spreadRadius: 10,
                              ),
                            ],
                            gradient: const RadialGradient(
                              center: Alignment(-0.25, -0.3),
                              radius: 0.9,
                              colors: [
                                Color(0xFFF0F9FF),
                                Color(0xFF7DD3FC),
                                Color(0xFF38BDF8),
                                Color(0xFF2563EB),
                                Color(0xFF1E40AF),
                              ],
                              stops: [0.0, 0.25, 0.55, 0.85, 1.0],
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              _state == LiveVoiceState.listening
                                  ? Icons.mic
                                  : (_state == LiveVoiceState.thinking
                                      ? Icons.hourglass_top_rounded
                                      : (_state == LiveVoiceState.speaking
                                          ? Icons.volume_up_rounded
                                          : Icons.touch_app_rounded)),
                              color: Colors.white,
                              size: 42,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Bottom Call Action Controls
              Padding(
                padding: const EdgeInsets.only(bottom: 24, top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Mute / Unmute Button
                    IconButton.filledTonal(
                      iconSize: 26,
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(16),
                        backgroundColor: _isMuted
                            ? Colors.red.withValues(alpha: 0.2)
                            : (isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                      ),
                      icon: Icon(
                        _isMuted ? Icons.mic_off : Icons.mic,
                        color: _isMuted ? Colors.redAccent : null,
                      ),
                      onPressed: _toggleMute,
                    ),
                    const SizedBox(width: 24),

                    // Interrupt / Stop Speaking Button
                    if (_state == LiveVoiceState.speaking) ...[
                      IconButton.filledTonal(
                        iconSize: 26,
                        style: IconButton.styleFrom(
                          padding: const EdgeInsets.all(16),
                          backgroundColor: Colors.amber.withValues(alpha: 0.2),
                        ),
                        icon: const Icon(Icons.pause, color: Colors.amber),
                        onPressed: _interruptSpeaking,
                      ),
                      const SizedBox(width: 24),
                    ],

                    // End Call Button (Big Red Call End)
                    IconButton.filled(
                      iconSize: 28,
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(16),
                        backgroundColor: Colors.redAccent,
                      ),
                      icon: const Icon(Icons.call_end_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _getStatusColor() {
    switch (_state) {
      case LiveVoiceState.listening:
        return const Color(0xFF38BDF8);
      case LiveVoiceState.thinking:
        return Colors.amberAccent;
      case LiveVoiceState.speaking:
        return const Color(0xFF10B981);
      case LiveVoiceState.idle:
        return Colors.grey;
    }
  }

  String _getStatusLabel() {
    switch (_state) {
      case LiveVoiceState.listening:
        return 'Listening...';
      case LiveVoiceState.thinking:
        return 'Thinking...';
      case LiveVoiceState.speaking:
        return 'Speaking ($_activeVoice)...';
      case LiveVoiceState.idle:
        return _isMuted ? 'Muted' : 'Tap Orb to Talk';
    }
  }
}
