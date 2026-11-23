import 'package:flutter/material.dart';

import 'filter_rule.dart';

class SongSortButton extends StatelessWidget {
  const SongSortButton({
    required this.order,
    required this.descending,
    required this.onChanged,
    this.includePlayCount = false,
    super.key,
  });

  final LibrarySort? order;
  final bool descending;
  final void Function(LibrarySort?, bool) onChanged;
  final bool includePlayCount;

  @override
  Widget build(BuildContext context) => LibrarySortButton<LibrarySort?>(
    label: '歌曲排序',
    order: order,
    descending: descending,
    onChanged: onChanged,
    options: [
      (LibrarySort.title, '歌名'),
      (LibrarySort.artist, '歌手'),
      (LibrarySort.modified, '修改时间'),
      if (includePlayCount) (null, '播放次数'),
    ],
    isCount: (order) => order == null,
  );
}

class LibrarySortButton<T> extends StatelessWidget {
  const LibrarySortButton({
    required this.label,
    required this.order,
    required this.descending,
    required this.onChanged,
    required this.options,
    required this.isCount,
    super.key,
  });

  final String label;
  final T order;
  final bool descending;
  final void Function(T, bool) onChanged;
  final List<(T, String)> options;
  final bool Function(T) isCount;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    icon: const Icon(Icons.sort),
    onPressed: () {
      var selected = order;
      var reverse = descending;
      showModalBottomSheet<void>(
        context: context,
        builder: (context) => SafeArea(
          child: StatefulBuilder(
            builder: (context, setState) {
              void change(T field, bool descending) {
                setState(() {
                  selected = field;
                  reverse = descending;
                });
                onChanged(field, descending);
              }

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(label),
                    ),
                    for (final option in options)
                      ListTile(
                        dense: true,
                        title: Text(option.$2),
                        selected: selected == option.$1,
                        trailing: selected == option.$1
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => change(option.$1, reverse),
                      ),
                    Wrap(
                      children: [
                        ChoiceChip(
                          label: Text(isCount(selected) ? '少到多' : '升序'),
                          selected: !reverse,
                          onSelected: (_) => change(selected, false),
                        ),
                        const SizedBox(width: 12),
                        ChoiceChip(
                          label: Text(isCount(selected) ? '多到少' : '降序'),
                          selected: reverse,
                          onSelected: (_) => change(selected, true),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
}
