/// Character limits are each platform's post/caption maximum.
enum SocialPlatform {
  instagram('Instagram', 2200),
  x('X', 280),
  linkedin('LinkedIn', 3000),
  facebook('Facebook', 63206),
  tiktok('TikTok', 2200),
  threads('Threads', 500);

  final String label;
  final int maxLength;

  const SocialPlatform(this.label, this.maxLength);
}

enum PostStatus {
  draft('Draft'),
  ready('Ready'),
  posted('Posted');

  final String label;

  const PostStatus(this.label);
}

/// A social media account that content is written for.
class SocialProfile {
  final int? id;
  final SocialPlatform platform;
  final String handle;
  final String voice; // Audience, tone and brand notes fed to the AI
  final DateTime createdAt;

  SocialProfile({
    this.id,
    required this.platform,
    required this.handle,
    this.voice = '',
    required this.createdAt,
  });

  SocialProfile copyWith({
    int? id,
    SocialPlatform? platform,
    String? handle,
    String? voice,
  }) {
    return SocialProfile(
      id: id ?? this.id,
      platform: platform ?? this.platform,
      handle: handle ?? this.handle,
      voice: voice ?? this.voice,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'platform': platform.name,
        'handle': handle,
        'voice': voice,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory SocialProfile.fromMap(Map<String, dynamic> map) {
    return SocialProfile(
      id: map['id'] as int,
      platform: SocialPlatform.values.byName(map['platform'] as String),
      handle: map['handle'] as String,
      voice: map['voice'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }
}

/// A piece of content belonging to a [SocialProfile].
class ContentPost {
  final int? id;
  final int profileId;
  final String topic;
  final String body;
  final String hashtags; // Space separated, e.g. "#flutter #dart"
  final PostStatus status;
  final String model; // Claude model that wrote it
  final DateTime createdAt;
  final DateTime updatedAt;

  ContentPost({
    this.id,
    required this.profileId,
    required this.topic,
    required this.body,
    this.hashtags = '',
    this.status = PostStatus.draft,
    required this.model,
    required this.createdAt,
    required this.updatedAt,
  });

  /// The text as it would be published, which is what platform limits apply to.
  String get fullText => hashtags.isEmpty ? body : '$body\n\n$hashtags';

  ContentPost copyWith({
    int? id,
    String? body,
    String? hashtags,
    PostStatus? status,
    DateTime? updatedAt,
  }) {
    return ContentPost(
      id: id ?? this.id,
      profileId: profileId,
      topic: topic,
      body: body ?? this.body,
      hashtags: hashtags ?? this.hashtags,
      status: status ?? this.status,
      model: model,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'profile_id': profileId,
        'topic': topic,
        'body': body,
        'hashtags': hashtags,
        'status': status.name,
        'model': model,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory ContentPost.fromMap(Map<String, dynamic> map) {
    return ContentPost(
      id: map['id'] as int,
      profileId: map['profile_id'] as int,
      topic: map['topic'] as String,
      body: map['body'] as String,
      hashtags: map['hashtags'] as String,
      status: PostStatus.values.byName(map['status'] as String),
      model: map['model'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}
