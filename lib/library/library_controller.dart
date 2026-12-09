import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../core/settings.dart';
import '../playback/documents.dart';
import 'database.dart';
import 'library_backup.dart';
import 'library_relocation.dart';
import 'portable_paths.dart';
import 'tag_repository.dart';
import 'filter_rule.dart';
import 'filter_repository.dart';
import 'playlist_repository.dart';
import 'scheduled_backup.dart';
import 'song_file_editor.dart';
import '../playback/playback_queue.dart';

export 'filter_rule.dart' show LibrarySort;

final libraryProvider = Provider<LibraryController?>((ref) => null);

class LibraryTrack {
  const LibraryTrack(this.song, this.location);
  final Song song;
  final String? location;
  bool get available => location != null;
  String get title =>
      song.title?.trim().isNotEmpty == true ? song.title! : song.name;
  ProbeTrack get probe => ProbeTrack(
    location: location ?? song.location,
    name: song.name,
    size: song.size,
    modified: song.modified,
  );
  QueueSong get queueSong => QueueSong(songId: song.id, track: probe);

  bool matchesSearch(String query) =>
      title.toLowerCase().contains(query) ||
      song.name.toLowerCase().contains(query) ||
      song.artist?.toLowerCase().contains(query) == true ||
      song.album?.toLowerCase().contains(query) == true;
}

class LibraryController extends ChangeNotifier {
  LibraryController(
    this.db,
    this.documents, {
    FilterRepository? filterStore,
    HomeFolderVisibilityStore? settings,
  }) : tagsStore = TagRepository(db),
       playlistsStore = PlaylistRepository(db),
       filterStore = filterStore ?? FilterRepository(db),
       _settings = settings;
  final LibraryDatabase db;
  final DocumentAccess documents;
  late final scheduledBackup = ScheduledLibraryBackup(db, documents);
  final TagRepository tagsStore;
  final PlaylistRepository playlistsStore;
  List<Playlist> playlists = [];
  Map<String, List<String>> playlistSongIds = {};
  final FilterRepository filterStore;
  FilterPreferences filterPreferences = FilterPreferences();
  String filterQuery = '';
  String? filterLoadError;
  String? filterSaveError;
  bool filterDeletingTag = false;
  int _filterWritesPending = 0;
  int _filterWriteRevision = 0;
  Future<void>? _filterWrites;
  List<LibraryTrack>? _matchedCache;
  final _filteredCache = <(LibrarySort, bool), List<LibraryTrack>>{};
  bool get filterSaving => _filterWritesPending > 0;

  List<LibraryTrack> get filterMatches => _matchedCache ??= List.unmodifiable(
    filterLoadError != null
        ? <LibraryTrack>[]
        : availableTracks.where(
            (t) => filterPreferences.rule.matches(
              tagIdsBySong[t.song.id] ?? const {},
            ),
          ),
  );

  List<LibraryTrack> get filtered => filterResults(
    order: filterPreferences.sort,
    descending: filterPreferences.descending,
  );

  List<LibraryTrack> filterResults({
    required LibrarySort order,
    required bool descending,
  }) {
    final key = (order, descending);
    if (_filteredCache[key] case final cached?) return cached;
    final needle = filterQuery.trim().toLowerCase();
    final rows = filterMatches
        .where((t) => needle.isEmpty || t.matchesSearch(needle))
        .toList();
    _sortTracks(rows, order, descending);
    return _filteredCache[key] = List.unmodifiable(rows);
  }

  void _invalidateFilter() {
    _matchedCache = null;
    _filteredCache.clear();
  }

  void searchFilter(String text) {
    filterQuery = text;
    _filteredCache.clear();
    _publish();
  }

  Future<void> updateFilter({
    FilterRule? rule,
    LibrarySort? order,
    bool? reverse,
    bool reset = false,
  }) {
    if (restoringBackup ||
        filterDeletingTag ||
        (filterLoadError != null && !reset)) {
      return Future.value();
    }
    filterPreferences = FilterPreferences(
      rule: rule ?? filterPreferences.rule,
      sort: order ?? filterPreferences.sort,
      descending: reverse ?? filterPreferences.descending,
    );
    filterLoadError = null;
    if (reset) filterQuery = '';
    _invalidateFilter();
    final preferences = filterPreferences;
    final revision = ++_filterWriteRevision;
    _filterWritesPending++;
    _publish();
    final previous = _filterWrites;
    return _filterWrites = () async {
      if (previous != null) await previous;
      try {
        await filterStore.save(preferences);
        if (revision == _filterWriteRevision) filterSaveError = null;
      } catch (error) {
        if (revision == _filterWriteRevision) filterSaveError = '筛选未保存：$error';
      } finally {
        _filterWritesPending--;
        if (_filterWritesPending == 0) _filterWrites = null;
        _publish();
      }
    }();
  }

  Future<void> clearFilter() => updateFilter(
    rule: FilterRule(),
    order: LibrarySort.modified,
    reverse: true,
    reset: true,
  );

