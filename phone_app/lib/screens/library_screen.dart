// Library: search the PC catalog (title, English title, pinyin, composer), open sheets
// and lyrics that sync_phone.bat copied to the phone. Shows songs waiting for the PC.
//   tap          -> the song in the in-app viewer (all its files, one after another)
//   swipe right  -> star / unstar (favorites.json; "Starred" filter)
//   swipe left   -> delete (with Undo): hidden here, deleted on the PC at the next sync
//                   (catalog entry removed, files moved to deleted\ - see library_marks.dart)
import 'package:material_ui/material_ui.dart';

import '../library_marks.dart';
import '../search.dart';
import '../setlists.dart';
import '../share.dart';
import '../storage.dart';
import 'lists_screen.dart';
import 'setlist_viewer.dart';
import 'swipe_tile.dart';
import 'theme_button.dart';
import 'viewers.dart';

/// Sub folder of a library path ("classic/Organ/x.pdf" -> "Organ"), '' if none.
String subFolderOf(String file) {
  final parts = file.split('/');
  return parts.length >= 3 ? parts[1] : '';
}

class LibraryScreen extends StatefulWidget {
  /// pickMode: opened from a list's "Add songs"; tap ticks songs, pops with the selection.
  final bool pickMode;
  const LibraryScreen({super.key, this.pickMode = false});

  @override
  State<LibraryScreen> createState() => LibraryScreenState();
}

class LibraryScreenState extends State<LibraryScreen> {
  Catalog _catalog = Catalog.empty();
  List<OutboxSong> _outbox = [];
  String _q = '';
  String _folder = '';
  String _sub = ''; // sub folder inside _folder
  bool _starred = false;
  LibraryMarks _marks = LibraryMarks({}, []);
  final List<CatalogSong> _selected = []; // in tap order
  bool get _selecting => widget.pickMode || _selected.isNotEmpty;

