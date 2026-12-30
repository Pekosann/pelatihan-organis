// Page analysis from OCR lines: title, English title, language, composer, page number,
// lyrics. Pure Dart (no Flutter / ML Kit) so it can be unit-tested on the PC.
//
// The rules mirror the PC sorter (tools/sort_sheets.py) but use text size and position
// instead of a vision model: the title is the biggest text near the top of the page.

class OcrLine {
  final String text;
  final double left, top, width, height;
  const OcrLine(this.text, this.left, this.top, this.width, this.height);
  double get centerY => top + height / 2;
  double get bottom => top + height;
}

class PageInfo {
  String titleOriginal;
  String titleEnglish;
  String language; // Mandarin, English, Indonesian, Latin, Other
  String composer;
  String lyrics;
  int pageNumber; // printed page number, 0 if none
  bool hasTitle;

  PageInfo({
    this.titleOriginal = '',
    this.titleEnglish = '',
    this.language = 'Other',
    this.composer = '',
    this.lyrics = '',
    this.pageNumber = 0,
    this.hasTitle = false,
  });

  Map<String, dynamic> toJson() => {
        'title_original': titleOriginal,
        'title_english': titleEnglish,
        'language': language,
        'composer': composer,
        'lyrics': lyrics,
        'page_number': pageNumber,
        'has_title': hasTitle,
      };

  factory PageInfo.fromJson(Map<String, dynamic> j) => PageInfo(
        titleOriginal: j['title_original'] ?? '',
        titleEnglish: j['title_english'] ?? '',
        language: j['language'] ?? 'Other',
        composer: j['composer'] ?? '',
        lyrics: j['lyrics'] ?? '',
        pageNumber: j['page_number'] ?? 0,
        hasTitle: j['has_title'] ?? false,
      );
}

/// Same defaults as sort_settings.txt `ignore_text`; replaced by the PC's list after a sync.
const defaultIgnoreText = ['開元堂', '聖文生', '聖詠團', '詠團', '請勿外流', '僅供教堂', '教堂內使用'];

final _han = RegExp(r'[一-鿿]');
final _latinLetter = RegExp(r'[A-Za-z]');
bool hasHan(String s) => _han.hasMatch(s);
int hanCount(String s) => _han.allMatches(s).length;

/// Stamps / choir names / notices, including scrambled stamp reads like '聖聖開 詠文元'.
bool isNotTitle(String s, List<String> ignore) {
  if (ignore.any((w) => w.isNotEmpty && s.contains(w))) return true;
  final han = _han.allMatches(s).map((m) => m.group(0)!).toList();
  final stampChars = ignore.join().split('').toSet();
  return han.length >= 3 && han.every(stampChars.contains);
}

final _marking = RegExp(
    r'^(ppp|pp|p|mp|mf|f|ff|fff|fp|sfz|cresc\.?|dim\.?|rit\.?|rall\.?|a tempo|D\.?\s?C\.?|D\.?\s?S\.?|Fine|Coda|To Coda|Refrain|Chorus|Verse)$',
    caseSensitive: false);
final _composerWords = RegExp(
    r'(詞|曲|作曲|作詞|填詞|譯詞|譯|編曲|Words|Music|Lyrics|Composer|Composed|Arr\.|Arranged|Text|Tune|Melody)',
    caseSensitive: false);
final _onlyDigits = RegExp(r'^\d{1,3}$');
final _verseNumber = RegExp(r'^\d{1,2}\.\s');
final _tempo = RegExp(r'^[♩♪=\s\d.]+$|^\W*=\s*\d+');

/// Join sung syllables: 'Al - le - lu - ia' -> 'Alleluia', '聖 言 成' -> '聖言成'.
String cleanLyricLine(String line) {
  var s = line;
  if (RegExp(r'\w\s+-\s+\w').hasMatch(s) || RegExp(r'\w-\w').hasMatch(s)) {
    s = s.replaceAll(RegExp(r'\s*-\s*'), '');
  }
  s = s.replaceAllMapped(
      RegExp(r'([一-鿿，。、！？；：])\s+(?=[一-鿿，。、！？；：])'), (m) => m[1]!);
  return s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}

String _squashHanSpaces(String s) => s.replaceAllMapped(
    RegExp(r'([一-鿿])\s+(?=[一-鿿])'), (m) => m[1]!).trim();

