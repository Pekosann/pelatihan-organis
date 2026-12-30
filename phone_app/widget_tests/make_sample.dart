// Writes sample.musicxml (a song with everything the Type tab can do) for the tests.
// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';
import '../lib/typed_editor.dart';
import '../lib/typed_song.dart';
import '../lib/typed_xml.dart';

void main() {
  final s = TypedSong(title: 'Take Our Bread', composer: 'Joseph Wise', key: 'Bb', time: '4/4');
  final e = SongEditor(s);
  void go(String t) {
    for (final w in t.split(' ')) {
      final m = RegExp(r"^([0-7])([',]*)([#b]?)(_*)(~?)(?:\{(.*)\})?$").firstMatch(w);
      if (m != null) {
        e.setLevel(m[4]!.length);
        e.digit(int.parse(m[1]!), octave: m[2]!.startsWith("'") ? m[2]!.length : -m[2]!.length);
        if (m[3] != '') e.alter(m[3] == '#' ? 1 : -1);
        if (m[5] != '') e.toggleJoin();
        if (m[6] != null) e.events[e.cursor - 1].chord = m[6]!;
        continue;
      }
      final h = RegExp(r'^\.(_*)(?:\{(.*)\})?$').firstMatch(w);
      if (h != null) {
        e.hold(h[1]!.length);
        if (h[2] != null) e.events[e.cursor - 1].chord = h[2]!;
        continue;
      }
      switch (w) {
        case '|': e.bar(Bar.single);
        case '||': e.bar(Bar.double);
        case '|]': e.bar(Bar.end);
        case '|:': e.bar(Bar.open);
        case ':|': e.bar(Bar.close);
        case '/': e.newLine();
        case 'T': e.toggleTriplet();
        default: e.addText(w);
      }
    }
  }
  go("Reff: 3_ 4_ |: 5{C} ._ 5_ 6_{Am} 5_ 4__ 3__ ._ | 4{Dm} ._ 4_ 5_{G7} 4_ 3__ 2__ ._ | 3{C} ._ 3_ 4_{F} 3_ 2__ 1__ ._ |"
      " 2{G7} . ._ 1__ 2__ ._ | 1 . . . :| /"
      " Verse: 3{C} 3_ 3_ 2{Am} 1_ 2_ | 3{C/G} T 3_ 3_ 4_ 3{Am} . | 5'{C/E} 5#_~ 5_ 6_{F} 5_ 4_ 3_ | 2{Dm} 2_ 1_ 7,{G7} . || /"
      " 0_ 3_ 3b_ 3_ 2_ . 2_ | 6,{F#m7b5} . . . | . . 5,,_ 1''_ 0 |]");
  applyLyrics(s, 1, "Take our bread, we ask you, Take our hearts, we love you, Take our lives, oh Fa-ther, We are yours, we are yours. "
      'Yours as we stand at the ta-ble you set, Yours as we eat the bread our hearts can\'t for-get. We are the signs of life');
  applyLyrics(s, 2, '我們獻上 _ 餅酒，求主悅納我們的心');
  File('sample.musicxml').writeAsStringSync(writeMusicXml(s));
}
