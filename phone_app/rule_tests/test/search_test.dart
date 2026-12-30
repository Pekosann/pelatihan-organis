// ignore_for_file: avoid_relative_lib_imports
import 'package:test/test.dart';
import '../../lib/search.dart';

bool find(String q, List<String> song) => SearchText(song).matches(queryWords(q));

void main() {
  final pair = ['上主求祢垂憐 + 求祢垂憐 (綠本 57 + 58)', 'church-mandarin/綠本/057-058 上主求祢垂憐 + 求祢垂憐.pdf'];
  final one = ['牧童歌 (綠本 50)', 'mu tong ge', 'church-mandarin/綠本/050 牧童歌.pdf'];
  final verbum = ['聖言成了血肉 (Verbum Caro Factum Est)', 'sheng yan cheng le xue rou'];

  test('words split: han / digits / latin', () {
    expect(queryWords('綠58 Verbum'), ['綠', '58', 'verbum']);
    expect(queryWords('綠本 57+58'), ['綠本', '57', '58']);
  });
  test('2 songs on one page: either number finds it', () {
    expect(find('綠 58', pair), isTrue);
    expect(find('綠58', pair), isTrue);
    expect(find('57', pair), isTrue);
    expect(find('綠本 57 58', pair), isTrue);
  });
  test('numbers are whole numbers', () {
    expect(find('5', one), isFalse);
    expect(find('150', one), isFalse);
    expect(find('50', one), isTrue);
    expect(find('050', one), isTrue);
  });
  test('words in any order, case and spaces ignored', () {
    expect(find('verbum 聖言', verbum), isTrue);
    expect(find('caro VERBUM', verbum), isTrue);
    expect(find('shengyan', verbum), isTrue);
    expect(find('verbum 綠', verbum), isFalse);
  });
  test('simplified characters find traditional titles', () {
    expect(find('绿 50', one), isTrue);
    expect(find('圣言', verbum), isTrue);
  });
}
