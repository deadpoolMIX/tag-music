import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'lan_sync_connection.dart';
import 'lan_sync_merge.dart';
import 'lan_sync_store.dart';
import 'library_controller.dart';
import 'portable_paths.dart';

const _version = 2;

class LanSyncService {
  LanSyncService(this.library, this.readSettings, this.writeSettings)
    : store = LanSyncStore(library.db);

  final LibraryController library;
  final SyncRows Function() readSettings;
  final Future<void> Function(SyncRows) writeSettings;
  final LanSyncStore store;

  Future<LanSyncReceiver> listen(
    Future<bool?> Function(Set<String>) resolve,
    void Function(int songs) received,
  ) async {
    final key = await store.read('lan-key') ?? LanEndpoint.newKey();
    await store.write('lan-key', key);
    return LanSyncReceiver.open(base64Url.decode(key), (request) async {
      try {
        _checkVersion(request);
        return await library.syncLibrary(
          () => _accept(request, resolve, received),
        );
      } on FormatException catch (error) {
        return {'error': error.message};
      } on StateError catch (error) {
        return {'error': error.message};
      } catch (_) {
        return {'error': '电脑同步失败，请重新打开同步窗口再试。'};
      }
    });
  }

  Future<SyncRow> _accept(
    SyncRow request,
    Future<bool?> Function(Set<String>) resolve,
    void Function(int songs) received,
  ) async {
    final folders = (request['folders'] as List).cast<String>().toSet();
    if (request['scope'] != true) {
      await store.applyPendingSettings(writeSettings);
    }
    final before = await store.snapshot(readSettings());
    final sharedFolders = before.folders.intersection(folders);
    final inventory = before.inventory(sharedFolders);
    if (request['scope'] == true) {
      return {
        'version': _version,
        'folders': sharedFolders.toList(),
        'inventory': inventory,
      };
    }

    final device = request['device'] as String;
    if (device.length != 36) throw const FormatException('设备标识无效。');
    final remoteInventory = (request['inventory'] as SyncRow)
        .cast<String, SyncRow>();
    final matches = _matchSongs(remoteInventory, inventory);
    if (sharedFolders.length != folders.length ||
        syncJson(matches) != syncJson(request['matches'])) {
      throw const FormatException('共有目录的歌曲在同步期间发生变化，请重新同步。');
    }
    if (matches.isEmpty) {
      received(0);
      return {'version': _version};
    }

    final peer = 'phone:$device';
    final songs = matches.values.toSet();
    final here = _songData(before.current, songs);
    final incoming = _songData(
      SyncData.decode(request['data'] as SyncRow),
      matches.keys.toSet(),
    );
    final base = _songData(SyncData.decode(request['base'] as SyncRow), songs);
    final tags = _equivalentNames('tags', base, here, incoming);
    final playlists = _equivalentNames('playlists', base, here, incoming);
    final there = remapSyncData(
      incoming,
      songs: matches,
      tags: tags,
      playlists: playlists,
    );

    var merged = mergeSyncData(base, here, there, preferPhone: false);
    if (merged.conflicts.isNotEmpty) {
      final choice = await resolve(merged.conflicts);
      if (choice == null) return {'error': '本次同步已在电脑上取消。'};
      if (choice) merged = mergeSyncData(base, here, there, preferPhone: true);
    }
    await store.apply(
      peer: peer,
      before: before,
      merged: merged.data,
      shared: songs,
      settings: readSettings(),
    );
    await store.applyPendingSettings(writeSettings);
    received(matches.length);
    return {
      'version': _version,
      'data': merged.data.sections,
      'tags': tags,
      'playlists': playlists,
    };
  }

  Future<int> connect(String code) => library.syncLibrary(() async {
    final endpoint = LanEndpoint.decode(code);
    final peer = endpoint.peer;
    await store.applyPendingSettings(writeSettings);
    final device = await store.read('lan-device') ?? const Uuid().v4();
    await store.write('lan-device', device);
    final before = await store.snapshot(readSettings());
    final scope = await endpoint.exchange({
      'version': _version,
      'scope': true,
      'folders': before.folders.toList(),
    });
    _checkReply(scope);
    final folders = (scope['folders'] as List).cast<String>().toSet();
    final inventory = before.inventory(folders);
    final matches = _matchSongs(
      inventory,
      (scope['inventory'] as SyncRow).cast<String, SyncRow>(),
    );
    final songs = matches.keys.toSet();
    final base = await store.readBase(peer);
    final reply = await endpoint.exchange({
      'version': _version,
      'folders': folders.toList(),
      'device': device,
      'inventory': inventory,
      'matches': matches,
      if (songs.isNotEmpty) ...{
        'data': _songData(before.current, songs).sections,
        'base': _songData(base, matches.values.toSet()).sections,
      },
    });
    _checkReply(reply);
    if (songs.isNotEmpty) {
      await store.apply(
        peer: peer,
        before: before,
        merged: SyncData.decode(reply['data'] as SyncRow),
        shared: songs,
        settings: readSettings(),
        songs: matches.map((phone, computer) => MapEntry(computer, phone)),
        tags: (reply['tags'] as SyncRow).cast<String, String>(),
        playlists: (reply['playlists'] as SyncRow).cast<String, String>(),
      );
      await store.applyPendingSettings(writeSettings);
    }
    await store.write('lan-endpoint', endpoint.code);
    return matches.length;
  });
}

void _checkVersion(SyncRow message) {
  if (message['version'] != _version) {
    throw const FormatException('手机和电脑的同步版本不一致，请将两端都更新到当前版本。');
  }
}

void _checkReply(SyncRow reply) {
  if (reply['error'] case final String error) throw FormatException(error);
  _checkVersion(reply);
}

SyncData _songData(SyncData data, Set<String> songs) =>
    scopeSyncSongs(data, songs)..['tracks'].clear();

Map<String, String> _matchSongs(SyncRows phone, SyncRows computer) =>
    uniqueMusicMatches(
      syncTrackKeys(phone),
      syncTrackKeys(computer),
      matchDigest: false,
    );

Map<String, String> _equivalentNames(
  String section,
  SyncData base,
  SyncData here,
  SyncData incoming,
) {
  String key(SyncRow row) => '${row['kind'] ?? ''}:${row['nameKey']}';
  final exact = {
    for (final entry in here[section].entries) key(entry.value): entry.key,
  };
  return {
    for (final entry in incoming[section].entries)
      if (!base[section].containsKey(entry.key) &&
          !here[section].containsKey(entry.key))
        if (exact[key(entry.value)] case final id?
            when !incoming[section].containsKey(id))
          entry.key: id,
  };
}
