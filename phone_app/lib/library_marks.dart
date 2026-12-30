// Library marks made on the phone:
//   favorites.json        {"files": ["church-mandarin/x.pdf", ...]}   starred songs (swipe right)
//   delete_requests.json  {"songs": [{n, title, files, lyrics, requested}]}  swiped left
// sync_phone.bat backs up favorites.json and handles the delete requests: the catalog.md
// entry is removed and the files are moved to deleted\<date>\ on the PC, then the request
// file is removed from the phone. Until then the songs are hidden in the Library.
import 'dart:convert';
import 'dart:io';

import 'storage.dart';

final _favFile = File('$rootPath/favorites.json');
final _delFile = File('$rootPath/delete_requests.json');

/// A song is identified by its first file (catalog numbers can change on the PC).
String songKey(CatalogSong s) => s.files.isEmpty ? '#${s.n}' : s.files.first;

class LibraryMarks {
  final Set<String> favorites;
  final List<Map<String, dynamic>> deletes;
  LibraryMarks(this.favorites, this.deletes);

  bool isFavorite(CatalogSong s) => favorites.contains(songKey(s));
  bool isDeleted(CatalogSong s) => deletes.any((d) => d['n'] == s.n && d['title'] == s.title);

  static Future<LibraryMarks> load() async {
    final fav = <String>{};
    final del = <Map<String, dynamic>>[];
    try {
      if (await _favFile.exists()) {
        fav.addAll(List<String>.from(jsonDecode(await _favFile.readAsString())['files'] ?? []));
      }
    } catch (_) {}
    try {
      if (await _delFile.exists()) {
        for (final s in (jsonDecode(await _delFile.readAsString())['songs'] as List? ?? [])) {
          del.add(Map<String, dynamic>.from(s));
        }
      }
    } catch (_) {}
    return LibraryMarks(fav, del);
  }

  Future<void> toggleFavorite(CatalogSong s) async {
    final k = songKey(s);
    if (!favorites.remove(k)) favorites.add(k);
    await _write(_favFile, {'files': favorites.toList()..sort()});
  }

  Future<void> requestDelete(CatalogSong s) async {
    if (isDeleted(s)) return;
    deletes.add({
      'n': s.n,
      'title': s.title,
      'files': s.files,
      'lyrics': s.lyrics,
      'requested': DateTime.now().toIso8601String(),
    });
    await _saveDeletes();
  }

  Future<void> undoDelete(String n, String title) async {
    deletes.removeWhere((d) => d['n'] == n && d['title'] == title);
    await _saveDeletes();
  }

  Future<void> _saveDeletes() async {
    if (deletes.isEmpty) {
      try {
        await _delFile.delete();
      } catch (_) {}
      return;
    }
    await _write(_delFile, {'songs': deletes});
  }

  static Future<void> _write(File f, Object data) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(f.path);
  }
}
