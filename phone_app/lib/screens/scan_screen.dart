// Scan + review: like the PC review window. Pages are grouped into songs automatically;
// drag a page (handle on the right) to move it, tap a song to edit it, tick songs to save.
// Pages come from the camera scanner, Photos, or a PDF (e.g. received on WhatsApp; each PDF
// page becomes a picture). Page menu: rotate / crop the picture, copy the page (a booklet
// page: copy, crop one copy to the left half and the other to the right half).
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../grouping.dart';
import '../models.dart';
import '../ocr.dart';
import '../storage.dart';
import 'crop_editor.dart';
import 'theme_button.dart';
import 'song_editor.dart';
import 'viewers.dart';

String newId() => const Uuid().v4().replaceAll('-', '');

sealed class _Row {}

class _Header extends _Row {
  final SongDraft song;
  _Header(this.song);
}

class _PageRow extends _Row {
  final ScannedPage page;
  _PageRow(this.page);
}

class ScanScreen extends StatefulWidget {
  final VoidCallback onSaved;
  const ScanScreen({super.key, required this.onSaved});

  @override
  State<ScanScreen> createState() => ScanScreenState();
}

class ScanScreenState extends State<ScanScreen> {
  List<SongDraft> _songs = [];
  Catalog _catalog = Catalog.empty();
  String? _busy; // progress text
  int _outboxCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final songs = await loadBatch();
    final cat = await loadCatalog();
    final out = await listOutbox();
    if (!mounted) return;
    setState(() {
      _songs = songs;
      _catalog = cat;
      _outboxCount = out.length;
    });
  }

  Future<void> _changed() async {
    setState(() {});
    await saveBatch(_songs);
  }

  // ------------------------------------------------------------ adding pages
  Future<void> _scan() async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg},
        pageLimit: 50,
        mode: ScannerMode.full,
        isGalleryImport: true,
      ),
    );
    try {
      final res = await scanner.scanDocument();
      await _addImages(res.images ?? []);
    } catch (e) {
      _snack('Scanner not available: $e');
    } finally {
      scanner.close();
    }
  }

  Future<void> _pickPhotos() async {
    final files = await ImagePicker().pickMultiImage();
    await _addImages(files.map((f) => f.path).toList());
  }

  Future<void> _pickPdfs() async {
    final List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    } catch (e) {
      _snack('Could not open the file picker: $e');
      return;
    }
    if (files.isEmpty) return;
    await workDir.create(recursive: true);
    final copies = <String>[];
    final failed = <String>[];
    for (final f in files) {
      final tmp = File('${workDir.path}/import-${newId()}.pdf');
      try {
        await tmp.writeAsBytes(await f.readAsBytes(), flush: true);
        copies.add(tmp.path);
      } catch (_) {
        failed.add(f.name);
      }
    }
    if (failed.isNotEmpty) _snack('Could not open: ${failed.join(', ')}');
    await importFiles(copies);
  }

  Future<void> _queue = Future.value();

  /// PDFs and pictures (shared from another app, or picked): PDF pages become pictures,
  /// then everything is read and grouped like scanned pages. The given files are deleted
  /// afterwards (they are temporary copies). Calls run one after another.
  Future<void> importFiles(List<String> paths) => _queue = _queue.then((_) => _import(paths));

  Future<void> _import(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;
    final images = <String>[];
    final failed = <String>[];
    for (final path in paths) {
      final name = path.split('/').last.replaceFirst(RegExp(r'^\d+-'), '');
      try {
        if (path.toLowerCase().endsWith('.pdf')) {
          setState(() => _busy = 'Opening $name...');
          images.addAll(await pdfToImages(path, newId, progress: (i, n) {
            if (mounted) setState(() => _busy = 'Opening $name: page ${i + 1} of $n...');
          }));
        } else {
          images.add(await keepImage(path, newId()));
        }
      } catch (_) {
        failed.add(name);
      } finally {
        try {
          await File(path).delete();
        } catch (_) {}
      }
    }
    if (failed.isNotEmpty) _snack('Could not open: ${failed.join(', ')}');
    if (images.isEmpty) {
      if (mounted) setState(() => _busy = null);
      return;
    }
    await _addImages(images, alreadyKept: true);
  }

  Future<void> _addImages(List<String> paths, {bool alreadyKept = false}) async {
    if (paths.isEmpty) return;
    final reader = PageReader();
    final pages = <ScannedPage>[];
    final failed = <String>[];
    try {
      for (var i = 0; i < paths.length; i++) {
        setState(() => _busy = 'Reading page ${i + 1} of ${paths.length}...');
        try {  // one bad picture must not lose the others
          final kept = alreadyKept ? paths[i] : await keepImage(paths[i], newId());
          pages.add(await reader.read(kept, _catalog.ignoreText));
        } catch (_) {
          failed.add(paths[i].split('/').last);
        }
      }
    } finally {
      await reader.close();
    }
    if (failed.isNotEmpty) {
      _snack('${failed.length} picture(s) could not be opened and were skipped: ${failed.join(', ')}');
    }
    addPages(_songs, pages, newId);
    setState(() => _busy = null);
    await _changed();
  }

  // ------------------------------------------------------------ list editing
  List<_Row> get _rows => [
        for (final s in _songs) ...[_Header(s), for (final p in s.pages) _PageRow(p)]
      ];

  void _onReorder(int oldIndex, int newIndex) {
    final rows = _rows;
    final moved = rows.removeAt(oldIndex);
    if (moved is! _PageRow) return;
    rows.insert(newIndex, moved);
    // rebuild songs: every page belongs to the nearest song header above it
    final leading = <ScannedPage>[];
    SongDraft? cur;
    for (final s in _songs) {
      s.pages = [];
    }
    for (final r in rows) {
      if (r is _Header) {
        cur = r.song;
      } else if (r is _PageRow) {
        (cur?.pages ?? leading).add(r.page);
      }
    }
    if (leading.isNotEmpty && _songs.isNotEmpty) _songs.first.pages.insertAll(0, leading);
    _changed();
  }

  void _splitAt(ScannedPage page) {
    final si = _songs.indexWhere((s) => s.pages.contains(page));
    final song = _songs[si];
    final pi = song.pages.indexOf(page);
    final moving = song.pages.sublist(pi);
    song.pages = song.pages.sublist(0, pi);
    final n = songFromPage(moving.first, newId())
      ..pages = moving
      ..process = true;
    _songs.insert(si + 1, n);
    _changed();
  }

  /// Put [replacement] where [page] is (same song, same place).
  void _replacePage(ScannedPage page, ScannedPage replacement) {
    for (final s in _songs) {
      final i = s.pages.indexOf(page);
      if (i >= 0) s.pages[i] = replacement;
    }
  }

  Future<ScannedPage> _read(String path) async {
    final reader = PageReader();
    try {
      return await reader.read(path, _catalog.ignoreText);
    } finally {
      await reader.close();
    }
  }

  Future<void> _cropPage(ScannedPage page) async {
    final r = await showCropEditor(
      context,
      page: Image.file(File(page.imagePath), fit: BoxFit.fill),
      aspect: page.width / page.height,
      title: 'Rotate / crop page',
    );
    if (r == null || (r.turns == 0 && r.crop == const Rect.fromLTRB(0, 0, 1, 1))) return;
    setState(() => _busy = 'Rotating / cropping...');
    try {
      final c = r.crop;
      final path = await editImage(page.imagePath, r.turns, [c.left, c.top, c.right, c.bottom], newId());
      final read = await _read(path); // the title may be different now (e.g. the second song)
      _replacePage(page, read);
      try {
        File(page.imagePath).deleteSync();
      } catch (_) {}
    } catch (e) {
      _snack('Could not change the page: $e');
    }
    setState(() => _busy = null);
    await _changed();
  }

  Future<void> _copyPage(ScannedPage page) async {
    final dest = '${workDir.path}/${newId()}.jpg';
    await File(page.imagePath).copy(dest);
    final copy = ScannedPage(dest, page.width, page.height, page.info);
    for (final s in _songs) {
      final i = s.pages.indexOf(page);
      if (i >= 0) s.pages.insert(i + 1, copy);
    }
    await _changed();
    _snack('Page copied (below). Crop each copy to its part, then move it if it is another song.');
  }

  void _removePage(ScannedPage page) {
    for (final s in _songs) {
      s.pages.remove(page);
    }
    try {
      File(page.imagePath).deleteSync();
    } catch (_) {}
    _songs.removeWhere((s) => s.pages.isEmpty);
    _changed();
  }

  void _mergeUp(SongDraft song) {
    final i = _songs.indexOf(song);
    if (i <= 0) return;
    _songs[i - 1].pages.addAll(song.pages);
    if (song.lyrics.isNotEmpty) {
      _songs[i - 1].lyrics = [_songs[i - 1].lyrics, song.lyrics].where((x) => x.isNotEmpty).join('\n\n');
    }
    _songs.removeAt(i);
    _changed();
  }

  Future<void> _edit(SongDraft song) async {
    final changed = await showSongEditor(context, song, _catalog.folders);
    if (changed) _changed();
  }

  // ------------------------------------------------------------ saving
  Future<void> _save() async {
    final todo = _songs.where((s) => s.process && s.pages.isNotEmpty).toList();
    final untitled = todo.where((s) => !s.hasTitle).length;
    if (untitled > 0) {
      _snack('$untitled ticked song(s) have no title. Tap them to add one, or untick them.');
      return;
    }
    if (todo.isEmpty) return;
    for (var i = 0; i < todo.length; i++) {
      setState(() => _busy = 'Saving ${i + 1} of ${todo.length}...');
      await saveToOutbox(todo[i]);
      _songs.remove(todo[i]);
    }
    setState(() => _busy = null);
    await _changed();
    _outboxCount = (await listOutbox()).length;
    widget.onSaved();
    _snack('${todo.length} song(s) saved. Plug in the phone and run sync_phone.bat on the PC.');
  }

  Future<void> _discardAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Discard all scanned pages?'),
        content: const Text('Pages that are not saved yet will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
        ],
      ),
    );
    if (ok != true) return;
    for (final s in _songs) {
      for (final p in s.pages) {
        try {
          File(p.imagePath).deleteSync();
        } catch (_) {}
      }
    }
    _songs.clear();
    _changed();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final todo = _songs.where((s) => s.process && s.pages.isNotEmpty).length;
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan'),
        actions: [
          const ThemeModeButton(),
          if (_outboxCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Chip(label: Text('$_outboxCount waiting for PC')),
            ),
          if (_songs.isNotEmpty)
            IconButton(onPressed: _discardAll, icon: const Icon(Icons.delete_sweep_outlined), tooltip: 'Discard all'),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy == null ? _scan : null,
                icon: const Icon(Icons.document_scanner),
                label: const Text('Scan pages'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy == null ? _pickPhotos : null,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Photos'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy == null ? _pickPdfs : null,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF'),
              ),
            ),
          ]),
        ),
        if (_busy != null) ...[const LinearProgressIndicator(), Padding(padding: const EdgeInsets.all(8), child: Text(_busy!))],
        Expanded(
          child: _songs.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Scan the pages of one or more songs in order.\n\n'
                      'They are grouped into songs automatically. Check the titles, '
                      'drag pages to fix mistakes, then save.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ReorderableListView(
                  buildDefaultDragHandles: false,
                  onReorderItem: _onReorder,
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    for (var i = 0; i < rows.length; i++)
                      switch (rows[i]) {
                        _Header(:final song) => _songTile(song, i),
                        _PageRow(:final page) => _pageTile(page, i),
                      },
                  ],
                ),
        ),
      ]),
      bottomNavigationBar: _songs.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: FilledButton.icon(
                  onPressed: _busy == null && todo > 0 ? _save : null,
                  icon: const Icon(Icons.check),
                  label: Text('Save $todo ticked song(s)'),
                ),
              ),
            ),
    );
  }

  Widget _songTile(SongDraft s, int index) {
    final n = _songs.indexOf(s) + 1;
    final warn = !s.hasTitle;
    final cs = Theme.of(context).colorScheme;
    return Card(
      key: ValueKey('song-${s.id}'),
      margin: const EdgeInsets.fromLTRB(8, 10, 8, 2),
      color: warn ? cs.errorContainer : cs.secondaryContainer,
      child: ListTile(
        leading: Checkbox(
          value: s.process,
          onChanged: (v) {
            s.process = v ?? false;
            _changed();
          },
        ),
        title: Text(s.hasTitle ? s.baseName : 'Song $n - no title (tap to add)',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${s.pages.length} page(s) · ${s.language} · ${s.folder}'),
        onTap: () => _edit(s),
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'merge') _mergeUp(s);
            if (v == 'edit') _edit(s);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Edit details')),
            if (_songs.indexOf(s) > 0) const PopupMenuItem(value: 'merge', child: Text('Merge into song above')),
          ],
        ),
      ),
    );
  }

  Widget _pageTile(ScannedPage p, int index) {
    final song = _songs.firstWhere((s) => s.pages.contains(p));
    final pn = song.pages.indexOf(p) + 1;
    final seen = p.info.hasTitle ? (p.info.titleOriginal.isNotEmpty ? p.info.titleOriginal : p.info.titleEnglish) : '';
    return ListTile(
      key: ValueKey('page-${p.imagePath}'),
      contentPadding: const EdgeInsets.only(left: 32, right: 8),
      leading: GestureDetector(
        onTap: () => openImage(context, p.imagePath),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(File(p.imagePath), width: 44, height: 60, fit: BoxFit.cover, cacheWidth: 120),
        ),
      ),
      title: Text('Page $pn'),
      subtitle: Text([
        if (seen.isNotEmpty) 'title: $seen' else 'no title',
        if (p.info.pageNumber > 0) 'printed p.${p.info.pageNumber}',
      ].join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'split') _splitAt(p);
            if (v == 'view') openImage(context, p.imagePath);
            if (v == 'remove') _removePage(p);
            if (v == 'crop') _cropPage(p);
            if (v == 'copy') _copyPage(p);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'view', child: Text('View page')),
            const PopupMenuItem(value: 'crop', child: Text('Rotate / crop')),
            const PopupMenuItem(value: 'copy', child: Text('Copy page')),
            if (pn > 1) const PopupMenuItem(value: 'split', child: Text('Start a new song here')),
            const PopupMenuItem(value: 'remove', child: Text('Remove page')),
          ],
        ),
        ReorderableDragStartListener(index: index, child: const Padding(
          padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle))),
      ]),
    );
  }
}