String detectLanguage(String allText) {
  final han = hanCount(allText);
  final latin = _latinLetter.allMatches(allText).length;
  // Chinese churches print bilingual scores (Latin + Chinese lyrics): any real amount
  // of Chinese text files the song under Mandarin, like the PC sorter does.
  if (han >= 8 || (han >= 3 && han * 3 >= latin)) return 'Mandarin';
  final words = allText.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty).toSet();
  int score(List<String> ws) => ws.where(words.contains).length;
  final indo = score(['dan', 'yang', 'tuhan', 'kau', 'ku', 'aku', 'kami', 'dalam', 'kasih', 'allah', 'yesus', 'engkau', 'mu']);
  final lat = score(['dominus', 'deus', 'domine', 'gloria', 'sanctus', 'agnus', 'dei', 'christe', 'eleison', 'nobis', 'est', 'et', 'in', 'te', 'tu', 'qui', 'pacem']);
  final eng = score(['the', 'and', 'lord', 'god', 'you', 'my', 'of', 'to', 'is', 'we', 'your', 'our', 'he', 'his']);
  if (indo >= 2 && indo >= eng) return 'Indonesian';
  if (lat >= 3 && lat > eng) return 'Latin';
  if (eng >= 1 || latin > 0) return 'English';
  return 'Other';
}

PageInfo analyzePage(List<OcrLine> raw, double pageW, double pageH,
    {List<String> ignore = defaultIgnoreText}) {
  final info = PageInfo();
  final lines = raw
      .map((l) => OcrLine(l.text.trim(), l.left, l.top, l.width, l.height))
      .where((l) => l.text.isNotEmpty && !isNotTitle(l.text, ignore))
      .toList()
    ..sort((a, b) => a.top.compareTo(b.top));
  if (lines.isEmpty) return info;

  final heights = lines.map((l) => l.height).toList()..sort();
  final median = heights[heights.length ~/ 2];

  // printed page number: lone number at the very bottom
  for (final l in lines.reversed) {
    if (l.top > pageH * 0.88 && _onlyDigits.hasMatch(l.text)) {
      info.pageNumber = int.parse(l.text);
      break;
    }
  }

  // cover page: little text; the title may sit lower and credits can be anywhere
  final fewLines = lines.length <= 8;
  final minHeight = heights.first;

  final used = <OcrLine>{};
  final composer = <String>[];
  for (final l in lines) {
    if (_composerWords.hasMatch(l.text) && (fewLines || l.top < pageH * 0.45)) {
      composer.add(l.text);
      used.add(l);
    }
  }
  info.composer = composer.join('; ');

  bool titleShaped(OcrLine l) {
    final t = l.text;
    if (used.contains(l) || _onlyDigits.hasMatch(t) || _marking.hasMatch(t) || _tempo.hasMatch(t)) return false;
    if (t.startsWith('【') || t.startsWith('[') || _verseNumber.hasMatch(t)) return false;
    return hasHan(t) ? hanCount(t) >= 2 : _latinLetter.allMatches(t).length >= 3;
  }

  final titleZone = fewLines ? 0.6 : 0.35;
  final candidates = lines.where((l) => l.top < pageH * titleZone && titleShaped(l)).toList();
  if (candidates.isNotEmpty) {
    final best = candidates.reduce((a, b) => a.height >= b.height ? a : b);
    final isTitle = fewLines ? best.height >= minHeight * 1.5 : best.height >= median * 1.3;
    if (isTitle) {
      info.hasTitle = true;
      final big = candidates.where((l) => l.height >= best.height * 0.5).toList();
      final hanLines = big.where((l) => hasHan(l.text)).toList();
      final latinLines = big.where((l) => !hasHan(l.text)).toList();
      OcrLine? pick(List<OcrLine> ls) =>
          ls.isEmpty ? null : ls.reduce((a, b) => a.height >= b.height ? a : b);
      final h = pick(hanLines), lt = pick(latinLines);
      info.titleOriginal = _squashHanSpaces((h ?? lt)!.text);
      if (h != null && lt != null) info.titleEnglish = lt.text.trim();
      used.addAll([?h, ?lt]);
    }
  }

  // lyrics: remaining text rows below the title area, merged into visual rows
  final rest = lines.where((l) =>
      !used.contains(l) &&
      !_onlyDigits.hasMatch(l.text) &&
      !_marking.hasMatch(l.text) &&
      !_tempo.hasMatch(l.text) &&
      !l.text.startsWith('【') &&
      (hasHan(l.text) || _latinLetter.allMatches(l.text).length >= 2) &&
      l.top < pageH * 0.95);
  final rows = <List<OcrLine>>[];
  for (final l in rest) {
    final row = rows.where((r) => (r.first.centerY - l.centerY).abs() < median * 0.6);
    if (row.isNotEmpty) {
      row.first.add(l);
    } else {
      rows.add([l]);
    }
  }
  final lyricRows = rows.map((r) {
    r.sort((a, b) => a.left.compareTo(b.left));
    return cleanLyricLine(r.map((l) => l.text).join(' '));
  }).where((s) => s.length >= 2);
  // cover pages carry credits, not lyrics
  if (!(info.hasTitle && lines.length <= 8)) info.lyrics = lyricRows.join('\n');

  info.language = detectLanguage(lines.map((l) => l.text).join(' '));
  return info;
}
