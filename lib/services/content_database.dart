import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/social_content.dart';

/// SQLite storage for social profiles and their content.
/// The database is opened on first use and stays open for the app's lifetime.
class ContentDatabase {
  final String? _path;
  Future<Database>? _db;

  /// `path` overrides the on-device location, e.g. for an in-memory test db.
  ContentDatabase({this._path});

  Future<Database> get _database => _db ??= _open();

  Future<Database> _open() async {
    final path = _path ?? p.join(await getDatabasesPath(), 'content.db');
    return openDatabase(
      path,
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE profiles (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            platform TEXT NOT NULL,
            handle TEXT NOT NULL,
            voice TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE posts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            profile_id INTEGER NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
            topic TEXT NOT NULL,
            body TEXT NOT NULL,
            hashtags TEXT NOT NULL DEFAULT '',
            status TEXT NOT NULL,
            model TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute('CREATE INDEX idx_posts_profile ON posts(profile_id)');
      },
    );
  }

  Future<List<SocialProfile>> getProfiles() async {
    final db = await _database;
    final rows = await db.query('profiles', orderBy: 'created_at ASC');
    return rows.map(SocialProfile.fromMap).toList();
  }

  Future<SocialProfile> saveProfile(SocialProfile profile) async {
    final db = await _database;
    if (profile.id != null) {
      await db.update('profiles', profile.toMap(), where: 'id = ?', whereArgs: [profile.id]);
      return profile;
    }
    final id = await db.insert('profiles', profile.toMap());
    return profile.copyWith(id: id);
  }

  /// Also deletes every post belonging to the profile.
  Future<void> deleteProfile(int id) async {
    final db = await _database;
    await db.delete('profiles', where: 'id = ?', whereArgs: [id]);
  }

  /// Newest first, optionally narrowed to one profile and/or status.
  Future<List<ContentPost>> getPosts({int? profileId, PostStatus? status}) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object>[];
    if (profileId != null) {
      where.add('profile_id = ?');
      args.add(profileId);
    }
    if (status != null) {
      where.add('status = ?');
      args.add(status.name);
    }
    final rows = await db.query(
      'posts',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updated_at DESC, id DESC',
    );
    return rows.map(ContentPost.fromMap).toList();
  }

  /// All-or-nothing, so a failed batch never leaves a partial set of posts.
  Future<void> insertPosts(List<ContentPost> posts) async {
    final db = await _database;
    await db.transaction((txn) async {
      for (final post in posts) {
        await txn.insert('posts', post.toMap());
      }
    });
  }

  Future<void> updatePost(ContentPost post) async {
    final db = await _database;
    await db.update('posts', post.toMap(), where: 'id = ?', whereArgs: [post.id]);
  }

  Future<void> deletePost(int id) async {
    final db = await _database;
    await db.delete('posts', where: 'id = ?', whereArgs: [id]);
  }
}
