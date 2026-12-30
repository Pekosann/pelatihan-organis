// Pinyin / zhuyin for a Chinese character on a page (pure Dart, tested in rule_tests).
// The data is assets/readings.txt, made on the PC by tools/make_readings.py.

/// A recognised character. Units: fractions of the unrotated page WIDTH in both directions,
/// measured on the page as shown (rotated upright).
class HanChar {
  final String text;
  final double left, top, width, height;
  const HanChar(this.text, this.left, this.top, this.width, this.height);
  double get cx => left + width / 2;
  double get cy => top + height / 2;
  double get size => width > height ? width : height;
}

bool isHan(String s) {
  if (s.runes.length != 1) return false;
  final c = s.runes.first;
  return c >= 0x3400 && c <= 0x9FFF;
}

/// Index of the Chinese character touched at (x, y), or -1. A near miss still counts.
int pickChar(List<HanChar> chars, double x, double y) {
  var best = -1;
  var bestD = double.infinity;
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    if (!isHan(c.text)) continue;
    final reach = c.size * 0.9;
    final dx = (c.cx - x).abs(), dy = (c.cy - y).abs();
    if (dx > reach || dy > reach) continue;
    final d = dx * dx + dy * dy;
    if (d < bestD) {
      bestD = d;
      best = i;
    }
  }
  return best;
}

/// The usual character size around [i] (median of the row): one box can come out far too big
/// when two rows are read as one.
double rowSize(List<HanChar> chars, int i) {
  final me = chars[i];
  final s = [for (final c in chars) if (isHan(c.text) && (c.cy - me.cy).abs() < me.size * 0.6) c.size]..sort();
  return s.length < 3 ? me.size : s[(s.length - 1) ~/ 2];
}

/// Where the middle of a reading of height [font] goes for [i]: above the character, or below
/// it when another row of lyrics is just above and nothing is just below (last verse).
double readingY(List<HanChar> chars, int i, double size, double font) {
  final me = chars[i];
  final half = me.height > size * 1.4 ? size / 2 : me.height / 2;
  bool taken(double from, double to) => chars.any((c) =>
      !identical(c, me) &&
      isHan(c.text) &&
      (c.cx - me.cx).abs() < size * 1.2 &&
      (c.cy - me.cy).abs() > size * 0.6 &&
      c.cy + size / 2 > from &&
      c.cy - size / 2 < to);
  final top = me.cy - half, bottom = me.cy + half;
  final below = taken(top - font, top) && !taken(bottom, bottom + font);
  return below ? bottom + font * 0.6 : top - font * 0.55;
}

/// The run of characters on the same row as [i], left to right, cut at punctuation, and the
/// place of [i] in it. Lyrics are spread out under the notes, so gaps don't matter.
(List<String>, int) rowAround(List<HanChar> chars, int i) {
  final me = chars[i];
  final row = [for (final c in chars) if ((c.cy - me.cy).abs() < me.size * 0.5) c]
    ..sort((a, b) => a.cx.compareTo(b.cx));
  final out = <String>[];
  var at = 0;
  for (final c in row) {
    if (isHan(c.text)) {
      if (identical(c, me)) at = out.length;
      out.add(c.text);
    } else if ('，。、！？；：,.!?;:'.contains(c.text)) {
      if (c.cx > me.cx) break;
      out.clear();
    }
  }
  return (out, at);
}

class ReadingDict {
  final _chars = <String, List<String>>{};
  final _simple = <String, String>{};
  final _phrases = <String, List<String>>{};

  ReadingDict(String data) {
    for (final line in data.split('\n')) {
      final f = line.split('\t');
      if (f.length < 3) continue;
      switch (f[0]) {
        case 'C':
          _chars[f[1]] = f[2].split(',');
        case 'S':
          _simple[f[1]] = f[2];
        case 'P':
          _phrases[f[1]] = f[2].split(' ');
      }
    }
  }

  /// Every reading of a character, the most usual first.
  List<String> all(String ch) => _chars[ch] ?? const [];

  /// The reading of row[i], using the longest known phrase around it.
  String? best(List<String> row, int i) {
    final own = all(row[i]);
    if (own.length < 2) return own.firstOrNull;
    final s = [for (final c in row) _simple[c] ?? c];
    for (var n = 6; n >= 2; n--) {
      for (var a = i - n + 1; a <= i; a++) {
        if (a < 0 || a + n > s.length) continue;
        final r = _phrases[s.sublist(a, a + n).join()]?[i - a];
        if (r != null && own.contains(r)) return r;
      }
    }
    return own.first;
  }
}

const _marked = {
  'a': 'āáǎà', 'e': 'ēéěè', 'i': 'īíǐì', 'o': 'ōóǒò', 'u': 'ūúǔù', 'ü': 'ǖǘǚǜ', //
};

