import 'package:flutter/material.dart';

import '../core/desktop_navigation.dart';
import '../core/fast_scrollbar.dart';
import '../playback/playback_controller.dart';
import 'library_controller.dart';
import 'library_header.dart';
import 'song_list.dart';

class FoldersPage extends StatefulWidget {
  const FoldersPage({
    required this.library,
    required this.playback,
    this.menuButton,
    super.key,
  });

  final LibraryController library;
  final PlaybackController playback;
  final Widget? menuButton;

  @override
  State<FoldersPage> createState() => _FoldersPageState();
}

class _FoldersPageState extends State<FoldersPage> {
  final _scroll = ScrollController();
  final _names = <String, Future<String>>{};
  (String, String)? _opened;

  void _showFolder((String, String)? folder) {
    void show((String, String)? value) {
      if (mounted) setState(() => _opened = value);
    }

    final history = DesktopNavigation.maybeOf(context);
    if (history == null) {
      show(folder);
    } else {
      history.visit(
        context,
        this,
        _opened,
        folder,
        show,
        returning: folder == null,
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.library,
      widget.library.homeFolderVisibilityChanges,
    ]),
    builder: (context, _) {
      final library = widget.library;
      final roots = library.roots;
      if (_opened case (final location, final name)) {
        final rows = library.folderTracks(location);
        void goBack() => _showFolder(null);
        return SongList(
          key: ValueKey(location),
          library: library,
          playback: widget.playback,
          source: rows,
          rows: rows,
          scope: 'folder',
          emptyText: '此文件夹没有可播放的歌曲',
          onBack: DesktopNavigation.maybeOf(context) == null ? goBack : null,
          header: SongGroupHeader(
            name: name,
            tracks: rows,
            playback: widget.playback,
            backButton: BackButton(onPressed: goBack),
          ),
        );
      }

      return Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: LibraryHeader(
              menuButton: widget.menuButton,
              heading: Text(
                '文件夹',
                key: const ValueKey('folders-heading'),
                style: Theme.of(context).textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            child: roots.isEmpty
                ? const Center(child: Text('尚未添加音乐文件夹'))
                : FastScrollbar(
                    controller: _scroll,
                    child: ListView.builder(
                      key: const PageStorageKey('folders-overview'),
                      controller: _scroll,
                      padding: EdgeInsets.only(
                        right: FastScrollbar.gutter(context),
                      ),
                      itemCount: roots.length,
                      itemBuilder: (context, index) {
                        final root = roots[index];
                        final location = root.location;
                        return FutureBuilder(
                          key: ValueKey(location),
                          future: root.requiresReselection
                              ? null
                              : _names.putIfAbsent(
                                  location,
                                  () =>
                                      library.documents.directoryName(location),
                                ),
                          builder: (context, snapshot) {
                            final name = snapshot.data ?? location;
                            final hidden = library.isFolderHiddenOnHome(
                              location,
                            );
                            return ListTile(
                              leading: const Icon(Icons.folder_outlined),
                              title: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                root.accessible && !root.requiresReselection
                                    ? '${library.folderSongCount(location)} 首'
                                    : root.status,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: hidden
                                        ? '在歌曲页显示此文件夹'
                                        : '从歌曲页隐藏此文件夹',
                                    isSelected: hidden,
                                    icon: const Icon(Icons.visibility_outlined),
                                    selectedIcon: const Icon(
                                      Icons.visibility_off_outlined,
                                    ),
                                    onPressed: () async {
                                      final saved = await library
                                          .toggleFolderOnHome(location);
                                      if (!saved && context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text('未能保存文件夹显示状态，请重试。'),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                  const Icon(Icons.chevron_right),
                                ],
                              ),
                              onTap: () => _showFolder((location, name)),
                            );
                          },
                        );
                      },
                    ),
                  ),
          ),
        ],
      );
    },
  );
}
