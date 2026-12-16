/// Stored OAuth credentials following Section 1 of ali-code.md:
/// {
///   accessToken, refreshToken,
///   expiresAt: Date.now() + (expires_in ?? 12*3600) * 1000,
///   refreshTokenExpiresAt: Date.now() + (refresh_expires_in ?? 21*24*3600) * 1000,
///   connectedAt: Date.now(),
///   email: null,
/// }
class ClaudeCredentials {
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final DateTime refreshTokenExpiresAt;
  final DateTime connectedAt;
  final String? email;

  ClaudeCredentials({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.refreshTokenExpiresAt,
    required this.connectedAt,
    this.email,
  });

  /// Check if access token is expired or within refresh skew (10 minutes)
  bool isExpiringSoon([Duration skew = const Duration(minutes: 10)]) {
    return DateTime.now().isAfter(expiresAt.subtract(skew));
  }

  /// Check if refresh token has hard-expired (~3 weeks, does not slide with use)
  bool isRefreshTokenExpired() {
    return DateTime.now().isAfter(refreshTokenExpiresAt);
  }

  ClaudeCredentials copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    DateTime? refreshTokenExpiresAt,
    DateTime? connectedAt,
    String? email,
  }) {
    return ClaudeCredentials(
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      refreshTokenExpiresAt:
          refreshTokenExpiresAt ?? this.refreshTokenExpiresAt,
      connectedAt: connectedAt ?? this.connectedAt,
      email: email ?? this.email,
    );
  }

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'refreshTokenExpiresAt': refreshTokenExpiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
        'email': email,
      };

  factory ClaudeCredentials.fromJson(Map<String, dynamic> json) {
    return ClaudeCredentials(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int),
      refreshTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(
          json['refreshTokenExpiresAt'] as int),
      connectedAt:
          DateTime.fromMillisecondsSinceEpoch(json['connectedAt'] as int),
      email: json['email'] as String?,
    );
  }
}

/// Pending PKCE state stored while the user is authorizing in the browser.
/// Reject if older than 600s (10 minutes).
class PendingOAuthState {
  final String verifier;
  final String state;
  final DateTime createdAt;

  PendingOAuthState({
    required this.verifier,
    required this.state,
    required this.createdAt,
  });

  bool get isExpired =>
      DateTime.now().difference(createdAt).inSeconds > 600;

  Map<String, dynamic> toJson() => {
        'verifier': verifier,
        'state': state,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory PendingOAuthState.fromJson(Map<String, dynamic> json) {
    return PendingOAuthState(
      verifier: json['verifier'] as String,
      state: json['state'] as String,
      createdAt:
          DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int),
    );
  }
}

/// Stored ChatGPT / OpenAI OAuth credentials
class ChatGptCredentials {
  final String id;
  final String accessToken;
  final String refreshToken;
  final String? idToken;
  final String? accountId;
  final DateTime expiresAt;
  final DateTime refreshTokenExpiresAt;
  final DateTime connectedAt;
  final String? email;

  ChatGptCredentials({
    String? id,
    required this.accessToken,
    required this.refreshToken,
    this.idToken,
    this.accountId,
    required this.expiresAt,
    required this.refreshTokenExpiresAt,
    required this.connectedAt,
    this.email,
  }) : id = id ??
            '${accountId ?? email ?? 'chatgpt'}_${connectedAt.millisecondsSinceEpoch}';

  bool isExpiringSoon([Duration skew = const Duration(minutes: 10)]) {
    return DateTime.now().isAfter(expiresAt.subtract(skew));
  }

  bool isRefreshTokenExpired() {
    return DateTime.now().isAfter(refreshTokenExpiresAt);
  }

