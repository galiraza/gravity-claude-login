import 'package:flutter_test/flutter_test.dart';
import 'package:gravity_login/models/social_content.dart';
import 'package:gravity_login/services/content_database.dart';
import 'package:gravity_login/services/content_generator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('ContentDatabase', () {
    late ContentDatabase db;
    late SocialProfile profile;

    ContentPost post(int profileId, String body, {PostStatus status = PostStatus.draft, int minute = 0}) {
      final time = DateTime(2026, 1, 1, 12, minute);
      return ContentPost(
        profileId: profileId,
        topic: 'launch',
        body: body,
        status: status,
        model: 'claude-haiku-4-5',
        createdAt: time,
        updatedAt: time,
      );
    }

    setUp(() async {
      // A fresh in-memory db for every test
      await databaseFactory.deleteDatabase(inMemoryDatabasePath);
      db = ContentDatabase(path: inMemoryDatabasePath);
      profile = await db.saveProfile(SocialProfile(
        platform: SocialPlatform.x,
        handle: '@brand',
        voice: 'Dry humor',
        createdAt: DateTime(2026),
      ));
    });

    test('round-trips a profile and edits it in place', () async {
      await db.saveProfile(profile.copyWith(handle: '@renamed'));

      final profiles = await db.getProfiles();
      expect(profiles, hasLength(1));
      expect(profiles.single.handle, '@renamed');
      expect(profiles.single.platform, SocialPlatform.x);
      expect(profiles.single.voice, 'Dry humor');
    });

    test('lists posts newest first and filters by profile and status', () async {
      final other = await db.saveProfile(SocialProfile(
        platform: SocialPlatform.linkedin,
        handle: 'other',
        createdAt: DateTime(2026),
      ));
      await db.insertPosts([
        post(profile.id!, 'older', minute: 1),
        post(profile.id!, 'newer', status: PostStatus.posted, minute: 2),
        post(other.id!, 'elsewhere', minute: 3),
      ]);

      expect((await db.getPosts()).map((p) => p.body), ['elsewhere', 'newer', 'older']);
      expect((await db.getPosts(profileId: profile.id)).map((p) => p.body), ['newer', 'older']);
      expect((await db.getPosts(status: PostStatus.draft)).map((p) => p.body), ['elsewhere', 'older']);
      expect(
        (await db.getPosts(profileId: profile.id, status: PostStatus.posted)).map((p) => p.body),
        ['newer'],
      );
    });

    test('updates and deletes a post', () async {
      await db.insertPosts([post(profile.id!, 'first'), post(profile.id!, 'second', minute: 1)]);
      final posts = await db.getPosts();

      await db.updatePost(posts.first.copyWith(body: 'edited', status: PostStatus.ready));
      await db.deletePost(posts.last.id!);

      final remaining = await db.getPosts();
      expect(remaining, hasLength(1));
      expect(remaining.single.body, 'edited');
      expect(remaining.single.status, PostStatus.ready);
    });

    test('deleting a profile deletes its posts', () async {
      await db.insertPosts([post(profile.id!, 'gone')]);

      await db.deleteProfile(profile.id!);

      expect(await db.getProfiles(), isEmpty);
      expect(await db.getPosts(), isEmpty);
    });

    test('a failed batch stores nothing', () async {
      await expectLater(
        db.insertPosts([post(profile.id!, 'valid'), post(9999, 'no such profile')]),
        throwsA(isA<DatabaseException>()),
      );

      expect(await db.getPosts(), isEmpty);
    });
  });

  group('ContentGenerator.parsePosts', () {
    test('reads posts wrapped in a code fence and normalizes hashtags', () {
      const reply = '''
Here you go:
```json
[{"body": " Launch day! ", "hashtags": ["#launch", "flutter", "##dev", " "]},
 {"body": "No tags"}]
```''';

      final posts = ContentGenerator.parsePosts(reply);

      expect(posts, hasLength(2));
      expect(posts[0].body, 'Launch day!');
      expect(posts[0].hashtags, '#launch #flutter #dev');
      expect(posts[1].hashtags, '');
    });

    test('accepts hashtags given as one string', () {
      final posts = ContentGenerator.parsePosts('[{"body": "x", "hashtags": "#a  b"}]');
      expect(posts.single.hashtags, '#a #b');
    });

    test('skips entries without a body', () {
      final posts = ContentGenerator.parsePosts('[{"body": ""}, {"hashtags": []}, 3, {"body": "kept"}]');
      expect(posts.single.body, 'kept');
    });

    test('rejects replies with no usable posts', () {
      expect(() => ContentGenerator.parsePosts('Sorry, I cannot.'), throwsFormatException);
      expect(() => ContentGenerator.parsePosts('[]'), throwsFormatException);
      expect(() => ContentGenerator.parsePosts('{"body": "not a list"}'), throwsFormatException);
    });

    test('rejects a reply cut off mid-array', () {
      const truncated = '[{"body": "first", "hashtags": ["#a"]}, {"body": "seco';
      expect(() => ContentGenerator.parsePosts(truncated), throwsFormatException);
    });
  });

  test('buildPrompt carries the account voice and platform limit', () {
    final prompt = ContentGenerator.buildPrompt(
      profile: SocialProfile(
        platform: SocialPlatform.x,
        handle: '@brand',
        voice: 'Dry humor',
        createdAt: DateTime(2026),
      ),
      topic: 'Launch week',
      count: 3,
    );

    expect(prompt, contains('3 distinct X post(s)'));
    expect(prompt, contains('@brand'));
    expect(prompt, contains('Launch week'));
    expect(prompt, contains('Dry humor'));
    expect(prompt, contains('280'));
  });

  test('fullText counts hashtags toward the published text', () {
    final now = DateTime(2026);
    ContentPost make(String tags) => ContentPost(
          profileId: 1,
          topic: 't',
          body: 'body',
          hashtags: tags,
          model: 'm',
          createdAt: now,
          updatedAt: now,
        );

    expect(make('').fullText, 'body');
    expect(make('#a').fullText, 'body\n\n#a');
  });
}
