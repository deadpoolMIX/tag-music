import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'cover_cache.dart';
import 'documents.dart' show ProbeTrack;
import 'playback_controller.dart';
import 'playback_status.dart' show playbackTitle;

void bindWindowsPlayback(PlaybackController playback) {
  const channel = MethodChannel('tag_music/tray');
  channel.setMethodCallHandler(
    (call) => switch (call.method) {
      'previous' => playback.previous(),
      'togglePlayback' => playback.togglePlayPause(),
      'next' => playback.next(),
      _ => throw MissingPluginException(call.method),
    },
  );

  ({String title, bool playing, bool previous, bool toggle, bool next})? last;
  (String, int?, int?)? coverKey;
  var coverRevision = 0;

  Future<void> send(String method, [Object? arguments]) async {
    try {
      await channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Playback can run in a Flutter host without the desktop runner.
    } on PlatformException {
      // A taskbar update should never interrupt playback.
    }
  }

  Future<void> loadArtwork(ProbeTrack track, int revision) async {
    try {
      final bytes = await playback.documents.cachedCover(
        track,
        targetSize: 256,
        priority: () => revision == coverRevision
            ? CoverPriority.artwork
            : CoverPriority.stale,
      );
      if (revision != coverRevision || bytes == null) return;
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final pixels = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (revision != coverRevision || pixels == null) return;
          await send('setTaskbarArtwork', [
            image.width,
            image.height,
            pixels.buffer.asUint8List(
              pixels.offsetInBytes,
              pixels.lengthInBytes,
            ),
          ]);
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } on Exception {
      // The Windows thumbnail can fall back to its normal window preview.
    }
  }

  void publish() {
    final track = playback.current;
    final state = (
      title: track == null ? '' : playbackTitle(playback),
      playing: playback.playing,
      previous: playback.canPrevious,
      toggle: track != null && !playback.changingTrack,
      next: playback.canNext,
    );
    if (state != last) {
      last = state;
      unawaited(
        send('setTaskbarPlayback', [
          state.title,
          state.playing,
          state.previous,
          state.toggle,
          state.next,
        ]),
      );
    }
    final key = track == null
        ? null
        : (track.location, track.size, track.modified);
    if (key == coverKey) return;
    coverKey = key;
    final revision = ++coverRevision;
    unawaited(send('setTaskbarArtwork'));
    if (track != null) unawaited(loadArtwork(track, revision));
  }

  playback.addListener(publish);
  publish();
}