  List<LibraryTrack> tracks = [];
  Map<String, int> _playCounts = {};
  final _playCountRevision = ValueNotifier(0);
  Listenable get playCountChanges => _playCountRevision;
  int playCount(String songId) => _playCounts[songId] ?? 0;
  List<LibraryTrack>? _availabilitySource;
  Map<String, LibraryTrack> _availableById = const {};
  Map<String, LibraryTrack> get _availableTracksById {
    if (!identical(_availabilitySource, tracks)) {
      _availabilitySource = tracks;
      _availableById = {
        for (final track in tracks)
          if (track.available) track.song.id: track,
      };
    }
    return _availableById;
  }

  Iterable<LibraryTrack> get availableTracks => _availableTracksById.values;
  Map<String, List<SongLocation>> _locationsByRoot = const {};
  Map<String, List<String>> _missingSongIdsByRoot = const {};
  final HomeFolderVisibilityStore? _settings;
  final _hiddenHomeFolders = ValueNotifier<Set<String>>(const {});
  Future<bool>? _folderVisibilityWrite;
  Listenable get homeFolderVisibilityChanges => _hiddenHomeFolders;
  bool isFolderHiddenOnHome(String root) =>
      _hiddenHomeFolders.value.contains(root);

  Future<bool> toggleFolderOnHome(String root) {
    final previous = _folderVisibilityWrite;
    return _folderVisibilityWrite = () async {
      await previous;
      if (_closed) return false;
      final next = {..._hiddenHomeFolders.value};
      if (!next.add(root)) next.remove(root);
      try {
        await _settings?.writeHiddenHomeFolders(next.toList());
      } catch (error) {
        debugPrint('保存文件夹显示状态失败：$error');
        return false;
      }
      if (!_closed) {
        _visibleCache = null;
        _hiddenHomeFolders.value = next;
      }
      return true;
    }();
  }

  int folderSongCount(String root) => _locationsByRoot[root]?.length ?? 0;

  List<LibraryTrack> folderTracks(String root) {
    final byId = _availableTracksById;
    final rows = [
      for (final location in _locationsByRoot[root] ?? const <SongLocation>[])
        LibraryTrack(byId[location.songId]!.song, location.location),
    ];
    _sortTracks(rows, sort, descending);
    return rows;
  }

  List<LibraryRoot> roots = [];
  List<Tag> tags = [];
  Map<String, Set<String>> tagIdsBySong = {};
  Map<String, List<String>> _songIdsByTag = {};
  Map<String, int> tagCounts = {};
  String query = '';
  LibrarySort sort = LibrarySort.modified;
  bool descending = true;
  bool showMissing = false;
  bool scanning = false;
  bool choosing = false;
  bool restoringBackup = false;
  Future<Object?>? _syncTask;
  bool get syncing => _syncTask != null;
  bool relocating = false;
  bool hashingBaselines = false;
  bool baselineCancelling = false;
  int baselineProcessed = 0;
  bool get directoryBusy =>
      scanning ||
      choosing ||
      restoringBackup ||
      _syncTask != null ||
      relocating ||
      hashingBaselines ||
      _fileEditTask != null ||
      _removeTask != null;
  bool _cancelled = false;
  bool _closed = false;
  int discovered = 0;
  int metadataReads = 0;
  String? scanningRoot;
  String? _message;
  String? get message => _message;
  Timer? _messageTimer;
  Future<void>? _scanTask;
  Future<bool>? _removeTask;
  Future<bool>? _restoreTask;
  Future<void>? _relocationTask;
  Future<void>? _baselineTask;
  Future<void>? _baselineCancellation;
  Future<(SavedSongFile, bool)>? _fileEditTask;
  List<LibraryTrack>? _homeOrderCache;
  List<LibraryTrack>? _visibleCache;

  void _setMessage(String? value, {bool transient = false}) {
    _messageTimer?.cancel();
    _message = value;
    if (value != null && transient && !_closed) {
      _messageTimer = Timer(const Duration(seconds: 4), () {
        _message = null;
        _publish();
      });
    }
  }

  List<LibraryTrack> get visible {
    if (_visibleCache case final cached?) return cached;
    final ordered = _homeOrderCache ??= _orderedHomeTracks();
    final hidden = {
      for (final root in _hiddenHomeFolders.value)
        if (showMissing)
          ...?_missingSongIdsByRoot[root]
        else
          for (final location
              in _locationsByRoot[root] ?? const <SongLocation>[])
            location.songId,
    };
    return _visibleCache = hidden.isEmpty
        ? ordered
        : List.unmodifiable(
            ordered.where((track) => !hidden.contains(track.song.id)),
          );
  }

  List<LibraryTrack> _orderedHomeTracks() {
    final needle = query.trim().toLowerCase();
    final rows =
        (showMissing
                ? tracks.where((track) => !track.available)
                : availableTracks)
            .where((t) => needle.isEmpty || t.matchesSearch(needle))
            .toList();
    _sortTracks(rows, sort, descending);
    return List.unmodifiable(rows);
  }

