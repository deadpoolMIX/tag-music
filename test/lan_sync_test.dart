import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:tag_music/library/database.dart';
import 'package:tag_music/library/lan_sync_merge.dart';
import 'package:tag_music/library/lan_sync_store.dart';
import 'package:tag_music/library/portable_paths.dart';

void main() {
  test('directory names and portable song paths match across devices', () {
    const windows = r'D:\音乐\华语';
    const android =
        'content://com.android.externalstorage.documents/tree/primary%3AMusic%2F%E5%8D%8E%E8%AF%AD';
    expect(portableFolderName(windows), portableFolderName(android));
    expect(
      uniqueMusicMatches(
        {
          'phone': {'A/song', 'sha256:same'},
        },
        {
          'pc': {'D/song', 'sha256:same'},
        },
        matchDigest: false,
      ),
      isEmpty,
    );
    expect(
      portableRelativePath(windows, r'专辑\晴天.FLAC'),
      portableRelativePath(android, '专辑/晴天.flac'),
    );
    expect(
      uniqueMusicMatches(
        {
          'phone': {'path', 'sha256:a'},
        },
        {
          'pc': {'path', 'sha256:b'},
        },
      ),
      isEmpty,
    );
    expect(
      uniqueMusicMatches(
        {
          'phone': {'path'},
        },
        {
          'pc1': {'path'},
          'pc2': {'path'},
        },
      ),
      isEmpty,
    );
  });

  test(
    'scoped sync updates only shared songs and creates no placeholders',
    () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      for (final (id, root) in [('a', r'C:\Music\A'), ('d', r'C:\Music\D')]) {
        await db
            .into(db.libraryRoots)
            .insert(LibraryRootsCompanion.insert(location: root));
        await db
            .into(db.songs)
            .insert(
              SongsCompanion.insert(
                id: id,
                identity: id,
                location: '$id.mp3',
                name: '$id.mp3',
              ),
            );
        await db
            .into(db.songLocations)
            .insert(
              SongLocationsCompanion.insert(
                songId: id,
                root: root,
                location: '$id.mp3',
                relativePath: '$id.mp3',
              ),
            );
      }
      await db
          .into(db.tags)
          .insert(const Tag(id: 'tag', name: '本机', nameKey: '本机'));
      await db
          .into(db.songTags)
          .insert(const SongTag(songId: 'a', tagId: 'tag'));
      await db
          .into(db.songTags)
          .insert(const SongTag(songId: 'd', tagId: 'tag', addedAt: 10));
      await db
          .into(db.playlists)
          .insert(
            PlaylistsCompanion.insert(
              id: 'list',
              name: '收藏',
              nameKey: '收藏',
              kind: 'regular',
            ),
          );
      await db
          .into(db.playlistSongs)
          .insert(
            const PlaylistSong(playlistId: 'list', songId: 'a', position: 0),
          );
      await db
          .into(db.playlistSongs)
          .insert(
            const PlaylistSong(playlistId: 'list', songId: 'd', position: 1),
          );

      final store = LanSyncStore(db);
      final before = await store.snapshot({});
      expect(before.inventory({'a'}).keys, ['a']);
      final scoped = scopeSyncSongs(before.current, {'a'});
      expect(scoped['songTags'].keys, [syncLink('a', 'tag')]);
      expect(scoped['playlists']['list']!['members'], ['a']);
      final reply = SyncData({
        'tags': {
          'remote-tag': {'id': 'remote-tag', 'name': '同步', 'nameKey': '同步'},
        },
        'songTags': {
          syncLink('pc-a', 'remote-tag'): {
            'songId': 'pc-a',
            'tagId': 'remote-tag',
          },
          syncLink('pc-only', 'remote-tag'): {
            'songId': 'pc-only',
            'tagId': 'remote-tag',
          },
        },
      });
      await store.apply(
        peer: 'pc',
        before: before,
        merged: reply,
        shared: {'a'},
        settings: {},
        songs: {'pc-a': 'a'},
      );
      expect(
        (await db.select(db.songs).get()).map((row) => row.id),
        unorderedEquals(['a', 'd']),
      );
      expect(
        await db.select(db.songTags).get(),
        unorderedEquals([
          const SongTag(songId: 'a', tagId: 'remote-tag'),
          const SongTag(songId: 'd', tagId: 'tag', addedAt: 10),
        ]),
      );
      expect((await db.select(db.playlistSongs).get()).single.songId, 'd');
      expect(
        (await db.select(db.tags).get())
            .singleWhere((tag) => tag.id == 'tag')
            .name,
        '本机',
      );
    },
  );

  SyncData data(
    List<String> members, {
    bool tag = true,
    bool assigned = false,
  }) => SyncData({
    'tags': {
      if (tag) 'tag': {'id': 'tag', 'name': '通勤', 'nameKey': '通勤'},
    },
    'songTags': {
      if (assigned) syncLink('a', 'tag'): {'songId': 'a', 'tagId': 'tag'},
    },
    'playlists': {
      'list': {
        'id': 'list',
        'name': '收藏',
        'nameKey': '收藏',
        'kind': 'regular',
        'members': members,
      },
    },
  });

  test('two playlist edits merge and a deleted tag is not revived', () {
    final merged = mergeSyncData(
      data(['a', 'b']),
      data(['a', 'b', 'c'], tag: false),
      data(['b', 'd'], assigned: true),
      preferPhone: false,
    );
    expect(merged.conflicts, isEmpty);
    expect(
      merged.data['playlists']['list']!['members'],
      unorderedEquals(['b', 'c', 'd']),
    );
    expect(merged.data['tags'], isEmpty);
    expect(merged.data['songTags'], isEmpty);
  });

  test(
    'concurrent reorder asks which side to keep and retains other additions',
    () {
      final base = data(['a', 'b', 'c']);
      final computer = data(['b', 'a', 'c', 'd']);
      final phone = data(['a', 'c', 'b']);
      final merged = mergeSyncData(base, computer, phone, preferPhone: true);
      expect(merged.conflicts, {'歌单「收藏」的顺序'});
      expect(merged.data['playlists']['list']!['members'], [
        'a',
        'c',
        'd',
        'b',
      ]);
    },
  );
}
