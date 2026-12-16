# Gravity AI Multi-Model Assistant & Login (Flutter)

A Flutter application supporting user-backed AI providers (**Claude**, **ChatGPT / FreeGPT**, **DeepSeek**, and **Perplexity AI**) with streaming chat, live web search, real-time reasoning/thinking, and citation footnotes.

---

## 🌟 Features

- **Perplexity AI (Sonar Search & Reasoning)**:
  - Integration with `https://api.perplexity.ai/chat/completions`.
  - Full model lineup: `sonar-reasoning-pro` (Premier Reasoning with deep research & live citations), `sonar-reasoning` (Fast chain-of-thought), `sonar-pro` (High-context search), and `sonar` (Fast conversational search).
  - Real-time streaming with live reasoning/thinking process and automated source citation footnotes.
  - 1-click token sync from local browser or direct API key / JSON paste.
- **DeepSeek (Free Web Wire Protocol)**:
  - Integration with `chat.deepseek.com` wire protocol.
  - Models: `deepseek-r1` (Thinking) and `deepseek-v3` (Chat).
- **Claude (OAuth 2.0 + PKCE)**:
  - User authorization via public client and PKCE challenges without API keys.
  - Claude 5.x / 5.5 models with adaptive thinking.
- **ChatGPT & FreeGPT**:
  - OpenAI Codex backend with native voice synthesis.
- **Social Media Content Library**:
  - Social profiles (Instagram, X, LinkedIn, Facebook, TikTok, Threads) with voice and audience notes.
  - Claude writes posts for a profile and topic, saved as drafts in a local SQLite database (`content.db`).
  - Edit, filter, and copy posts, track them through Draft, Ready, and Posted, and see platform character limits.
  - Posts are published manually; the app does not connect to the social platforms.

---

## 🚀 Getting Started

### Prerequisites

- Flutter SDK (3.x or higher)
- Dart SDK (3.x or higher)
- Android SDK (for mobile execution)

### Installation

1. Clone this repository:
   ```bash
   git clone https://github.com/galiraza/gravity-claude-login.git
   cd gravity-claude-login
   ```

2. Install dependencies:
   ```bash
   flutter pub get
   ```

3. Run the app:
   ```bash
   flutter run
   ```

---

## 📁 Architecture Overview

```
lib/
├── main.dart                          # Application bootstrap and Material 3 theme configuration
├── models/
│   ├── credentials.dart               # ClaudeCredentials and PendingOAuthState data models
│   └── social_content.dart            # SocialProfile and ContentPost data models
├── services/
│   ├── claude_oauth_service.dart      # PKCE generation, token exchange, and serialized rotation
│   ├── claude_chat_service.dart       # Anthropic Messages API contract, headers, and SSE stream parser
│   ├── content_database.dart          # SQLite storage for profiles and posts
│   └── content_generator.dart         # Post prompt building and reply parsing
└── screens/
    ├── login_screen.dart              # Step 1 (Browser Auth) & Step 2 (Paste code#state)
    ├── connected_screen.dart          # Token validity monitor, rotation test, and chat console
    └── content_screen.dart            # Content library, profile management, and post generation
```

---

## 🔒 Security & Privacy

- All credentials (`accessToken`, `refreshToken`, and expiry metadata) are stored locally on the device using Android's encrypted local storage via `SharedPreferences`.
- Tokens are never logged or exposed in public routes.