  List<LibraryTrack> playedTracks({
    LibrarySort? order,
    required bool descending,
  }) {
    final rows = tracks.where((track) => playCount(track.song.id) > 0).toList();
    if (order case final field?) {
      _sortTracks(rows, field, descending);
    } else {
      rows.sort((left, right) {
        final count = playCount(left.song.id)
            .compareTo(playCount(right.song.id));
        if (count != 0) return descending ? -count : count;
        final title = left.title.toLowerCase().compareTo(
          right.title.toLowerCase(),
        );
        return title != 0 ? title : left.song.id.compareTo(right.song.id);
      });
    }
    return rows;
  }

  Future<void> recordCompletedPlay(String songId) async {
    if (_closed || restoringBackup) return;
    final updated = await db.customWriteReturning(
      '''
      INSERT INTO song_play_counts (song_id, play_count)
      SELECT id, 1 FROM songs WHERE id = ?
      ON CONFLICT(song_id) DO UPDATE SET play_count = play_count + 1
      RETURNING play_count
      ''',
      variables: [Variable(songId)],
      updates: {db.songPlayCounts},
    );
    if (_closed || restoringBackup || updated.isEmpty) return;
    _playCounts[songId] = updated.single.read<int>('play_count');
    _playCountRevision.value++;
  }

  Future<void> _loadPlayCounts() async {
    _playCounts = {
      for (final row in await db.select(db.songPlayCounts).get())
        row.songId: row.playCount,
    };
    if (!_closed) _playCountRevision.value++;
  }

  List<LibraryTrack> selectedTracks(Set<String> ids) {
    final rows = availableTracks.where((t) => ids.contains(t.song.id)).toList();
    _sortTracks(rows, sort, descending);
    return rows;
  }

  /// A full-library snapshot, independent of all page and persisted filters.
  /// Cache by the data snapshot, never by playback notifications.
  List<LibraryTrack>? _searchSource;
  final _searchResults = <(String, LibrarySort, bool), List<LibraryTrack>>{};

  List<LibraryTrack> searchTracks(
    String text, {
    LibrarySort order = LibrarySort.modified,
    bool descending = true,
  }) {
    final needle = text.trim().toLowerCase();
    if (!identical(_searchSource, tracks)) {
      _searchResults.clear();
      _searchSource = tracks;
    }
    final key = (needle, order, descending);
    if (_searchResults[key] case final cached?) return cached;
    final rows = availableTracks
        .where((t) => needle.isEmpty || t.matchesSearch(needle))
        .toList();
    _sortTracks(rows, order, descending);
    if (_searchResults.length >= 8) {
      _searchResults.remove(_searchResults.keys.first);
    }
    return _searchResults[key] = List.unmodifiable(rows);
  }

  void _sortTracks(List<LibraryTrack> rows, LibrarySort sort, bool descending) {
    if (sort == LibrarySort.modified) {
      rows.sort((a, b) {
        final left = a.song.modified;
        final right = b.song.modified;
        if (left == null && right != null) return 1;
        if (right == null && left != null) return -1;
        final time = left == null ? 0 : left.compareTo(right!);
        if (time != 0) return descending ? -time : time;
        final name = a.song.name.compareTo(b.song.name);
        return name != 0 ? name : a.song.id.compareTo(b.song.id);
      });
      return;
    }
    String value(LibraryTrack t) => switch (sort) {
      LibrarySort.title => t.title,
      LibrarySort.artist => t.song.artist ?? '',
      LibrarySort.album => t.song.album ?? '',
      LibrarySort.name => t.song.name,
      LibrarySort.modified => throw StateError('handled above'),
    };
    rows.sort((a, b) {
      var result = value(a).toLowerCase().compareTo(value(b).toLowerCase());
      if (result == 0) result = a.song.name.compareTo(b.song.name);
      if (result == 0) result = a.song.id.compareTo(b.song.id);
      return descending ? -result : result;
    });
  }

  void _publish() {
    if (!_closed) notifyListeners();
  }

  void filter({
    String? text,
    LibrarySort? order,
    bool? reverse,
    bool? missing,
  }) {
    query = text ?? query;
    sort = order ?? sort;
    descending = reverse ?? descending;
    showMissing = missing ?? showMissing;
    _homeOrderCache = null;
    _visibleCache = null;
    _publish();
  }

  Future<void> initialize() async {
    try {
      _hiddenHomeFolders.value =
          (await _settings?.readHiddenHomeFolders())?.toSet() ?? const {};
    } catch (error) {
      debugPrint('读取文件夹显示状态失败：$error');
    }
    // Import legacy directory bookmarks; no audio is opened at startup.
    for (final root in await documents.roots()) {
      await _addRoot(root);
    }
    await playlistsStore.ensureFavorites();
    await reload();
    await _loadPlayCounts();
  }