  ChatGptCredentials copyWith({
    String? id,
    String? accessToken,
    String? refreshToken,
    String? idToken,
    String? accountId,
    DateTime? expiresAt,
    DateTime? refreshTokenExpiresAt,
    DateTime? connectedAt,
    String? email,
  }) {
    return ChatGptCredentials(
      id: id ?? this.id,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      idToken: idToken ?? this.idToken,
      accountId: accountId ?? this.accountId,
      expiresAt: expiresAt ?? this.expiresAt,
      refreshTokenExpiresAt:
          refreshTokenExpiresAt ?? this.refreshTokenExpiresAt,
      connectedAt: connectedAt ?? this.connectedAt,
      email: email ?? this.email,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'idToken': idToken,
        'accountId': accountId,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'refreshTokenExpiresAt': refreshTokenExpiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
        'email': email,
      };

  factory ChatGptCredentials.fromJson(Map<String, dynamic> json) {
    final connectedAt =
        DateTime.fromMillisecondsSinceEpoch(json['connectedAt'] as int);
    final accountId = json['accountId'] as String?;
    final email = json['email'] as String?;
    return ChatGptCredentials(
      id: json['id'] as String? ??
          '${accountId ?? email ?? 'chatgpt'}_${connectedAt.millisecondsSinceEpoch}',
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      idToken: json['idToken'] as String?,
      accountId: accountId,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int),
      refreshTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(
          json['refreshTokenExpiresAt'] as int),
      connectedAt: connectedAt,
      email: email,
    );
  }
}

/// Stored DeepSeek Web / Free Session credentials
class DeepSeekCredentials {
  final String id;
  final String userToken;
  final String? email;
  final String? userId;
  final String? cookies;
  final DateTime expiresAt;
  final DateTime connectedAt;

  DeepSeekCredentials({
    String? id,
    required this.userToken,
    this.email,
    this.userId,
    this.cookies,
    required this.expiresAt,
    required this.connectedAt,
  }) : id = id ??
            '${email ?? 'deepseek'}_${connectedAt.millisecondsSinceEpoch}';

  bool isExpired() {
    return DateTime.now().isAfter(expiresAt);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'userToken': userToken,
        'email': email,
        'userId': userId,
        if (cookies != null) 'cookies': cookies,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
      };

  factory DeepSeekCredentials.fromJson(Map<String, dynamic> json) {
    final connectedAt = DateTime.fromMillisecondsSinceEpoch(
        json['connectedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch);
    final email = json['email'] as String?;
    return DeepSeekCredentials(
      id: json['id'] as String? ??
          '${email ?? 'deepseek'}_${connectedAt.millisecondsSinceEpoch}',
      userToken: json['userToken'] as String,
      email: email,
      userId: json['userId'] as String?,
      cookies: json['cookies'] as String?,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int),
      connectedAt: connectedAt,
    );
  }
}

/// Stored Perplexity API / Web Session credentials
class PerplexityCredentials {
  final String apiKey;
  final String? email;
  final DateTime expiresAt;
  final DateTime connectedAt;

  PerplexityCredentials({
    required this.apiKey,
    this.email,
    required this.expiresAt,
    required this.connectedAt,
  });

  bool isExpired() {
    return DateTime.now().isAfter(expiresAt);
  }

  Map<String, dynamic> toJson() => {
        'apiKey': apiKey,
        'email': email,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
      };

  factory PerplexityCredentials.fromJson(Map<String, dynamic> json) {
    return PerplexityCredentials(
      apiKey: (json['apiKey'] ?? json['userToken'] ?? '') as String,
      email: json['email'] as String?,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
          json['expiresAt'] as int? ?? DateTime.now().add(const Duration(days: 365)).millisecondsSinceEpoch),
      connectedAt: DateTime.fromMillisecondsSinceEpoch(
          json['connectedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch),
    );
  }
}

/// Stored Google Gemini API / OAuth / Web Session credentials
class GeminiCredentials {
  final String id;
  final String apiKey;
  final String? email;
  final String authType; // 'api_key', 'oauth', or 'gemini_web'
  final String? cookies;
  final String? bl;
  final String? fsid;
  final DateTime expiresAt;
  final DateTime connectedAt;

  GeminiCredentials({
    String? id,
    required this.apiKey,
    this.email,
    this.authType = 'api_key',
    this.cookies,
    this.bl,
    this.fsid,
    required this.expiresAt,
    required this.connectedAt,
  }) : id = id ??
            '${email ?? 'gemini'}_${connectedAt.millisecondsSinceEpoch}';