  void _toggle(CatalogSong s) => setState(
    () => _selected.contains(s) ? _selected.remove(s) : _selected.add(s),
  );

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final c = await loadCatalog();
    final o = await listOutbox();
    final m = await LibraryMarks.load();
    if (mounted) {
      setState(() {
        _catalog = c;
        _outbox = o;
        _marks = m;
      });
    }
  }

  // Keyword search (lib/search.dart): every word must appear, any order; numbers match whole.
  final _searchText = Expando<SearchText>();
  bool _match(CatalogSong s, List<String> words) {
    if (_marks.isDeleted(s)) return false;
    if (_starred && !_marks.isFavorite(s)) return false;
    if (_folder.isNotEmpty && s.folder != _folder) return false;
    if (_sub.isNotEmpty && !s.files.any((f) => subFolderOf(f) == _sub)) return false;
    if (words.isEmpty) return true;
    final t = _searchText[s] ??= SearchText([
      s.title,
      s.pinyin,
      s.fields['Composer'] ?? '',
      s.fields['Words / Music'] ?? '',
      ...s.files,
    ]);
    return t.matches(words);
  }

  @override
  Widget build(BuildContext context) {
    final words = queryWords(_q);
    final matches = _catalog.songs.where((s) => _match(s, words)).toList();
    // starred songs first, each group in catalog order
    final songs = [
      ...matches.where(_marks.isFavorite),
      ...matches.where((s) => !_marks.isFavorite(s)),
    ];
    final folders = {
      for (final s in _catalog.songs)
        if (s.folder.isNotEmpty) s.folder,
    }.toList()..sort();
    final subs = {
      for (final s in _catalog.songs)
        if (s.folder == _folder)
          for (final f in s.files)
            if (subFolderOf(f).isNotEmpty) subFolderOf(f),
    }.toList()..sort();
    final deleted = [for (final d in _marks.deletes) d];
    final AppBar appBar;
    if (widget.pickMode) {
      appBar = AppBar(
        title: Text(
          _selected.isEmpty
              ? 'Tap songs to add'
              : '${_selected.length} selected',
        ),
        actions: [
          FilledButton(
            onPressed: _selected.isEmpty
                ? null
                : () => Navigator.pop(context, List.of(_selected)),
            child: const Text('Add'),
          ),
          const SizedBox(width: 8),
        ],
      );
    } else if (_selecting) {
      appBar = AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(_selected.clear),
        ),
        title: Text('${_selected.length} selected'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.share),
            label: const Text('Send'),
            onPressed: () =>
                shareFiles(context, [for (final s in _selected) ...s.files]),
          ),
          TextButton.icon(
            icon: const Icon(Icons.playlist_add),
            label: const Text('Add to list'),
            onPressed: () async {
              await addSongsToList(context, List.of(_selected));
              if (mounted) setState(_selected.clear);
            },
          ),
          const SizedBox(width: 8),
        ],
      );
    } else {
      appBar = AppBar(
        title: const Text('Library'),
        actions: [
          const ThemeModeButton(),
          IconButton(onPressed: reload, icon: const Icon(Icons.refresh)),
        ],
      );
    }
    return PopScope(
      canPop: widget.pickMode || _selected.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selected.clear);
      },
      child: Scaffold(
        appBar: appBar,
        body: RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search: 聖言, Verbum, shengyan, 綠 58...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _q = v.trim()),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: FilterChip(
                        avatar: Icon(_starred ? Icons.star : Icons.star_border, size: 18),
                        label: const Text('Starred'),
                        selected: _starred,
                        showCheckmark: false,
                        onSelected: (v) => setState(() => _starred = v),
                      ),
                    ),
                    for (final f in ['', ...folders])
                      Padding(
                        padding: const EdgeInsets.all(4),
                        child: ChoiceChip(
                          label: Text(f.isEmpty ? 'All' : f),
                          selected: _folder == f,
                          onSelected: (_) => setState(() {
                            _folder = f;
                            _sub = '';
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              if (subs.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(left: 4, right: 4),
                        child: Icon(Icons.subdirectory_arrow_right, size: 18),
                      ),
                      for (final f in ['', ...subs])
                        Padding(
                          padding: const EdgeInsets.all(4),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(f.isEmpty ? 'All $_folder' : f),
                            selected: _sub == f,
                            onSelected: (_) => setState(() => _sub = f),
                          ),
                        ),
                    ],
                  ),
                ),
              if ((_outbox.isNotEmpty || deleted.isNotEmpty) && !widget.pickMode) ...[
                const ListTile(
                  title: Text(
                    'Waiting for the PC',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text('Plug in the phone and run sync_phone.bat'),
                ),
                for (final o in _outbox)
                  ListTile(
                    leading: const Icon(Icons.upload_file),
                    title: Text(o.title.isEmpty ? o.id : o.title),
                    subtitle: Text('${o.pages} page(s)'),
                  ),
                for (final d in deleted)
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: Text('${d['title']}'),
                    subtitle: const Text('To delete on the PC'),
                    trailing: TextButton(
                      onPressed: () => _undoDelete('${d['n']}', '${d['title']}'),
                      child: const Text('Undo'),
                    ),
                  ),
                const Divider(),
              ],
              if (_catalog.songs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'No catalog yet.\n\nConnect the phone with USB and run sync_phone.bat on the PC '
                    'to copy the catalog and sheets here.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    '${songs.length} of ${_catalog.songs.length} songs'
                    '${_catalog.generated.isEmpty ? '' : ' · synced ${_catalog.generated.replaceFirst('T', ' ')}'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (_catalog.songs.isNotEmpty && !_selecting)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                  child: Text(
                    'Tap to view · long-press to select · swipe right to star, left to delete.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              for (final s in songs) _songTile(s),
            ],
          ),
        ),
      ),
    );
  }

  Widget _songTile(CatalogSong s) {
    final lyricsFile = s.lyrics.isEmpty ? null : libraryFile(s.lyrics);
    final subtitle = Text(
      [s.folder, if (s.files.length > 1) '${s.files.length} files'].join(' · '),
    );
    if (_selecting) {
      final i = _selected.indexOf(s);
      return ListTile(
        enabled: s.files.isNotEmpty,
        leading: i < 0
            ? const Icon(Icons.radio_button_unchecked)
            : CircleAvatar(
                radius: 13,
                child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
              ),
        title: Text(s.title),
        subtitle: subtitle,
        selected: i >= 0,
        onTap: () => _toggle(s),
      );
    }
    final star = _marks.isFavorite(s);
    final tile = ListTile(
      leading: star ? const Icon(Icons.star, color: Color(0xFFF9A825)) : null,
      title: Text(s.title),
      subtitle: subtitle,
      onTap: s.files.isEmpty ? null : () => _view(s),
      onLongPress: s.files.isEmpty ? null : () => _toggle(s),
      trailing: lyricsFile == null
          ? null
          : IconButton(
              tooltip: 'Lyrics',
              icon: const Icon(Icons.lyrics_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      LyricsScreen(title: s.title, file: lyricsFile),
                ),
              ),
            ),
    );
    return SwipeTile(
      key: ValueKey('song-${s.n}-${s.title}'),
      rightBackground: Container(
        color: const Color(0xFFF9A825),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        child: Icon(star ? Icons.star_border : Icons.star, color: Colors.white),
      ),
      leftBackground: Container(
        color: Colors.red.shade400,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirm: (dir) async {
        if (dir == SwipeDir.right) {
          await _marks.toggleFavorite(s);
          if (mounted) setState(() {});
          return false; // starring keeps the song in place
        }
        return confirmDelete(
          context,
          'Delete "${s.title}"?',
          'It disappears from the tablet now. At the next sync the PC removes it from '
              'catalog.md and moves its files to the deleted folder.',
        );
      },
      onSwiped: (_) => _delete(s),
      child: tile,
    );
  }

  Future<void> _delete(CatalogSong s) async {
    await _marks.requestDelete(s);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted "${s.title}". It is removed from the PC at the next sync.'),
        action: SnackBarAction(label: 'Undo', onPressed: () => _undoDelete(s.n, s.title)),
      ));
  }

  Future<void> _undoDelete(String n, String title) async {
    await _marks.undoDelete(n, title);
    if (mounted) setState(() {});
  }

  /// The song in the in-app viewer, like a one-song list (every file of the song).
  void _view(CatalogSong s) {
    final list = SetList('library', s.title, [
      for (final f in s.files)
        SetItem(f, s.files.length > 1 ? '${s.title} (${f.split('/').last})' : s.title),
    ]);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SetlistViewer(adhoc: list)));
  }
}