  Future<void> _loadFilter() async {
    filterLoadError = null;
    filterSaveError = null;
    try {
      filterPreferences = await filterStore.load();
      if (!tags
          .map((t) => t.id)
          .toSet()
          .containsAll(filterPreferences.rule.referencedIds)) {
        throw const FormatException('筛选引用的标签不存在');
      }
    } catch (error) {
      filterLoadError = '无法读取筛选：$error';
    }
    _invalidateFilter();
    _publish();
  }

  Future<bool> restoreBackup(
    LibraryBackup backup,
    File recoveryFile, {
    required bool trustedLocations,
  }) {
    if (_closed || directoryBusy || filterDeletingTag) {
      throw StateError('请等待当前曲库操作结束');
    }
    restoringBackup = true;
    final task = _restoreBackup(backup, recoveryFile, trustedLocations);
    _restoreTask = task;
    _publish();
    return task;
  }

  Future<T> syncLibrary<T>(Future<T> Function() transfer) async {
    if (_closed || directoryBusy || filterDeletingTag) {
      throw StateError('请等待当前曲库操作结束');
    }
    final task = Future<T>(() async {
      await _filterWrites;
      try {
        return await transfer();
      } finally {
        await reload(publish: false);
        await _loadFilter();
      }
    });
    _syncTask = task;
    _publish();
    try {
      return await task;
    } finally {
      _syncTask = null;
      _publish();
    }
  }

  Future<bool> _restoreBackup(
    LibraryBackup backup,
    File recoveryFile,
    bool trustedLocations,
  ) async {
    try {
      await _filterWrites;
      // All current bookmarks have already been imported into the database.
      // Clearing the legacy cache prevents old directories returning on restart.
      await documents.clearDirectoryBookmarks();
      await backup.restore(
        db,
        recoveryFile: recoveryFile,
        trustedLocations: trustedLocations,
      );
      try {
        await reload(publish: false);
        await _loadPlayCounts();
        await _loadFilter();
        return true;
      } catch (error, stack) {
        debugPrint('备份已恢复，重新加载曲库失败：$error\n$stack');
        return false;
      }
    } finally {
      restoringBackup = false;
      _restoreTask = null;
      _publish();
    }
  }

  Future<void> runRelocation(
    Future<void> Function(LibraryRelocation relocation) work,
  ) {
    if (_closed || directoryBusy) {
      throw StateError('请等待当前曲库操作结束');
    }
    relocating = true;
    final task = _runRelocation(work);
    _relocationTask = task;
    _publish();
    return task;
  }

  Future<void> _runRelocation(
    Future<void> Function(LibraryRelocation relocation) work,
  ) async {
    try {
      await work(LibraryRelocation(db, documents));
      await reload();
    } finally {
      relocating = false;
      _relocationTask = null;
      _publish();
    }
  }

  void startBaselines() {
    if (_closed || directoryBusy) return;
    hashingBaselines = true;
    baselineProcessed = 0;
    _setMessage(null);
    _baselineTask = _saveBaselines();
    _publish();
  }

  Future<void> _saveBaselines() async {
    try {
      final (saved, failed) = await LibraryRelocation(db, documents)
          .saveBaselines(
            cancelled: () => baselineCancelling,
            progress: (count) {
              baselineProcessed = count;
              if (count % 16 == 0) _publish();
            },
          );
      await reload(publish: false);
      _setMessage(
        '${baselineCancelling ? '已取消。' : ''}新增保存 $saved 首指纹。'
        '${failed == 0 ? '' : '另有 $failed 首未能读取。'}',
        transient: true,
      );
    } catch (error, stack) {
      debugPrint('保存歌曲指纹失败：$error\n$stack');
      _setMessage('保存指纹失败，请检查存储空间后重试。', transient: true);
    } finally {
      await _baselineCancellation;
      hashingBaselines = false;
      baselineCancelling = false;
      _baselineCancellation = null;
      _baselineTask = null;
      _publish();
    }
  }

  void cancelBaselines() {
    if (!hashingBaselines || baselineCancelling) return;
    baselineCancelling = true;
    _baselineCancellation = documents.cancelMusicHash().catchError(
      (Object error) => debugPrint('取消歌曲指纹读取：$error'),
    );
    _publish();
  }

  Set<String> tagsForSong(String songId) =>
      Set.unmodifiable(tagIdsBySong[songId] ?? const <String>{});

  LibraryTrack? availableTrack(String songId) => _availableTracksById[songId];

  ProbeTrack? resolveSong(String songId) => availableTrack(songId)?.probe;

  List<LibraryTrack> playlistTracks(String id) {
    final list = playlists.where((p) => p.id == id).firstOrNull;
    if (list?.kind == 'smart') {
      return matchingTracks(smartPreferences(list!));
    }
    final byId = _availableTracksById;
    return List.unmodifiable([
      for (final songId in playlistSongIds[id] ?? const <String>[])
        ?byId[songId],
    ]);
  }

  FilterPreferences smartPreferences(Playlist list) {
    final preferences = PlaylistRepository.preferences(list);
    if (!tags
        .map((t) => t.id)
        .toSet()
        .containsAll(preferences.rule.referencedIds)) {
      throw const FormatException('智能歌单引用的标签不存在');
    }
    return preferences;
  }

