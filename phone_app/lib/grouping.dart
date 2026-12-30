// Group scanned pages into songs. Same rules as sort_sheets.py group_pages():
// a page joins the previous song if it has no title, OR its printed page number is >= 2,
// OR its title matches the current song's title (cover page + score).
import 'analysis.dart';
import 'models.dart';

String _norm(String s) =>
    s.toLowerCase().runes.where((r) => String.fromCharCode(r).contains(RegExp(r'[\p{L}\p{N}]', unicode: true)))
        .map(String.fromCharCode).join();

bool sameTitle(String a1, String a2, String b1, String b2) {
  for (final pair in [[a1, b1], [a2, b2], [a1, b2], [a2, b1]]) {
    final x = _norm(pair[0]), y = _norm(pair[1]);
    if (x.isEmpty || y.isEmpty) continue;
    if (x == y) return true;
    final shorter = x.length < y.length ? x.length : y.length;
    if (shorter >= 4 && (x.contains(y) || y.contains(x))) return true;
  }
  return false;
}

SongDraft songFromPage(ScannedPage p, String id) {
  final i = p.info;
  return SongDraft(
    id: id,
    pages: [p],
    titleOriginal: i.hasTitle ? i.titleOriginal : '',
    titleEnglish: i.hasTitle ? i.titleEnglish : '',
    language: i.language,
    composer: i.composer,
    lyrics: i.lyrics,
    process: i.hasTitle,
  );
}

/// Adds new pages to [songs] (in place). Continuation pages may join the last existing song.
void addPages(List<SongDraft> songs, List<ScannedPage> newPages, String Function() newId) {
  for (final p in newPages) {
    final i = p.info;
    final cur = songs.isEmpty ? null : songs.last;
    final titled = i.hasTitle && (i.titleOriginal.isNotEmpty || i.titleEnglish.isNotEmpty);
    final matches = cur != null && titled &&
        sameTitle(cur.titleOriginal, cur.titleEnglish, i.titleOriginal, i.titleEnglish);
    if (cur != null && (!titled || i.pageNumber >= 2 || matches)) {
      cur.pages.add(p);
      if (matches) {
        if (cur.titleOriginal.isEmpty) cur.titleOriginal = i.titleOriginal;
        if (cur.titleEnglish.isEmpty) cur.titleEnglish = i.titleEnglish;
        if (hasHan(i.titleOriginal) && !hasHan(cur.titleOriginal)) {
          if (cur.titleEnglish.isEmpty) cur.titleEnglish = cur.titleOriginal;
          cur.titleOriginal = i.titleOriginal;
        }
        if (cur.composer.isEmpty) cur.composer = i.composer;
      }
      if (i.lyrics.isNotEmpty) {
        cur.lyrics = cur.lyrics.isEmpty ? i.lyrics : '${cur.lyrics}\n\n${i.lyrics}';
        if (cur.language == 'Other' || hanCount(i.lyrics) > 0) cur.language = i.language;
      }
      if (!cur.folderManual) cur.folder = folderFor(cur.language, cur.category);
    } else {
      songs.add(songFromPage(p, newId()));
    }
  }
}