/// "yue4" -> "yuè", "nv3" -> "nǚ" (tone marks are hard to type). Anything else is unchanged.
String numberedToPinyin(String s) {
  final m = RegExp(r'^([a-zü:]+)([0-5])$').firstMatch(s.trim().toLowerCase());
  if (m == null) return s.trim();
  final base = m[1]!.replaceAll('u:', 'ü').replaceAll('v', 'ü');
  final tone = int.parse(m[2]!);
  if (tone == 0 || tone == 5) return base;
  var at = base.indexOf(RegExp('[ae]'));
  if (at < 0) at = base.indexOf('ou');
  if (at < 0) at = base.lastIndexOf(RegExp('[iouü]'));
  if (at < 0) return s.trim();
  return base.replaceRange(at, at + 1, _marked[base[at]]![tone - 1]);
}

const _initials = {
  'zh': 'ㄓ', 'ch': 'ㄔ', 'sh': 'ㄕ', 'b': 'ㄅ', 'p': 'ㄆ', 'm': 'ㄇ', 'f': 'ㄈ', 'd': 'ㄉ', 't': 'ㄊ', //
  'n': 'ㄋ', 'l': 'ㄌ', 'g': 'ㄍ', 'k': 'ㄎ', 'h': 'ㄏ', 'j': 'ㄐ', 'q': 'ㄑ', 'x': 'ㄒ', 'r': 'ㄖ', //
  'z': 'ㄗ', 'c': 'ㄘ', 's': 'ㄙ', //
};
const _finals = {
  'a': 'ㄚ', 'o': 'ㄛ', 'e': 'ㄜ', 'ê': 'ㄝ', 'ai': 'ㄞ', 'ei': 'ㄟ', 'ao': 'ㄠ', 'ou': 'ㄡ', 'an': 'ㄢ', //
  'en': 'ㄣ', 'ang': 'ㄤ', 'eng': 'ㄥ', 'er': 'ㄦ', 'ong': 'ㄨㄥ', 'i': 'ㄧ', 'ia': 'ㄧㄚ', 'io': 'ㄧㄛ', //
  'iai': 'ㄧㄞ', 'iao': 'ㄧㄠ', 'iu': 'ㄧㄡ', 'iou': 'ㄧㄡ', 'ie': 'ㄧㄝ', 'ian': 'ㄧㄢ', 'in': 'ㄧㄣ', //
  'iang': 'ㄧㄤ', 'ing': 'ㄧㄥ', 'iong': 'ㄩㄥ', 'u': 'ㄨ', 'ua': 'ㄨㄚ', 'uo': 'ㄨㄛ', 'uai': 'ㄨㄞ', //
  'ui': 'ㄨㄟ', 'uei': 'ㄨㄟ', 'uan': 'ㄨㄢ', 'un': 'ㄨㄣ', 'uen': 'ㄨㄣ', 'uang': 'ㄨㄤ', 'ueng': 'ㄨㄥ', //
  'ü': 'ㄩ', 'üe': 'ㄩㄝ', 'üan': 'ㄩㄢ', 'ün': 'ㄩㄣ', //
};

/// "shèng" -> "ㄕㄥˋ". Text that isn't one pinyin syllable (typed by hand) is unchanged.
String toZhuyin(String pinyin) {
  var s = pinyin;
  var tone = 0;
  _marked.forEach((plain, marks) {
    for (var t = 0; t < 4; t++) {
      if (s.contains(marks[t])) {
        s = s.replaceAll(marks[t], plain);
        tone = t + 1;
      }
    }
  });
  var initial = '';
  if (s.startsWith('yu')) {
    s = s == 'yu' || !s.startsWith('yuo') ? 'ü${s.substring(2)}' : s;
  } else if (s.startsWith('yi')) {
    s = s.substring(1);
  } else if (s.startsWith('y')) {
    s = 'i${s.substring(1)}';
  } else if (s.startsWith('wu')) {
    s = s.substring(1);
  } else if (s.startsWith('w')) {
    s = 'u${s.substring(1)}';
  } else {
    for (final e in _initials.entries) {
      if (s.startsWith(e.key)) {
        initial = e.value;
        s = s.substring(e.key.length);
        break;
      }
    }
    if ('ㄐㄑㄒ'.contains(initial) && initial.isNotEmpty && s.startsWith('u')) s = 'ü${s.substring(1)}';
    if (initial.isNotEmpty && 'ㄓㄔㄕㄖㄗㄘㄙ'.contains(initial) && s == 'i') s = '-';
  }
  final f = s == '-' ? '' : _finals[s];
  if (f == null) return pinyin;
  return tone == 0 ? '˙$initial$f' : '$initial$f${const ['', 'ˊ', 'ˇ', 'ˋ'][tone - 1]}';
}