  List<LibraryTrack> matchingTracks(FilterPreferences preferences) {
    final rows = availableTracks
        .where(
          (t) => preferences.rule.matches(tagIdsBySong[t.song.id] ?? const {}),
        )
        .toList();
    _sortTracks(rows, preferences.sort, preferences.descending);
    return List.unmodifiable(rows);
  }

  Future<String> createSmartPlaylist(
    String name,
    FilterPreferences preferences,
  ) async {
    final id = await playlistsStore.createSmart(name, preferences);
    await reloadPlaylists();
    return id;
  }

  Future<void> editSmartPlaylist(
    String id,
    FilterPreferences preferences,
  ) async {
    await playlistsStore.editSmart(id, preferences);
    await reloadPlaylists();
  }

  /// Compare actual available membership, including the loss of song-tag links.
  /// Preview fails closed if any stored rule is unreadable.
  List<String> tagDeletionEffects(String id) {
    if (filterLoadError != null) throw StateError(filterLoadError!);
    final rules = <String, FilterPreferences>{
      '当前筛选': filterPreferences,
      for (final list in playlists.where((p) => p.kind == 'smart'))
        '智能歌单“${list.name}”': smartPreferences(list),
    };
    return [
      for (final entry in rules.entries)
        if (entry.value.rule.referencedIds.contains(id))
          _tagRuleEffect(entry.key, entry.value.rule, id),
    ];
  }

  String _tagRuleEffect(String name, FilterRule rule, String id) {
    final next = rule.without(id);
    var before = 0;
    var after = 0;
    for (final track in availableTracks) {
      final tags = tagIdsBySong[track.song.id] ?? const <String>{};
      if (rule.matches(tags)) before++;
      if (next.matches({...tags}..remove(id))) after++;
    }
    final boxes = [
      if (rule.allTagIds.contains(id)) '全部具备',
      if (rule.anyTagIds.contains(id)) '任一具备',
      if (rule.excludedTagIds.contains(id)) '排除标签',
    ];
    return '$name：$before → $after 首（${boxes.join('、')}）';
  }

  Future<void> reloadPlaylists() async {
    final snapshot = await playlistsStore.load();
    playlists = snapshot.playlists;
    playlistSongIds = snapshot.songIds;
    _publish();
  }

  Future<String> createPlaylist(String name, Iterable<String> songIds) async {
    final id = await playlistsStore.create(name, songIds);
    await reloadPlaylists();
    return id;
  }

  Future<void> renamePlaylist(String id, String name) async {
    await playlistsStore.rename(id, name);
    await reloadPlaylists();
  }

  Future<void> deletePlaylist(String id) async {
    await playlistsStore.delete(id);
    await reloadPlaylists();
  }

  Future<void> addPlaylistSongs(String id, Iterable<String> songs) async {
    await playlistsStore.add(id, songs);
    await reloadPlaylists();
  }

  Future<void> addSongsToPlaylists(
    Iterable<String> ids,
    Iterable<String> songs,
  ) async {
    await playlistsStore.addToMany(ids, songs);
    await reloadPlaylists();
  }

  bool isFavorite(String songId) {
    final favorite = playlists
        .where(
          (list) =>
              list.kind == 'regular' && list.nameKey == favoritesPlaylistName,
        )
        .firstOrNull;
    return favorite != null &&
        playlistSongIds[favorite.id]?.contains(songId) == true;
  }

  Future<void> toggleFavorite(String songId) async {
    await playlistsStore.toggleFavorite(songId);
    await reloadPlaylists();
  }

  Future<void> removePlaylistSongs(String id, Iterable<String> songs) async {
    await playlistsStore.remove(id, songs);
    await reloadPlaylists();
  }

  Future<void> reorderPlaylist(String id, List<String> ordered) async {
    final saved = playlistSongIds[id] ?? const <String>[];
    final moved = ordered.toSet();
    if (moved.length != ordered.length || !saved.toSet().containsAll(moved)) {
      throw ArgumentError('歌曲列表已变化，请重新排序');
    }
    // Keep hidden songs in their saved slots so they reappear in the playlist.
    var index = 0;
    await playlistsStore.reorder(id, [
      for (final songId in saved)
        moved.contains(songId) ? ordered[index++] : songId,
    ]);
    await reloadPlaylists();
  }

  int countForTag(String tagId) => tagCounts[tagId] ?? 0;

  List<LibraryTrack> tracksForTag(String tagId) => List.unmodifiable(
    (_songIdsByTag[tagId] ?? const <String>[])
        .map((id) => _availableTracksById[id])
        .nonNulls,
  );

