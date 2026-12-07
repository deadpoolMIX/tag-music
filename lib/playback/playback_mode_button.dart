import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils;

import 'playback_controller.dart';

const _modeOptions = {
  PlaybackMode.shuffle: (label: '随机播放', icon: Icons.shuffle),
  PlaybackMode.mixedShuffle: (label: '混合随机', icon: Icons.shuffle_on_outlined),
  PlaybackMode.sequential: (label: '顺序播放', icon: Icons.format_list_numbered),
  PlaybackMode.repeatOne: (label: '单曲循环', icon: Icons.repeat_one),
  PlaybackMode.repeatAll: (label: '列表循环', icon: Icons.repeat),
};

class PlaybackModeButton extends StatefulWidget {
  const PlaybackModeButton({required this.playback, super.key});

  final PlaybackController playback;

  @override
  State<PlaybackModeButton> createState() => _PlaybackModeButtonState();
}

class _PlaybackModeButtonState extends State<PlaybackModeButton> {
  static final _order = _modeOptions.keys.toList(growable: false);
  final _overlay = OverlayPortalController();
  final _menuKey = GlobalKey();
  PlaybackMode? _highlighted;
  int? _pointer;

  void _cycle() {
    final playback = widget.playback;
    final index = _order.indexOf(playback.queue.mode);
    playback.setMode(_order[(index + 1) % _order.length]);
  }

  PlaybackMode? _modeAt(Offset globalPosition) {
    if (!_overlay.isShowing) return null;
    final menu = _menuKey.currentContext?.findRenderObject();
    if (menu is! RenderBox || !menu.hasSize) return null;
    final localPosition = menu.globalToLocal(globalPosition);
    if (!(Offset.zero & menu.size).contains(localPosition)) return null;
    final index = (localPosition.dy / (menu.size.height / _order.length))
        .floor();
    return _order[index];
  }

  void _hide() {
    if (!_overlay.isShowing) return;
    _overlay.hide();
    if (_highlighted != null) setState(() => _highlighted = null);
  }

  Widget _menu(BuildContext context, OverlayChildLayoutInfo info) {
    final anchor = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rowHeight = math.max(
      40.0,
      MediaQuery.textScalerOf(context).scale(14) + 14,
    );
    final width = math.min(164.0, info.overlaySize.width);
    final bottomEdge = anchor.top.clamp(0.0, info.overlaySize.height);
    final height = math.min(rowHeight * _order.length, bottomEdge);
    return Stack(
      children: [
        Positioned(
          left: (anchor.center.dx - width / 2).clamp(
            0.0,
            info.overlaySize.width - width,
          ),
          bottom: info.overlaySize.height - bottomEdge,
          width: width,
          height: height,
          child: IgnorePointer(
            child: SizedBox.expand(
              key: _menuKey,
              child: Material(
                elevation: 5,
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final mode in _order)
                      Expanded(
                        child: ColoredBox(
                          color: mode == _highlighted
                              ? colors.secondaryContainer
                              : Colors.transparent,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(_modeOptions[mode]!.icon, size: 18),
                                Expanded(
                                  child: Text(
                                    _modeOptions[mode]!.label,
                                    style: theme.textTheme.bodyMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (mode == widget.playback.queue.mode)
                                  const Icon(Icons.check, size: 16),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final option = _modeOptions[widget.playback.queue.mode]!;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _overlay,
      overlayChildBuilder: _menu,
      child: Listener(
        onPointerDown: (event) {
          if (event.buttons == kPrimaryButton) _pointer ??= event.pointer;
        },
        onPointerUp: (event) {
          if (_pointer == event.pointer) _pointer = null;
        },
        onPointerCancel: (event) {
          if (_pointer != event.pointer) return;
          _pointer = null;
          _hide();
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          onLongPressStart: (_) {
            Tooltip.dismissAllToolTips();
            _overlay.show();
          },
          onLongPressMoveUpdate: (details) {
            final mode = _modeAt(details.globalPosition);
            if (mode != _highlighted) setState(() => _highlighted = mode);
          },
          onLongPressEnd: (details) {
            final mode = _modeAt(details.globalPosition);
            _hide();
            if (mode != null) widget.playback.setMode(mode);
          },
          child: Tooltip(
            message: option.label,
            triggerMode: TooltipTriggerMode.manual,
            child: IconButton(
              key: const ValueKey('playback-mode'),
              icon: Icon(option.icon),
              onPressed: _cycle,
            ),
          ),
        ),
      ),
    );
  }
}
