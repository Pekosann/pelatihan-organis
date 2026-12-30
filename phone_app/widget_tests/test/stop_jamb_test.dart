// ignore_for_file: avoid_relative_lib_imports
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../lib/organs.dart';
import '../../lib/screens/stop_jamb.dart';

void main() {
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT'] ?? 'E:/dev/flutter'}/bin/cache/artifacts/material_fonts';
    final l = FontLoader('Roboto')
      ..addFont(Future.value(ByteData.sublistView(File('$fonts/Roboto-Regular.ttf').readAsBytesSync())));
    await l.load();
  });

  test('every stop has exactly one button, rows are equally long', () {
    for (final o in organs.where((o) => o.jamb != null)) {
      final buttons = [for (final r in o.jamb!) for (final c in r) if (c.isNotEmpty && !c.startsWith('#')) c]..sort();
      final list = [for (final (d, l) in o.divisions) for (final s in l) '$d/$s']..sort();
      expect(buttons, list);
      expect(buttons.toSet().length, buttons.length);
      expect({for (final r in o.jamb!) r.length}.length, 1);
    }
  });

  testWidgets('photo 1, tap on and off', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(711, 560);
    addTearDown(t.view.reset);
    final stops = {
      'Grand Orgue/Montre 8', 'Grand Orgue/Flûte Harm. 8', 'Positif/Salicional 8', 'Positif/Unda Maris 8',
      'Positif/Nasard 2 2/3', 'Récit/Flûte Trav. 8', 'Accessoires/Copule G.O.', 'Accessoires/Copule P.',
      'Accessoires/Tirasse G.O.', 'Accessoires/Anches G.O.', 'Accessoires/Anches P.', 'Accessoires/Anches R.',
      'Accessoires/Anches Ped.',
    };
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto'),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (c, set) => ListView(padding: const EdgeInsets.all(16), children: [
            StopJamb(rows: organById('caen').jamb!, stops: stops, onChanged: () => set(() {})),
          ]),
        ),
      ),
    ));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/stop_jamb.png'));
    final f = find.byKey(const ValueKey('Pédale/Soubasse 16'));
    await t.tap(f);
    await t.pump();
    expect(stops, contains('Pédale/Soubasse 16'));
    await t.tap(f);
    await t.pump();
    expect(stops, isNot(contains('Pédale/Soubasse 16')));
  });
}