  Future<void> reloadTags({bool withPlaylists = false}) async {
    final snapshot = await tagsStore.load();
    final saved = withPlaylists ? await playlistsStore.load() : null;
    tags = snapshot.tags;
    tagIdsBySong = snapshot.bySong;
    _songIdsByTag = snapshot.byTag;
    tagCounts = _countTags(snapshot.bySong);
    if (saved != null) {
      playlists = saved.playlists;
      playlistSongIds = saved.songIds;
    }
    _invalidateFilter();
    _publish();
  }

  Future<String> createTag(String name) async {
    final id = await tagsStore.create(name);
    await reloadTags();
    return id;
  }

  Future<void> renameTag(String id, String name) async {
    await tagsStore.rename(id, name);
    await reloadTags();
  }

  Future<void> deleteTag(String id) async {
    if (filterDeletingTag) throw StateError('正在删除标签');
    filterDeletingTag = true;
    _publish();
    try {
      await _filterWrites;
      // Do not overwrite an unreadable rule with a default during deletion.
      await tagsStore.delete(
        id,
        currentFilter: filterLoadError == null ? filterPreferences : null,
      );
      filterPreferences = filterPreferences.without(id);
      if (filterLoadError == null) filterSaveError = null;
      // Publish pruned rules and tags together, avoiding an intermediate frame
      // in which a valid saved rule appears to reference a missing tag.
      await reloadTags(withPlaylists: true);
    } finally {
      filterDeletingTag = false;
      _publish();
    }
  }

  Future<void> changeSongTags(
    String tagId,
    Iterable<String> songIds, {
    required bool add,
  }) => editSongTags(
    songIds,
    add: add ? {tagId} : const {},
    remove: add ? const {} : {tagId},
  );

  Future<void> editSongTags(
    Iterable<String> songIds, {
    required Set<String> add,
    required Set<String> remove,
  }) async {
    if (add.isEmpty && remove.isEmpty) return;
    await tagsStore.editSongs(songIds, add: add, remove: remove);
    await reloadTags();
  }

