// Lists tab: song lists made from the Library, opened in the in-app viewer.
// Swipe a list right -> star (starred lists on top), left -> delete (with Undo).
import 'package:material_ui/material_ui.dart';

import '../search.dart';
import '../setlists.dart';
import '../share.dart';
import '../storage.dart';
import 'library_screen.dart';
import 'setlist_viewer.dart';
import 'swipe_tile.dart';
import 'theme_button.dart';
import 'viewers.dart';

class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key});

  @override
  State<ListsScreen> createState() => ListsScreenState();
}

class ListsScreenState extends State<ListsScreen> {
  List<SetList> _lists = [];
  String _q = '';

  /// Songs of [l] that match (empty if only the list name matched), or null if nothing matches.
  List<SetItem>? _hits(SetList l, List<String> words) {
    if (words.isEmpty || SearchText([l.name]).matches(words)) return const [];
    final songs = [
      for (final it in l.items)
        if (SearchText([it.title, it.file]).matches(words)) it,
    ];
    return songs.isEmpty ? null : songs;
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final l = await loadLists();
    if (mounted) setState(() => _lists = l);
  }

  Future<void> _new() async {
    final name = await askName(context, 'New list', '');
    if (name == null) return;
    final l = SetList.create(name);
    _lists.add(l);
    await saveLists(_lists);
    setState(() {});
    if (mounted) await _openDetail(l);
  }

  Future<void> _openDetail(SetList l) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => ListDetailScreen(listId: l.id)));
    await reload();
  }

  Future<void> _rename(SetList l) async {
    final name = await askName(context, 'Rename list', l.name);
    if (name == null) return;
    l.name = name;
    await saveLists(_lists);
    setState(() {});
  }

  Future<void> _delete(SetList l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete "${l.name}"?'),
        content: const Text('Only the list is deleted, not the sheets.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _lists.remove(l);
    await saveLists(_lists);
    setState(() {});
  }

  Future<void> _toggleStar(SetList l) async {
    l.starred = !l.starred;
    await saveLists(_lists);
    if (mounted) setState(() {});
  }

  /// Swipe left: delete at once, with Undo (the sheets are never touched).
  Future<void> _swipeDelete(SetList l) async {
    final i = _lists.indexOf(l);
    _lists.removeAt(i);
    await saveLists(_lists);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Deleted list "${l.name}"'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              _lists.insert(i.clamp(0, _lists.length), l);
              await saveLists(_lists);
              if (mounted) setState(() {});
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lists'),
        actions: const [ThemeModeButton()],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _new,
        icon: const Icon(Icons.playlist_add),
        label: const Text('New list'),
      ),
      body: _lists.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No lists yet.\n\nTap "New list", or long-press songs in the Library to select them '
                  'and add them to a list.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText:
                          'Search lists or songs in them: Advent, 牧童歌, 綠 58...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _q = v.trim()),
                  ),
                ),
                for (final l in [
                  ..._lists.where((l) => l.starred),
                  ..._lists.where((l) => !l.starred),
                ])
                  if (_hits(l, queryWords(_q)) case final hits?)
                    SwipeTile(
                      key: ObjectKey(l),
                      rightBackground: Container(
                        color: const Color(0xFFF9A825),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 24),
                        child: Icon(
                          l.starred ? Icons.star_border : Icons.star,
                          color: Colors.white,
                        ),
                      ),
                      leftBackground: Container(
                        color: Colors.red.shade400,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        child: const Icon(
                          Icons.delete_outline,
                          color: Colors.white,
                        ),
                      ),
                      confirm: (dir) async {
                        if (dir == SwipeDir.right) {
                          await _toggleStar(l);
                          return false;
                        }
                        return confirmDelete(
                          context,
                          'Delete list "${l.name}"?',
                          'Only the list is deleted, not the sheets.',
                        );
                      },
                      onSwiped: (_) => _swipeDelete(l),
                      child: ListTile(
                        leading: l.starred
                            ? const Icon(Icons.star, color: Color(0xFFF9A825))
                            : const Icon(Icons.queue_music),
                        title: Text(l.name),
                        subtitle: Text(
                          hits.isEmpty
                              ? '${l.items.length} song(s)'
                              : '${l.items.length} song(s) · contains ${hits.take(2).map((h) => h.title).join(', ')}'
                                    '${hits.length > 2 ? ' +${hits.length - 2}' : ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _openDetail(l),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'View',
                              icon: const Icon(Icons.play_circle_outline),
                              onPressed: l.items.isEmpty
                                  ? null
                                  : () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              SetlistViewer(listId: l.id),
                                        ),
                                      );
                                      await reload();
                                    },
                            ),
                            PopupMenuButton<String>(
                              onSelected: (v) => switch (v) {
                                'share' => shareListAsOnePdf(context, l),
                                'rename' => _rename(l),
                                _ => _delete(l),
                              },
                              itemBuilder: (_) => [
                                if (l.items.isNotEmpty)
                                  const PopupMenuItem(
                                    value: 'share',
                                    child: Text('Send as one PDF'),
                                  ),
                                const PopupMenuItem(
                                  value: 'rename',
                                  child: Text('Rename'),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
    );
  }
}

/// One list: reorder (drag handle), remove (swipe), add songs, view.
class ListDetailScreen extends StatefulWidget {
  final String listId;
  const ListDetailScreen({super.key, required this.listId});

  @override
  State<ListDetailScreen> createState() => _ListDetailScreenState();
}

