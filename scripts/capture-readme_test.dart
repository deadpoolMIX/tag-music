import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:tag_music/app.dart';
import 'package:tag_music/core/settings.dart';
import 'package:tag_music/library/database.dart' show LibraryDatabase;
import 'package:tag_music/library/filter_rule.dart';
import 'package:tag_music/library/library_controller.dart';
import 'package:tag_music/playback/cover_cache.dart';
import 'package:tag_music/playback/documents.dart';
import 'package:tag_music/playback/lyrics.dart';
import 'package:tag_music/playback/playback_controller.dart';
import 'package:tag_music/playback/sleep_countdown.dart';

import '../test/audio_handler_test.dart' show HandlerController;
import '../test/library_test.dart' show FakeDocuments, entry;
import '../test/settings_test.dart' show MemorySettings;

const _tracks = [
  ('风经过海岸', '南岸信号', '潮汐备忘录', 238, 0),
  ('等一场小雨', '纸灯计划', '窗边练习', 204, 1),
  ('夜航中途', '低空电台', '夜行手册', 272, 2),
  ('凌晨四点的窗', '低空电台', '夜行手册', 256, 2),
  ('潮汐线', '南岸信号', '潮汐备忘录', 216, 0),
  ('蓝色信箱', '纸灯计划', '窗边练习', 195, 1),
  ('背风处', '南岸信号', '潮汐备忘录', 224, 0),
  ('林间小路', '松间客', '缓慢行走', 188, 3),
  ('雾里的灯塔', '松间客', '缓慢行走', 225, 3),
  ('玻璃公路', '低空电台', '夜行手册', 237, 2),
  ('晨光来信', '纸灯计划', '窗边练习', 199, 1),
  ('听见山谷', '松间客', '缓慢行走', 248, 3),
];

TrackMetadata _metadata(int index) {
  final (title, artist, album, seconds, _) = _tracks[index];
  return TrackMetadata(
    title: title,
    artist: artist,
    album: album,
    duration: Duration(seconds: seconds),
  );
}

class _DemoDocuments extends FakeDocuments {
  _DemoDocuments(this.covers) {
    files['demo-music'] = [
      for (final (index, track) in _tracks.indexed)
        entry(track.$1, location: '/demo/$index'),
    ];
  }

  final List<Uint8List> covers;

  int _index(ProbeTrack track) => int.parse(track.location.split('/').last);

  @override
  Future<TrackMetadata> metadata(ProbeTrack track) async =>
      _metadata(_index(track));

  @override
  Future<Uint8List?> cachedCover(
    ProbeTrack track, {
    int targetSize = CoverCache.thumbnailSize,
    CoverPriority Function()? priority,
  }) async => covers[_tracks[_index(track)].$5];
}

class _DemoPlayback extends HandlerController {
  _DemoPlayback(this.documents, LibraryController library) {
    final demos = library.tracks.toList();
    final selected = demos.indexWhere((row) => row.song.title == _tracks[0].$1);
    queue.replace([
      for (final row in demos) QueueSong(track: row.probe, songId: row.song.id),
    ], selected);
    current = queue.current!.song.track;
    metadata = _metadata(0);
    emit(
      PlayerState(
        playlist: Playlist([Media('demo://track')]),
        playing: true,
        position: const Duration(seconds: 78),
        duration: metadata!.duration!,
      ),
    );
  }

  @override
  final _DemoDocuments documents;
  @override
  final lyrics = LyricsTimeline()
    ..value = const Lyrics([
      LyricLine(10000, ['窗外浮起一片浅蓝']),
      LyricLine(35000, ['回声沿着旧码头折返']),
      LyricLine(72000, ['风经过海岸，把灯火吹远']),
      LyricLine(95000, ['我把明天写在潮汐背面']),
      LyricLine(130000, ['天亮时再把这封信拆开']),
    ]);
  @override
  late final sleep = SleepCountdown(
    clock: () => Duration.zero,
    schedule: scheduleSleepWakeup,
    onWake: (_) {},
  );
  @override
  String? get currentSongId => queue.current?.song.songId;
  @override
  bool get canSeek => true;
  @override
  bool get canNext => true;
  @override
  bool get canPrevious => true;
  @override
  bool get playbackFailed => false;
  @override
  bool get simpleLayout => false;
  @override
  String? get playerFeedback => null;
  @override
  String? get metadataWarning => null;
  @override
  double get volume => 72;

  @override
  void dispose() {
    sleep.dispose();
    lyrics.dispose();
    super.dispose();
  }
}