  Future<void> _addRoot(String root) => db
      .into(db.libraryRoots)
      .insert(
        LibraryRootsCompanion.insert(location: root),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> reload({bool publish = true}) async {
    final nextRoots = await db.select(db.libraryRoots).get();
    final songs = await db.select(db.songs).get();
    final locations = await db.select(db.songLocations).get();
    final bySong = <String, String>{};
    final byRoot = <String, List<SongLocation>>{};
    final unavailableRoots = nextRoots
        .where((r) => !r.accessible)
        .map((r) => r.location)
        .toSet();
    for (final row in locations) {
      if (row.available && !unavailableRoots.contains(row.root)) {
        bySong.putIfAbsent(row.songId, () => row.location);
        (byRoot[row.root] ??= []).add(row);
      }
    }
    final missingByRoot = <String, List<String>>{};
    for (final row in locations) {
      if (!bySong.containsKey(row.songId)) {
        (missingByRoot[row.root] ??= []).add(row.songId);
      }
    }
    final tagSnapshot = await tagsStore.load();
    final playlistSnapshot = await playlistsStore.load();
    roots = nextRoots;
    _locationsByRoot = byRoot;
    _missingSongIdsByRoot = missingByRoot;
    tracks = [for (final song in songs) LibraryTrack(song, bySong[song.id])];
    _homeOrderCache = null;
    _visibleCache = null;
    tags = tagSnapshot.tags;
    tagIdsBySong = tagSnapshot.bySong;
    _songIdsByTag = tagSnapshot.byTag;
    tagCounts = _countTags(tagSnapshot.bySong);
    playlists = playlistSnapshot.playlists;
    playlistSongIds = playlistSnapshot.songIds;
    _invalidateFilter();
    if (publish) _publish();
  }

  Future<(SavedSongFile, bool)> editSongFile(
    EditableSongFile original,
    Future<SavedSongFile> Function() save,
  ) {
    if (_closed || directoryBusy) {
      throw const SongEditorException('请等待当前曲库操作结束后再保存');
    }
    final task = _fileEditTask = _editSongFile(original, save).whenComplete(() {
      _fileEditTask = null;
      _publish();
    });
    _publish();
    return task;
  }

  Future<(SavedSongFile, bool)> _editSongFile(
    EditableSongFile original,
    Future<SavedSongFile> Function() save,
  ) async {
    final song = await (db.select(
      db.songs,
    )..where((r) => r.identity.equals(original.identity))).getSingleOrNull();
    final saved = await save();
    if (song == null) return (saved, true);

    final draft = saved.draft;
    final file = draft.file;
    try {
      await db.transaction(() async {
        // A previously removed file may still have its own history in the
        // library. Free the reused path without transferring that history.
        if (file.identity != original.identity) {
          final previous = await (db.select(
            db.songs,
          )..where((r) => r.identity.equals(file.identity))).getSingleOrNull();
          if (previous != null) {
            await (db.update(
              db.songs,
            )..where((r) => r.id.equals(previous.id))).write(
              SongsCompanion(identity: Value('missing:${previous.id}')),
            );
            await (db.update(db.songLocations)
                  ..where((r) => r.songId.equals(previous.id)))
                .write(const SongLocationsCompanion(available: Value(false)));
          }
        }

        final locations = await (db.select(
          db.songLocations,
        )..where((r) => r.songId.equals(song.id))).get();
        String updatedLocation(String location) {
          final documentId = saved.documentId;
          if (documentId == null) return file.location;
          final marker = location.indexOf('/document/');
          if (marker == -1) return file.location;
          return '${location.substring(0, marker)}/document/'
              '${Uri.encodeComponent(documentId)}';
        }

        for (final row in locations) {
          final relative = saved.documentId == null ? p.context : p.posix;
          final folder = relative.dirname(row.relativePath);
          await (db.update(db.songLocations)..where(
                (r) => r.songId.equals(song.id) & r.root.equals(row.root),
              ))
              .write(
                SongLocationsCompanion(
                  location: Value(updatedLocation(row.location)),
                  relativePath: Value(
                    folder == '.'
                        ? file.name
                        : relative.join(folder, file.name),
                  ),
                ),
              );
        }
        await (db.update(db.songs)..where((r) => r.id.equals(song.id))).write(
          SongsCompanion(
            identity: Value(file.identity),
            location: Value(updatedLocation(song.location)),
            name: Value(file.name),
            size: Value(saved.size),
            modified: Value(saved.modified),
            title: Value(draft.metadata.title),
            artist: Value(draft.metadata.artist),
            album: Value(draft.metadata.album),
            durationMs: Value(
              draft.metadata.duration?.inMilliseconds ?? song.durationMs,
            ),
            metadataError: const Value(null),
            fileSha256: Value(draft.digest),
          ),
        );
      });
      await reload();
      return (saved, true);
    } catch (error) {
      debugPrint('已保存歌曲文件，曲库同步失败：$error');
      return (saved, false);
    }
  }

  Map<String, int> _countTags(Map<String, Set<String>> bySong) {
    final counts = <String, int>{};
    for (final songId in _availableTracksById.keys) {
      for (final id in bySong[songId] ?? const <String>{}) {
        counts.update(id, (value) => value + 1, ifAbsent: () => 1);
      }
    }
    return counts;
  }

  Future<void> chooseDirectory() async {
    if (_closed || directoryBusy) return;
    choosing = true;
    _publish();
    String? root;
    try {
      root = await documents.pickDirectory();
      if (root != null) {
        if (roots.any(
          (row) => row.location == root && row.requiresReselection,
        )) {
          _setMessage('这个目录已在列表中，请在管理目录中点“重新定位”。');
          return;
        }
        await _addRoot(root);
        await reload();
      }
    } catch (e) {
      _setMessage('目录选择失败：$e', transient: true);
    } finally {
      choosing = false;
      _publish();
    }
    if (root != null) await scan([root]);
  }

  Future<bool> removeDirectory(String root) {
    if (_closed ||
        directoryBusy ||
        !roots.any((directory) => directory.location == root)) {
      return Future.value(false);
    }
    final task = _removeDirectory(root);
    _removeTask = task;
    _publish();
    return task;
  }

  Future<bool> _removeDirectory(String root) async {
    try {
      // Clear the legacy bookmark first so initialization cannot reimport it.
      // The database still holds the directory if the transaction fails.
      await documents.forgetDirectory(root);
      await db.transaction(() async {
        await (db.delete(
          db.songLocations,
        )..where((row) => row.root.equals(root))).go();
        await (db.delete(
          db.libraryRoots,
        )..where((row) => row.location.equals(root))).go();
      });
      _setMessage(null);
      await reload();
      return true;
    } catch (_) {
      _setMessage('目录列表更新失败，请重试。', transient: true);
      return false;
    } finally {
      _removeTask = null;
      _publish();
    }
  }

  void cancelScan() {
    if (scanning) {
      _cancelled = true;
      _setMessage('正在取消，已提交的目录仍保留…');
      _publish();
    }
  }

  Future<void> scan([List<String>? selected]) {
    if (_closed || directoryBusy) return Future.value();
    final pending = {
      for (final root in roots)
        if (root.requiresReselection) root.location,
    };
    final targets = (selected ?? roots.map((root) => root.location))
        .where((root) => !pending.contains(root))
        .toList();
    if (targets.isEmpty) return Future.value();
    return _scanTask = _scan(targets);
  }

  Future<void> _scan(List<String> selected) async {
    scanning = true;
    _cancelled = false;
    discovered = 0;
    metadataReads = 0;
    _setMessage(null);
    _publish();
    var failures = 0;
    String? result;
    try {
      for (final root in selected) {
        if (_cancelled) break;
        scanningRoot = root;
        await _addRoot(root);
        try {
          final existing = {for (final t in tracks) t.song.identity: t.song};
          final staged = <String, (ScannedFile, Song)>{};
          await for (final file in documents.scan(
            root,
            cancelled: () => _cancelled,
          )) {
            if (_cancelled) break;
            discovered++;
            final old = existing[file.identity];
            Song song;
            if (old != null &&
                old.metadataError == null &&
                file.size != null &&
                file.modified != null &&
                old.size == file.size &&
                old.modified == file.modified) {
              song = old.copyWith(name: file.name, location: file.location);
            } else {
              TrackMetadata? metadata;
              String? failure;
              try {
                metadataReads++;
                metadata = await documents.metadata(file.probe);
              } catch (e) {
                failure = '元数据不可读：$e';
              }
              if (_cancelled) break;
              song = Song(
                id: old?.id ?? const Uuid().v4(),
                identity: file.identity,
                location: file.location,
                name: file.name,
                size: file.size,
                modified: file.modified,
                title: failure == null ? metadata?.title : old?.title,
                artist: failure == null ? metadata?.artist : old?.artist,
                album: failure == null ? metadata?.album : old?.album,
                durationMs: failure == null
                    ? metadata?.duration?.inMilliseconds
                    : old?.durationMs,
                metadataError: failure,
                fileSha256:
                    old != null &&
                        file.size != null &&
                        file.modified != null &&
                        old.size == file.size &&
                        old.modified == file.modified
                    ? old.fileSha256
                    : null,
              );
            }
            staged[file.identity] = (file, song);
            if (discovered % 10 == 0) _publish();
          }
          if (_cancelled) break;
          final pendingRows =
              await (db.select(db.songLocations)..where(
                    (row) =>
                        row.root.equals(root) & row.available.equals(false),
                  ))
                  .get();
          final pending = {
            for (final track in tracks)
              if (track.song.identity == 'pending:${track.song.id}')
                track.song.id: track.song,
          };
          Set<String> pathKey(String path, int? size) => {
            jsonEncode([portableRelativePath(root, path), size]),
          };
          final recovered = uniqueMusicMatches(
            {
              for (final row in pendingRows)
                if (pending.containsKey(row.songId))
                  row.songId: pathKey(
                    row.relativePath,
                    pending[row.songId]!.size,
                  ),
            },
            {
              for (final (file, _) in staged.values)
                if (!existing.containsKey(file.identity))
                  file.identity: pathKey(file.relativePath, file.size),
            },
          );
          for (final MapEntry(key: id, value: identity) in recovered.entries) {
            final (file, song) = staged[identity]!;
            staged[identity] = (file, song.copyWith(id: id));
          }
          if (_cancelled) break;
          // Atomic per root: interrupted enumeration never marks unseen files missing.
          await db.transaction(() async {
            await (db.update(db.songLocations)
                  ..where((r) => r.root.equals(root)))
                .write(const SongLocationsCompanion(available: Value(false)));
            await db.batch((batch) {
              for (final (file, song) in staged.values) {
                batch.insert(
                  db.songs,
                  song,
                  onConflict: DoUpdate((_) => song.toCompanion(false)),
                );
                batch.insert(
                  db.songLocations,
                  SongLocationsCompanion.insert(
                    songId: song.id,
                    root: root,
                    location: file.location,
                    relativePath: file.relativePath,
                  ),
                  onConflict: DoUpdate(
                    (_) => SongLocationsCompanion(
                      available: const Value(true),
                      location: Value(file.location),
                      relativePath: Value(file.relativePath),
                    ),
                  ),
                );
              }
            });
            await (db.update(
              db.libraryRoots,
            )..where((r) => r.location.equals(root))).write(
              LibraryRootsCompanion(
                accessible: const Value(true),
                status: const Value('扫描完成'),
                scannedAt: Value(DateTime.now().millisecondsSinceEpoch),
              ),
            );
          });
          await reload();
        } catch (e) {
          failures++;
          await (db.update(
            db.libraryRoots,
          )..where((r) => r.location.equals(root))).write(
            LibraryRootsCompanion(
              accessible: const Value(false),
              status: Value('不可访问，已保留原曲库：$e'),
            ),
          );
        }
      }
      result = _cancelled
          ? '扫描已取消；未完成目录的原曲库保持不变。'
          : '扫描结束：发现 $discovered 首，读取元数据 $metadataReads 首，失败目录 $failures 个。';
    } catch (e) {
      result = '扫描失败，已保留原曲库：$e';
    } finally {
      scanningRoot = null;
      try {
        await reload();
      } catch (e) {
        result = '曲库读取失败，扫描已停止：$e';
      }
      scanning = false;
      _setMessage(result, transient: true);
      _publish();
    }
  }

  Future<void> shutdown() async {
    _closed = true;
    _cancelled = true;
    _messageTimer?.cancel();
    cancelBaselines();
    await _scanTask;
    await _fileEditTask?.then<void>((_) {}, onError: (Object error) {});
    await _removeTask;
    await _restoreTask;
    await _syncTask?.then<void>((_) {}, onError: (Object error) {});
    await _relocationTask;
    await _baselineTask;
    await _filterWrites;
    await _folderVisibilityWrite;
    await scheduledBackup.close();
    await db.close();
    _playCountRevision.dispose();
    _hiddenHomeFolders.dispose();
    super.dispose();
  }
}
