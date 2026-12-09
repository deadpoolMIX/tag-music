import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';
import 'lan_sync_merge.dart';
import 'playlist_repository.dart';
import 'portable_paths.dart';

class SyncSnapshot {
  const SyncSnapshot(this.current, this.folders);

  final SyncData current;
  final Set<String> folders;

  SyncRows inventory(Set<String> sharedFolders) {
    final result = <String, SyncRow>{};
    for (final entry in current['tracks'].entries) {
      final paths = (entry.value['paths'] as List)
          .where((path) => sharedFolders.contains(path[0]))
          .toList();
      if (paths.isNotEmpty) {
        result[entry.key] = {...entry.value, 'paths': paths};
      }
    }
    return result;
  }
}

class LanSyncStore {
  LanSyncStore(this.db);
  final LibraryDatabase db;

  Future<String?> read(String key) async => (await (db.select(
    db.syncRecords,
  )..where((r) => r.key.equals(key))).getSingleOrNull())?.value;

  Future<void> write(String key, String value) => db
      .into(db.syncRecords)
      .insertOnConflictUpdate(SyncRecord(key: key, value: value));

  Future<SyncData> readBase(String peer) async {
    final raw = await read('peer:v2:$peer');
    return raw == null
        ? SyncData()
        : SyncData.decode(jsonDecode(raw) as SyncRow);
  }

  Future<SyncSnapshot> snapshot(SyncRows settings) => db.transaction(() async {
    final data = SyncData();
    final namedRoots = <String, List<LibraryRoot>>{};
    for (final root in await db.select(db.libraryRoots).get()) {
      if (root.requiresReselection) continue;
      if (portableFolderName(root.location) case final name?) {
        (namedRoots[name] ??= []).add(root);
      }
    }
    final folderByRoot = {
      for (final entry in namedRoots.entries)
        if (entry.value.length == 1 && entry.value.single.accessible)
          entry.value.single.location: entry.key,
    };
    final paths = <String, List<List<String>>>{};
    for (final row in await db.select(db.songLocations).get()) {
      if (!row.available) continue;
      if (folderByRoot[row.root] case final folder?) {
        (paths[row.songId] ??= []).add([
          folder,
          portableRelativePath(row.root, row.relativePath),
        ]);
      }
    }
    for (final song in await db.select(db.songs).get()) {
      if (paths[song.id] case final locations?) {
        locations.sort((a, b) => jsonEncode(a).compareTo(jsonEncode(b)));
        data['tracks'][song.id] = {
          'size': song.size,
          'digest': song.fileSha256,
          'paths': locations,
        };
      }
    }
    for (final row in await db.select(db.tags).get()) {
      data['tags'][row.id] = row.toJson();
    }
    for (final row in await db.select(db.songTags).get()) {
      data['songTags'][syncLink(row.songId, row.tagId)] = row.toJson();
    }
    final members = <String, List<String>>{};
    final playlistRows = await (db.select(
      db.playlistSongs,
    )..orderBy([(row) => OrderingTerm.asc(row.position)])).get();
    for (final row in playlistRows) {
      (members[row.playlistId] ??= []).add(row.songId);
    }
    for (final row in await db.select(db.playlists).get()) {
      data['playlists'][row.id] = {
        ...row.toJson(),
        'members': members[row.id] ?? <String>[],
      };
    }
    for (final row in await db.select(db.currentFilters).get()) {
      data['filters']['current'] = row.toJson();
    }
    data['settings'].addAll(settings);
    return SyncSnapshot(data, folderByRoot.values.toSet());
  });

  Future<void> apply({
    required String peer,
    required SyncSnapshot before,
    required SyncData merged,
    required Set<String> shared,
    required SyncRows settings,
    Map<String, String> songs = const {},
    Map<String, String> tags = const {},
    Map<String, String> playlists = const {},
  }) => db.transaction(() async {
    final latest = await snapshot(settings);
    if (syncJson(latest.current.sections) !=
            syncJson(before.current.sections) ||
        !latest.folders.containsAll(before.folders) ||
        !before.folders.containsAll(latest.folders)) {
      throw const FormatException('本机数据在同步期间发生变化，请重新同步。');
    }
    final scoped = scopeSyncSongs(remapSyncData(merged, songs: songs), shared);
    final local = remapSyncData(
      before.current,
      tags: tags,
      playlists: playlists,
    );
    final after = retainLocalSyncSongs(scoped, local, shared);

    await db.delete(db.playlistSongs).go();
    await db.delete(db.playlists).go();
    await db.delete(db.currentFilters).go();
    await db.delete(db.songTags).go();
    await db.delete(db.tags).go();
    await db.batch((batch) {
      batch.insertAll(db.tags, after['tags'].values.map(Tag.fromJson));
      batch.insertAll(
        db.songTags,
        after['songTags'].values.map(SongTag.fromJson),
      );
      batch.insertAll(
        db.currentFilters,
        after['filters'].values.map(CurrentFilter.fromJson),
      );
      batch.insertAll(
        db.playlists,
        after['playlists'].values.map(Playlist.fromJson),
      );
      batch.insertAll(db.playlistSongs, [
        for (final entry in after['playlists'].entries)
          for (final (index, song) in (entry.value['members'] as List).indexed)
            PlaylistSong(
              playlistId: entry.key,
              songId: song as String,
              position: index,
            ),
      ]);
    });
    await PlaylistRepository(db).ensureFavorites();
    await write('peer:v2:$peer', syncJson(merged.sections));
    await write('lan-pending-settings', syncJson(after['settings']));
  });

  Future<void> applyPendingSettings(
    Future<void> Function(SyncRows) apply,
  ) async {
    final pending = await read('lan-pending-settings');
    if (pending == null) return;
    await apply((jsonDecode(pending) as SyncRow).cast<String, SyncRow>());
    await (db.delete(
      db.syncRecords,
    )..where((row) => row.key.equals('lan-pending-settings'))).go();
  }
}