  bool isExpired() {
    return DateTime.now().isAfter(expiresAt);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'apiKey': apiKey,
        'email': email,
        'authType': authType,
        if (cookies != null) 'cookies': cookies,
        if (bl != null) 'bl': bl,
        if (fsid != null) 'fsid': fsid,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
      };

  factory GeminiCredentials.fromJson(Map<String, dynamic> json) {
    final connectedAt = DateTime.fromMillisecondsSinceEpoch(
        json['connectedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch);
    final email = json['email'] as String?;
    return GeminiCredentials(
      id: json['id'] as String? ??
          '${email ?? 'gemini'}_${connectedAt.millisecondsSinceEpoch}',
      apiKey: (json['apiKey'] ?? json['key'] ?? '') as String,
      email: email,
      authType: json['authType'] as String? ?? 'api_key',
      cookies: json['cookies'] as String?,
      bl: json['bl'] as String?,
      fsid: json['fsid'] as String?,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
          json['expiresAt'] as int? ??
              DateTime.now().add(const Duration(days: 365)).millisecondsSinceEpoch),
      connectedAt: connectedAt,
    );
  }
}

/// Stored Meta AI Web Session credentials
class MetaAiCredentials {
  final String id;
  final String cookies;
  final String? lsd;
  final String? fbDtsg;
  final String? email;
  final DateTime expiresAt;
  final DateTime connectedAt;

  MetaAiCredentials({
    String? id,
    required this.cookies,
    this.lsd,
    this.fbDtsg,
    this.email,
    required this.expiresAt,
    required this.connectedAt,
  }) : id = id ??
            '${email ?? 'metaai'}_${connectedAt.millisecondsSinceEpoch}';

  bool isExpired() => DateTime.now().isAfter(expiresAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'cookies': cookies,
        if (lsd != null) 'lsd': lsd,
        if (fbDtsg != null) 'fbDtsg': fbDtsg,
        'email': email,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
      };

  factory MetaAiCredentials.fromJson(Map<String, dynamic> json) {
    final connectedAt = DateTime.fromMillisecondsSinceEpoch(
        json['connectedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch);
    final email = json['email'] as String?;
    return MetaAiCredentials(
      id: json['id'] as String? ??
          '${email ?? 'metaai'}_${connectedAt.millisecondsSinceEpoch}',
      cookies: (json['cookies'] ?? '') as String,
      lsd: json['lsd'] as String?,
      fbDtsg: json['fbDtsg'] as String?,
      email: email,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
          json['expiresAt'] as int? ??
              DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch),
      connectedAt: connectedAt,
    );
  }
}

/// Stored Claude Web (claude.ai) Session credentials
class ClaudeWebCredentials {
  final String id;
  final String cookies;
  final String? orgId;
  final String? email;
  final DateTime expiresAt;
  final DateTime connectedAt;

  ClaudeWebCredentials({
    String? id,
    required this.cookies,
    this.orgId,
    this.email,
    required this.expiresAt,
    required this.connectedAt,
  }) : id = id ??
            '${email ?? 'claude_web'}_${connectedAt.millisecondsSinceEpoch}';

  bool isExpired() => DateTime.now().isAfter(expiresAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'cookies': cookies,
        if (orgId != null) 'orgId': orgId,
        'email': email,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'connectedAt': connectedAt.millisecondsSinceEpoch,
      };

  factory ClaudeWebCredentials.fromJson(Map<String, dynamic> json) {
    final connectedAt = DateTime.fromMillisecondsSinceEpoch(
        json['connectedAt'] as int? ?? DateTime.now().millisecondsSinceEpoch);
    final email = json['email'] as String?;
    return ClaudeWebCredentials(
      id: json['id'] as String? ??
          '${email ?? 'claude_web'}_${connectedAt.millisecondsSinceEpoch}',
      cookies: (json['cookies'] ?? '') as String,
      orgId: json['orgId'] as String?,
      email: email,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
          json['expiresAt'] as int? ??
              DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch),
      connectedAt: connectedAt,
    );
  }
}