Future<Uint8List> _albumCover(int index) async {
  const palettes = [
    [Color(0xFF12294B), Color(0xFF428D9B), Color(0xFFFFC284)],
    [Color(0xFF3C2344), Color(0xFF995377), Color(0xFFFFC8AD)],
    [Color(0xFF242344), Color(0xFF61488C), Color(0xFFF4A1A6)],
    [Color(0xFF1B3734), Color(0xFF729779), Color(0xFFECE2A9)],
  ];
  final [base, mid, highlight] = palettes[index];
  const side = 480;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final bounds = Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble());
  canvas.drawRect(
    bounds,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, bounds.bottomRight, [
        base,
        mid,
      ]),
  );
  canvas.drawCircle(
    Offset(300 - index * 28, 188),
    77,
    Paint()..color = highlight,
  );
  final random = math.Random(45 + index);
  for (var band = 0; band < 9; band++) {
    final y = 255.0 + band * 27;
    final phase = random.nextDouble() * math.pi * 2;
    final curve = Path()..moveTo(0, y);
    for (var x = 0; x <= side; x += 4) {
      curve.lineTo(
        x.toDouble(),
        y + math.sin(x / 87 + phase) * (12 + band * 2),
      );
    }
    curve.lineTo(side.toDouble(), side.toDouble());
    curve.lineTo(0, side.toDouble());
    curve.close();
    canvas.drawPath(curve, Paint()..color = Color.lerp(mid, base, band / 9)!);
  }
  final stars = Paint()..color = Colors.white.withAlpha(56);
  for (var i = 0; i < 1900; i++) {
    canvas.drawCircle(
      Offset(random.nextDouble() * side, random.nextDouble() * side),
      random.nextDouble() * .85,
      stars,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(side, side);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return png!.buffer.asUint8List();
}

Future<void> _decodeCover(Uint8List cover) async {
  final ready = Completer<void>();
  final stream = MemoryImage(cover).resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((image, _) {
    image.dispose();
    ready.complete();
  }, onError: ready.completeError);
  stream.addListener(listener);
  try {
    await ready.future;
  } finally {
    stream.removeListener(listener);
  }
}

void main() {
  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('capture README views', (tester) async {
      const fontPath = String.fromEnvironment('TAG_MUSIC_CAPTURE_FONT');
      const iconsPath = String.fromEnvironment('TAG_MUSIC_CAPTURE_ICONS');
      if (fontPath.isEmpty || iconsPath.isEmpty) {
        throw StateError(
          'Set TAG_MUSIC_CAPTURE_FONT and TAG_MUSIC_CAPTURE_ICONS.',
        );
      }
      final output = Directory('docs/screenshots');
      final boundary = GlobalKey();
      final desktop = platform == TargetPlatform.windows;
      final logicalSize = desktop
          ? const Size(1260, 740)
          : const Size(400, 780);
      tester.view.physicalSize = logicalSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final demo = await tester.runAsync(() async {
        output.createSync(recursive: true);
        final font = Future.value(
          ByteData.sublistView(File(fontPath).readAsBytesSync()),
        );
        await Future.wait([
          (FontLoader('Microsoft YaHei')..addFont(font)).load(),
          (FontLoader('Roboto')..addFont(font)).load(),
          (FontLoader('MaterialIcons')..addFont(
                Future.value(
                  ByteData.sublistView(File(iconsPath).readAsBytesSync()),
                ),
              ))
              .load(),
        ]);
        final documents = _DemoDocuments([
          for (var i = 0; i < 4; i++) await _albumCover(i),
        ]);
        await Future.wait(documents.covers.map(_decodeCover));
        final library = LibraryController(
          LibraryDatabase(NativeDatabase.memory()),
          documents,
        );
        await library.initialize();
        await library.scan();
        final groups = {
          '夜间': [0, 2, 3, 4, 6, 9],
          '轻音乐': [0, 1, 4, 5, 7, 10, 11],
          '通勤': [1, 2, 5, 7, 8, 10],
          '现场版': [3, 8, 9],
        };
        for (final group in groups.entries) {
          await library.createTag(group.key);
          final tag = library.tags.singleWhere((tag) => tag.name == group.key);
          final titles = group.value.map((index) => _tracks[index].$1).toSet();
          await library.changeSongTags(
            tag.id,
            library.tracks
                .where((row) => titles.contains(row.song.title))
                .map((row) => row.song.id),
            add: true,
          );
        }
        String tag(String name) =>
            library.tags.singleWhere((tag) => tag.name == name).id;
        final rule = FilterRule(
          allTagIds: [tag('夜间'), tag('轻音乐')],
          anyTagIds: [tag('通勤')],
          excludedTagIds: [tag('现场版')],
        );
        await library.updateFilter(rule: rule);
        await library.createSmartPlaylist(
          '夜间电台',
          FilterPreferences(rule: rule),
        );
        return (library, _DemoPlayback(documents, library));
      });
      final (library, playback) = demo!;
      try {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ProviderScope(
              overrides: [
                settingsStoreProvider.overrideWithValue(MemorySettings()),
                initialThemeProvider.overrideWithValue(
                  desktop ? ThemeMode.light : ThemeMode.dark,
                ),
                libraryProvider.overrideWithValue(library),
                playbackProvider.overrideWithValue(playback),
              ],
              child: const TagMusicApp(),
            ),
          ),
        );
        Future<void> save(String filename, {double scale = 1}) async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull);
          final layer =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await layer.toImage(pixelRatio: scale);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('${output.path}/$filename.png')
                .writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }

        await tester.pumpAndSettle();
        if (desktop) {
          await tester.runAsync(
            () => precacheImage(
              const AssetImage('assets/windows_app_icon.png'),
              tester.element(find.byType(TagMusicApp)),
            ),
          );
          await save('windows-library');
          await tester.tap(find.text('筛选').first);
          await save('windows-filter');
        } else {
          await tester.tap(find.byTooltip('打开完整播放器'));
          await save('android-player', scale: 1.5);
          await tester.dragFrom(const Offset(340, 430), const Offset(-235, 0));
          await tester.pumpAndSettle();
          await save('android-lyrics', scale: 1.5);
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        playback.dispose();
        await tester.runAsync(library.shutdown);
      }
    }, variant: TargetPlatformVariant.only(platform));
  }
}
