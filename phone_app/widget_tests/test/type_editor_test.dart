// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../lib/screens/type_editor.dart';
import '../../lib/screens/typing_keyboard.dart';
import '../../lib/typed_page.dart';
import '../../lib/typed_song.dart';
import '../../lib/typed_store.dart';
import '../../lib/typed_xml.dart';

Future<void> font(String family, String path) async {
  if (!File(path).existsSync()) return;
  final l = FontLoader(family)..addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
  await l.load();
}

String show(TypedSong s) => s.events.join(' ');

void main() {
  late Directory dir;
  setUpAll(() async {
    pageFont = 'Roboto';
    pageFontFallback = ['Chinese', 'Symbols'];
    await font('Parnumation4', '../assets/Parnumation4.ttf');
    final fonts = '${Platform.environment['FLUTTER_ROOT'] ?? 'E:/dev/flutter'}/bin/cache/artifacts/material_fonts';
    await font('Roboto', '$fonts/Roboto-Regular.ttf');
    await font('Roboto', '$fonts/Roboto-Medium.ttf');
    await font('Roboto', '$fonts/Roboto-Bold.ttf');
    await font('MaterialIcons', '$fonts/MaterialIcons-Regular.otf');
    await font('Chinese', 'C:/Windows/Fonts/simhei.ttf');
    await font('Symbols', 'C:/Windows/Fonts/seguisym.ttf');
  });
  setUp(() {
    dir = Directory.systemTemp.createTempSync('typed');
    typedDir = dir;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<TypeEditorScreenState> open(WidgetTester t, TypedSong song, {Size size = const Size(800, 1280)}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF3F51B5), fontFamily: 'Roboto', fontFamilyFallback: const ['Chinese', 'Symbols']),
      home: TypeEditorScreen(song: song),
    ));
    await t.pumpAndSettle();
    return t.state(find.byType(TypeEditorScreen));
  }

  Finder key(String tip) => find.byWidgetPredicate((w) => w is KeyCap && w.tip == tip);
  Finder digit(int d) => find.byWidgetPredicate((w) => w is DigitKey && w.degree == d);
  Future<void> press(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pump();
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (autoUpdateGoldenFiles) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  }

  TypedSong sample(bool parn) {
    final s = readMusicXml(File('sample.musicxml').readAsStringSync()).song;
    s.parnumation = parn;
    return s;
  }

  testWidgets('type a song with the keys', (t) async {
    final st = await open(t, TypedSong());
    await press(t, digit(5));
    await press(t, key('dotted'));
    await press(t, key('length ½'));
    await press(t, digit(5));
    await press(t, key('length 1 beat'));
    await t.drag(digit(1), const Offset(0, -30)); // slide up = high
    await t.drag(digit(6), const Offset(0, 30)); // slide down = low
    await t.pump();
    await press(t, key('sharp'));
    await press(t, key('hold the note longer'));
    await press(t, key('bar line'));
    await press(t, digit(3));
    await press(t, key('slur to the next note'));
    await press(t, digit(2));
    await press(t, key('rest'));
    await press(t, key('end of the song'));
    expect(show(st.song), "5 ._ 5_ 1' 6,# . | 3~ 2 0 |]");

    // chords: start at the first note
    st.ed.placeCursor(0);
    await t.tap(find.text('Chords'));
    await t.pump();
    await press(t, key('chord D'));
    await press(t, key('chord m7'));
    await press(t, key('next note'));
    await press(t, key('next note'));
    await press(t, key('chord F'));
    await press(t, key('sharp'));
    await press(t, key('bass note'));
    await press(t, key('chord A'));
    await press(t, key('sharp'));
    await press(t, key('flat'));
    expect(show(st.song), "5{Dm7} ._ 5_{F#/Ab} 1' 6,# . | 3~ 2 0 |]");

    // lyrics
    await t.tap(find.text('Lyrics'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Tu-han 上主 A lagi');
    await t.pump();
    expect(find.text('1 more than notes'), findsOneWidget);
    expect(show(st.song), "5{Dm7}{1: Tu-} ._ 5_{F#/Ab}{1: han} 1'{1: 上} 6,#{1: 主} . | 3~{1: A} 2 0 |]");
    await shot(t, 'typed');

    // saved by itself
    final name = 'Untitled.musicxml';
    await t.runAsync(() async {
      await st.save();
    });
    final f = File('${dir.path}/$name');
    expect(show(readMusicXml(f.readAsStringSync()).song), show(st.song));
    // undo takes the lyrics away in one step
    await t.tap(find.byTooltip('Undo'));
    await t.pump();
    expect(show(st.song), "5{Dm7} ._ 5_{F#/Ab} 1' 6,# . | 3~ 2 0 |]");
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('touch a note, then change it', (t) async {
    final st = await open(t, TypedSong(title: 'X', events: [Ev.note(1), Ev.note(2), Ev.barLine(Bar.single), Ev.note(3)]));
    final page = find.byWidgetPredicate((w) => w is CustomPaint && w.size.width > 600);
    final l = SongLayout(st.song, 744, scale: 1.24);
    Offset at(int i) => t.getTopLeft(page.first) + Offset(l.cells[i].mid, l.rowOf[i]!.top + l.rowOf[i]!.base - 8);
    await t.tapAt(at(1));
    await t.pump();
    expect(st.ed.marked, 1);
    await press(t, key('length ½'));
    await press(t, digit(5));
    expect(show(st.song), '1 5_ | 3');
    await t.tapAt(at(2)); // the bar line
    await t.pump();
    await press(t, key('double bar'));
    expect(show(st.song), '1 5_ || 3');
    await press(t, key('delete'));
    expect(show(st.song), '1 5_ 3');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a real keyboard', (t) async {
    final st = await open(t, TypedSong());
    for (final k in [LogicalKeyboardKey.digit5, LogicalKeyboardKey.keyJ, LogicalKeyboardKey.digit3, LogicalKeyboardKey.keyQ]) {
      await t.sendKeyEvent(k);
    }
    expect(show(st.song), '5 3_ 1,_');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(show(st.song), '5 3_');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a new title renames the file, never over another song', (t) async {
    await t.runAsync(() async {
      final a = await saveTyped(TypedSong(title: 'Holy: God?', events: [Ev.note(1)]), null);
      expect(a.path.endsWith('Holy God.musicxml'), isTrue);
      final b = await saveTyped(TypedSong(title: 'Holy God', events: [Ev.note(2)]), null);
      expect(b.path.endsWith('Holy God (2).musicxml'), isTrue);
      final b2 = await saveTyped(TypedSong(title: 'Holy God', events: [Ev.note(3)]), b);
      expect(b2.path, b.path);
      final c = await saveTyped(TypedSong(title: '復活前夕', events: [Ev.note(3)]), b2);
      expect(c.path.endsWith('復活前夕.musicxml'), isTrue);
      final all = await loadTyped();
      expect({for (final f in all) f.title}, {'Holy: God?', '復活前夕'});
    });
  });

  for (final (name, size) in const [
    ('tablet', Size(800, 1280)), ('tablet_wide', Size(1280, 800)), ('phone', Size(360, 740)), //
  ]) {
    for (final parn in [false, true]) {
      testWidgets('fits: $name ${parn ? 'parnumation' : 'jianpu'}', (t) async {
        final st = await open(t, sample(parn), size: size);
        await shot(t, '${name}_${parn ? 'parnumation' : 'jianpu'}');
        st.setMode(TypeMode.chords);
        await t.pumpAndSettle();
        await shot(t, '${name}_${parn ? 'parnumation' : 'jianpu'}_chords');
        st.setMode(TypeMode.lyrics);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('PDF pages', (t) async {
    ui.Image? page;
    await t.runAsync(() async {
      final long = sample(true);
      final once = [for (final e in long.events) e.copy()];
      for (var i = 0; i < 5; i++) {
        long.events.addAll([Ev.lineBreak(), for (final e in once) e.copy()]);
      }
      final pages = await songPages(long, sharp: 1);
      expect(pages.length, greaterThan(1));
      final one = await songPages(sample(false), sharp: 2);
      expect(one.length, 1);
      page = one.first;
    });
    if (autoUpdateGoldenFiles) await expectLater(page!, matchesGoldenFile('shots/pdf.png'));
  });
}
