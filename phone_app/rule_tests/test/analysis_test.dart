// Simulated ML Kit output for the 3-page "聖言成了血肉 Verbum Caro Factum Est" scan
// (cover page, score page, continuation page) followed by another song.
// ignore_for_file: avoid_relative_lib_imports
import 'package:test/test.dart';
import '../../lib/analysis.dart';
import '../../lib/grouping.dart';
import '../../lib/models.dart';

const w = 770.0, h = 1090.0;
OcrLine l(String t, double top, double height, {double left = 60}) =>
    OcrLine(t, left, top, t.length * height * 0.6, height);

final cover = [
  l('Verbum Caro Factum Est', 270, 42),
  l('聖言成了血肉', 400, 36),
  l('詞：若 1:14，詠 25，依 30 / 45，斐 4', 650, 18),
  l('曲：Bernard Sexton', 690, 18),
  l('開元堂聖文生聖詠團', 960, 20), // choir name: ignored
];

final score = [
  l('聖聖開', 70, 30), l('詠文元', 100, 30), l('團生堂', 130, 30), // stamp, read scrambled
  l('聖言成了血肉', 95, 24, left: 300),
  l('Verbum Caro Factum Est', 125, 15, left: 290),
  l('詞：若1:14，詠 25，', 130, 11, left: 580),
  l('曲：Bernard Sexton', 170, 11, left: 580),
  l('♩ = 60', 190, 11),
  l('【對經】', 225, 11),
  l('Ver - bum ca - ro fa - ctum est,', 320, 11),
  l('聖 言 成 了 血 肉，', 338, 11),
  l('ha - bi - ta - vit in no - bis. Al - le - lu - ia,', 530, 11),
  l('寄 居 在 我 們 中 間。', 548, 11),
  l('mp', 470, 10),
  l('開元堂聖文生聖詠團', 1040, 9),
];

final continuation = [
  l('【詩節】', 430, 11),
  l('1. 我 向 上 主 舉 起 我 心 靈，我 的 天 主 我 全', 505, 11),
  l('2. 請 看 哪！熙 雍 的 子 民！上 主 即 將 來', 520, 11),
  l('3. 諸 天 之 上，請 降 下 甘 露，望 雲 彩 降 下 仁', 535, 11),
  l('心 倚 靠 祢。請 不 要 容 許 我 的 仇 人 歡 喜，凡', 625, 11),
  l('樂譜請勿外流', 850, 22), l('僅供教堂內使用', 880, 22), // stamp
  l('2', 1050, 10),
  l('開元堂聖文生聖詠團', 1050, 9, left: 300),
];

final nextSong = [
  l('上主為王', 80, 30),
  l('God Reigns', 115, 16),
  l('曲：Lucien Deiss', 150, 11, left: 500),
  l('上 主 為 王，萬 民 歡 欣', 330, 11),
  l('大 地 歡 樂', 500, 11),
];

void main() {
  test('cover page: title from big text, credits as composer, no lyrics', () {
    final p = analyzePage(cover, w, h);
    expect(p.hasTitle, isTrue);
    expect(p.titleOriginal, '聖言成了血肉');
    expect(p.titleEnglish, 'Verbum Caro Factum Est');
    expect(p.composer, contains('Bernard Sexton'));
    expect(p.lyrics, isEmpty);
  });

  test('score page: stamp ignored, title + English, lyrics joined', () {
    final p = analyzePage(score, w, h);
    expect(p.hasTitle, isTrue);
    expect(p.titleOriginal, '聖言成了血肉');
    expect(p.titleEnglish, 'Verbum Caro Factum Est');
    expect(p.language, 'Mandarin');
    expect(p.lyrics, contains('聖言成了血肉，'));
    expect(p.lyrics, contains('Verbumcarofactumest,'.isEmpty ? '' : 'Verbum caro factum est,'));
    expect(p.lyrics, isNot(contains('開元堂')));
    expect(p.lyrics, isNot(contains('mp')));
  });

  test('continuation page: no title, printed page number 2, stamp not in lyrics', () {
    final p = analyzePage(continuation, w, h);
    expect(p.hasTitle, isFalse);
    expect(p.pageNumber, 2);
    expect(p.lyrics, contains('1. 我向上主舉起我心靈，我的天主我全'));
    expect(p.lyrics, isNot(contains('樂譜')));
  });

  test('grouping: 3 pages -> one song, next title -> new song', () {
    final songs = <SongDraft>[];
    var n = 0;
    ScannedPage page(List<OcrLine> ls) => ScannedPage('p${n++}.jpg', w, h, analyzePage(ls, w, h));
    addPages(songs, [page(cover), page(score), page(continuation), page(nextSong)], () => 'id${n++}');
    expect(songs.length, 2);
    expect(songs[0].pages.length, 3);
    expect(songs[0].titleOriginal, '聖言成了血肉');
    expect(songs[0].titleEnglish, 'Verbum Caro Factum Est');
    expect(songs[0].baseName, '聖言成了血肉 Verbum Caro Factum Est');
    expect(songs[0].folder, 'church-mandarin');
    expect(songs[0].lyrics, contains('諸天之上'));
    expect(songs[1].titleOriginal, '上主為王');
    expect(songs[1].baseName, '上主為王 God Reigns');
    expect(songs[1].pages.length, 1);
  });

  test('continuation page at the start of a new batch joins the last song', () {
    final songs = <SongDraft>[];
    addPages(songs, [ScannedPage('a.jpg', w, h, analyzePage(score, w, h))], () => 'x1');
    addPages(songs, [ScannedPage('b.jpg', w, h, analyzePage(continuation, w, h))], () => 'x2');
    expect(songs.length, 1);
    expect(songs.first.pages.length, 2);
  });

  test('scrambled stamp text is never a title', () {
    expect(isNotTitle('聖聖開 詠文元', defaultIgnoreText), isTrue);
    expect(isNotTitle('聖言成了血肉', defaultIgnoreText), isFalse);
  });

  test('folder mapping matches the PC sorter', () {
    expect(folderFor('Mandarin', 'church'), 'church-mandarin');
    expect(folderFor('English', 'pop'), 'Pop');
    expect(folderFor('Other', 'church'), 'church-other');
  });
}
