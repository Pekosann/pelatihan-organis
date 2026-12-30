// Keyword search used by the Library and the Lists tab (pure Dart, tested in rule_tests).
//
// The query is cut into words; a song matches when EVERY word is found somewhere in it, in any
// order. So "綠 58" finds "上主求祢垂憐 + 求祢垂憐 (綠本 57 + 58)": "綠" is inside "綠本" and 58 is one
// of its numbers. Rules:
//   - Chinese characters and digits are separate words even without a space ("綠58" = "綠" "58").
//   - A number matches a whole number in the text: "58" finds 57 + 58 and 058-..., but not 158 or 5.
//   - Other words match anywhere, ignoring case and spaces ("shengyan" finds "sheng yan").
//   - A few simplified characters are read as traditional (绿 → 綠 ...), as the library is traditional.

const _simplified = {
  '绿': '綠',
  '圣': '聖',
  '颂': '頌',
  '赞': '讚',
  '经': '經',
  '弥': '彌',
  '欢': '歡',
  '乐': '樂',
  '诞': '誕',
  '复': '復',
  '献': '獻',
  '体': '體',
  '谢': '謝',
  '爱': '愛',
  '灵': '靈',
  '祷': '禱',
  '赐': '賜',
  '荣': '榮',
  '稣': '穌',
  '玛': '瑪',
  '亚': '亞',
  '怜': '憐',
  '临': '臨',
  '庆': '慶',
  '礼': '禮',
  '门': '門',
  '万': '萬',
  '为': '為',
  '们': '們',
  '来': '來',
  '说': '說',
  '这': '這',
  '与': '與',
  '国': '國',
  '归': '歸',
  '难': '難',
  '众': '眾',
  '诗': '詩',
  '咏': '詠',
};

String _fold(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    b.write(_simplified[c] ?? c);
  }
  return b.toString();
}

bool _isHan(int r) => r >= 0x3400 && r <= 0x9FFF;
bool _isDigit(int r) => r >= 0x30 && r <= 0x39;

/// "綠58 Verbum" -> ["綠", "58", "verbum"]
List<String> queryWords(String query) {
  final words = <String>[];
  for (final part in _fold(query).split(RegExp(r'[\s,，、+＋/()（）.。]+'))) {
    var cur = StringBuffer();
    int? kind; // 0 digit, 1 han, 2 other
    for (final r in part.runes) {
      final k = _isDigit(r) ? 0 : (_isHan(r) ? 1 : 2);
      if (kind != null && k != kind && (k == 0 || kind == 0)) {
        words.add(cur.toString());
        cur = StringBuffer();
      }
      cur.writeCharCode(r);
      kind = k;
    }
    if (cur.isNotEmpty) words.add(cur.toString());
  }
  return words.where((w) => w.isNotEmpty).toList();
}

/// Prepared text of one song (or list) to search in.
class SearchText {
  final String text; // folded, spaces removed
  final Set<int> numbers;
  SearchText(Iterable<String> parts) : this._(_fold(parts.join(' ')));
  SearchText._(String folded)
    : text = folded.replaceAll(RegExp(r'\s+'), ''),
      numbers = {
        for (final m in RegExp(r'\d+').allMatches(folded))
          int.parse(m.group(0)!),
      };

  bool matches(List<String> words) {
    for (final w in words) {
      final n = int.tryParse(w);
      if (n != null) {
        if (!numbers.contains(n)) return false;
      } else if (!text.contains(w)) {
        return false;
      }
    }
    return true;
  }
}
