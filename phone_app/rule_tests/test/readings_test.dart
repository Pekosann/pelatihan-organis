// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';

import 'package:test/test.dart';
import '../../lib/readings.dart';

void main() {
  final dict = ReadingDict(File('../assets/readings.txt').readAsStringSync());
  String read(String text, int i) => dict.best(text.split(''), i)!;

  test('readings follow the words around them', () {
    expect(read('音樂', 1), 'yuè');
    expect(read('快樂', 1), 'lè');
    expect(read('銀行', 1), 'háng');
    expect(read('長大', 0), 'zhǎng');
    expect(read('聖', 0), 'shèng');
    expect(read('上主為王', 2), 'wéi');
    expect(read('上主已為王兮', 3), 'wéi');
    expect(read('藉著祢的血', 1), 'zhe');
    expect(read('藉', 0), 'jiè');
    expect(read('主應受頌揚', 1), 'yīng');
  });
  test('church readings', () {
    expect(read('祢', 0), 'nǐ');
    expect(read('祂', 0), 'tā');
  });

  test('zhuyin of every syllable agrees with pypinyin', () {
    final bad = <String>[];
    for (final l in File('test/zhuyin_cases.txt').readAsLinesSync()) {
      final f = l.split('\t');
      if (!RegExp('[aeiouüāáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜ]').hasMatch(f[0]) || toZhuyin(f[0]) == f[0] && RegExp('^[êế ề]').hasMatch(f[0])) {
        continue; // hm, ng, ê: interjections, left as pinyin
      }
      // the neutral tone dot goes in front here
      final want = f[1].endsWith('˙') ? '˙${f[1].substring(0, f[1].length - 1)}' : f[1];
      if (toZhuyin(f[0]) != want) bad.add('${f[0]} ${toZhuyin(f[0])} != $want');
    }
    expect(bad, isEmpty);
  });
  test('typed readings', () {
    expect(numberedToPinyin('yue4'), 'yuè');
    expect(numberedToPinyin('nv3'), 'nǚ');
    expect(numberedToPinyin('gui4'), 'guì');
    expect(numberedToPinyin('liu2'), 'liú');
    expect(numberedToPinyin('dou1'), 'dōu');
    expect(numberedToPinyin('de5'), 'de');
    expect(numberedToPinyin('lè'), 'lè');
    expect(toZhuyin('hello'), 'hello');
  });

  test('a box over two rows does not count as the character size', () {
    final chars = [for (var i = 0; i < 5; i++) HanChar('主', i * 0.05, 0.5, 0.02, 0.02), const HanChar('經', 0.3, 0.49, 0.03, 0.045)];
    expect(rowSize(chars, 5), 0.02);
  });

  test('a reading goes above, or below in the last verse', () {
    const a = HanChar('主', 0.1, 0.500, 0.02, 0.02), b = HanChar('看', 0.1, 0.525, 0.02, 0.02);
    const c = HanChar('祢', 0.1, 0.550, 0.02, 0.02);
    expect(readingY([a, b], 0, 0.02, 0.013), lessThan(0.5));
    expect(readingY([a, b], 1, 0.02, 0.013), greaterThan(0.545));
    expect(readingY([a, b, c], 1, 0.02, 0.013), lessThan(0.525)); // middle verse: above
  });

  test('touch: nearest character, row cut at punctuation, other rows ignored', () {
    const s = 0.02;
    final chars = [
      for (final (i, c) in '主，音樂。行'.split('').indexed) HanChar(c, 0.1 + i * 0.1, 0.5, s, s),
      const HanChar('快', 0.35, 0.56, s, s),
    ];
    final i = pickChar(chars, 0.415, 0.515);
    expect(chars[i].text, '樂');
    final (row, at) = rowAround(chars, i);
    expect(row.join(), '音樂');
    expect(at, 1);
    expect(pickChar(chars, 0.46, 0.51), -1);
    expect(pickChar(chars, 0.21, 0.51), -1); // punctuation
  });
}