class _ListDetailScreenState extends State<ListDetailScreen> {
  List<SetList> _all = [];
  SetList? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await loadLists();
    if (!mounted) return;
    setState(() {
      _all = all;
      _list = all.where((l) => l.id == widget.listId).firstOrNull;
    });
  }

  Future<void> _save() async {
    await saveLists(_all);
    if (mounted) setState(() {});
  }

  Future<void> _view(int start) async {
    final l = _list!;
    if (l.items.isEmpty) return;
    await _save(); // the viewer reads lists.json
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SetlistViewer(listId: l.id, startItem: start),
      ),
    );
    await _load(); // pick up drawings made in the viewer
  }

  Future<void> _addSongs() async {
    final picked = await Navigator.of(context).push<List<CatalogSong>>(
      MaterialPageRoute(builder: (_) => const LibraryScreen(pickMode: true)),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final items = await chooseFiles(context, picked);
    if (items == null || items.isEmpty) return;
    _list!.items.addAll(items);
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    if (l == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Rename',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final name = await askName(context, 'Rename list', l.name);
              if (name == null) return;
              l.name = name;
              await _save();
            },
          ),
          IconButton(
            tooltip: 'Send as one PDF',
            icon: const Icon(Icons.share),
            onPressed: l.items.isEmpty
                ? null
                : () => shareListAsOnePdf(context, l),
          ),
          IconButton(
            tooltip: 'View',
            icon: const Icon(Icons.play_arrow),
            onPressed: l.items.isEmpty ? null : () => _view(0),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addSongs,
        icon: const Icon(Icons.add),
        label: const Text('Add songs'),
      ),
      body: l.items.isEmpty
          ? const Center(child: Text('Empty list. Tap "Add songs".'))
          : ReorderableListView(
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 88),
              onReorderItem: (from, to) {
                final it = l.items.removeAt(from);
                l.items.insert(to, it);
                _save();
              },
              children: [
                for (var i = 0; i < l.items.length; i++)
                  SwipeTile(
                    key: ObjectKey(l.items[i]),
                    confirm: (_) => confirmDelete(
                      context,
                      'Remove "${l.items[i].title}"?',
                      'It is removed from this list only (drawings on it too). The sheet stays in the Library.',
                    ),
                    leftBackground: Container(
                      color: Colors.red.shade400,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 24),
                      child: const Icon(
                        Icons.delete_outline,
                        color: Colors.white,
                      ),
                    ),
                    onSwiped: (_) {
                      final removed = l.items.removeAt(i);
                      _save();
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text('Removed "${removed.title}"'),
                            action: SnackBarAction(
                              label: 'Undo',
                              onPressed: () {
                                l.items.insert(
                                  i.clamp(0, l.items.length),
                                  removed,
                                );
                                _save();
                              },
                            ),
                          ),
                        );
                    },
                    child: ListTile(
                      leading: CircleAvatar(child: Text('${i + 1}')),
                      title: Text(l.items[i].title),
                      subtitle: Text(
                        [
                          l.items[i].fileName,
                          if (l.items[i].hasInk) 'with drawings',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _view(i),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

Future<String?> askName(
  BuildContext context,
  String title,
  String initial,
) async {
  final ctl = TextEditingController(text: initial);
  final name = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctl,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'e.g. Misa Minggu 7 Des'),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, ctl.text),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  final t = name?.trim() ?? '';
  return t.isEmpty ? null : t;
}

/// Songs -> list items. A song with several PDFs asks which one(s) to use
/// (the first is ticked by default).
Future<List<SetItem>?> chooseFiles(
  BuildContext context,
  List<CatalogSong> songs,
) async {
  final multi = songs.where((s) => s.files.length > 1).toList();
  final chosen = <CatalogSong, Set<String>>{
    for (final s in songs) s: s.files.isEmpty ? <String>{} : {s.files.first},
  };
  if (multi.isNotEmpty) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          title: const Text('Which sheet?'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final s in multi) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      s.title,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  for (final f in s.files)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: chosen[s]!.contains(f),
                      title: Text(f.split('/').last),
                      onChanged: (v) => setSt(
                        () => v == true
                            ? chosen[s]!.add(f)
                            : chosen[s]!.remove(f),
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return null;
  }
  return [
    for (final s in songs)
      for (final f in s.files.where(chosen[s]!.contains)) SetItem(f, s.title),
  ];
}

/// Library selection -> pick a list (or make a new one) and append.
/// Library: add [songs] (asks which file when a song has several). Viewer: add [items] as they
/// are, into [lists] (the viewer's loaded lists, so its own later saves keep the addition);
/// the list [exclude] (the one being viewed) is not offered.
Future<void> addSongsToList(
  BuildContext context,
  List<CatalogSong> songs, {
  List<SetItem>? items,
  List<SetList>? lists,
  String exclude = '',
}) async {
  final all = lists ?? await loadLists();
  final count = items?.length ?? songs.length;
  if (!context.mounted) return;
  final pick = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              'Add $count song(s) to...',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('New list'),
            onTap: () => Navigator.pop(c, ''),
          ),
          // starred lists first, like the Lists tab
          for (final l in [...all.where((l) => l.starred), ...all.where((l) => !l.starred)])
            if (l.id != exclude)
            ListTile(
              leading: l.starred ? const Icon(Icons.star, color: Color(0xFFF9A825)) : const Icon(Icons.queue_music),
              title: Text(l.name),
              subtitle: Text('${l.items.length} song(s)'),
              onTap: () => Navigator.pop(c, l.id),
            ),
        ],
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  SetList target;
  if (pick.isEmpty) {
    final name = await askName(context, 'New list', '');
    if (name == null) return;
    target = SetList.create(name);
    all.add(target);
  } else {
    target = all.firstWhere((l) => l.id == pick);
  }
  if (!context.mounted) return;
  final chosen = items ?? await chooseFiles(context, songs);
  if (chosen == null || chosen.isEmpty) return;
  target.items.addAll(chosen);
  await saveLists(all);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added ${chosen.length} to "${target.name}"')),
    );
  }
}
