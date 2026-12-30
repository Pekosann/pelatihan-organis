// The organs registrations are written for (Hauptwerk sample sets). A stop is stored as
// "Division/Stop" (e.g. "Récit/Voix céleste 8"), so a registration stays readable even if
// a list here changes. Couplers, tremulants and other controls are a last "division".
class Organ {
  final String id;
  final String name;
  final List<(String, List<String>)> divisions;

  /// The organ's own stop screen (Hauptwerk jamb) as rows of buttons: "Division/Stop", '' = empty
  /// place, '#Text' = a heading. Null: the stops are shown as a plain list.
  final List<List<String>>? jamb;
  const Organ(this.id, this.name, this.divisions, {this.jamb});
}

// Caen: names and places as on Hauptwerk's "Simple Jamb" page (the user's photos, 2026-12-24).
const organs = [
  Organ('caen', 'Caen St-Étienne (Cavaillé-Coll)', [
    ('Grand Orgue', [
      'Montre 16', 'Bourdon 16', 'Montre 8', 'Bourdon 8', 'Flûte Harm. 8', 'Gambe 8', 'Prestant 4',
      'Flûte Octav. 4', 'Doublette 2', 'Quinte 2 2/3', 'Cornet 5 rangs', 'Plein Jeu 7 rangs', 'Bombarde 16',
      'Trompette 8', 'Clairon 4',
    ]),
    ('Positif', [
      'Bourdon 16', 'Principal 8', 'Cor de Nuit 8', 'Salicional 8', 'Unda Maris 8', 'Prestant 4', 'Flûte Douce 4',
      'Carillon 1-3 rangs', 'Nasard 2 2/3', 'Tierce 1 3/5', 'Basson 16', 'Trompette 8', 'Cromorne 8',
    ]),
    ('Récit', [
      'Quintaton 16', 'Diapason 8', 'Flûte Trav. 8', 'V. de Gambe 8', 'Voix Céleste 8', 'Clarinette 8',
      'B.-Hautbois 8', 'Voix Humaine 8', 'Flûte Octav. 4', 'Nasard 2 2/3', 'Octavin 2', 'Cornet 5 rangs',
      'Plein Jeu', 'Bombarde 16', 'Trompette 8', 'Clairon 4',
    ]),
    ('Pédale', [
      'Bourdon 32', 'Contrebasse 16', 'Soubasse 16', 'Gr. Flûte 8', 'Violoncelle 8', 'B. Doux 8', 'Flûte 4',
      'C. Bombarde 32', 'Bombarde 16', 'Trompette 8', 'Clairon 4',
    ]),
    ('Accessoires', [
      'Copule G.O.', 'Copule P.', 'Copule R.', 'Copule R. au P.', 'Tirasse G.O.', 'Tirasse P.', 'Tirasse R.',
      'Octaves G.O.', 'Octaves R.', 'Anches G.O.', 'Anches P.', 'Anches R.', 'Anches Ped.', 'Trémolo', 'Orage',
    ]),
  ], jamb: [
    [
      '', '#Grand Orgue', '', '#Positif', '', '#Récit', 'Récit/Quintaton 16', '#Pédale', '',
      'Accessoires/Tirasse G.O.',
    ],
    [
      'Accessoires/Copule G.O.', 'Grand Orgue/Montre 16', 'Grand Orgue/Bourdon 16', 'Positif/Bourdon 16',
      'Positif/Principal 8', 'Récit/Diapason 8', 'Récit/Flûte Trav. 8', 'Pédale/Bourdon 32',
      'Pédale/Contrebasse 16', 'Accessoires/Tirasse P.',
    ],
    [
      'Accessoires/Copule P.', 'Grand Orgue/Montre 8', 'Grand Orgue/Bourdon 8', 'Positif/Cor de Nuit 8',
      'Positif/Salicional 8', 'Récit/V. de Gambe 8', 'Récit/Voix Céleste 8', 'Pédale/Soubasse 16',
      'Pédale/Gr. Flûte 8', 'Accessoires/Tirasse R.',
    ],
    [
      'Accessoires/Copule R.', 'Grand Orgue/Flûte Harm. 8', 'Grand Orgue/Gambe 8', 'Positif/Unda Maris 8',
      'Positif/Prestant 4', 'Récit/Clarinette 8', 'Récit/B.-Hautbois 8', 'Pédale/Violoncelle 8', 'Pédale/B. Doux 8',
      '',
    ],
    [
      'Accessoires/Copule R. au P.', 'Grand Orgue/Prestant 4', 'Grand Orgue/Flûte Octav. 4',
      'Positif/Flûte Douce 4', 'Positif/Carillon 1-3 rangs', 'Récit/Voix Humaine 8', 'Récit/Flûte Octav. 4',
      'Pédale/Flûte 4', '', '',
    ],
    [
      '', 'Accessoires/Anches G.O.', '', 'Accessoires/Anches P.', '', 'Accessoires/Anches R.', '',
      'Accessoires/Anches Ped.', '', '',
    ],
    [
      '', 'Grand Orgue/Doublette 2', 'Grand Orgue/Quinte 2 2/3', 'Positif/Nasard 2 2/3', 'Positif/Tierce 1 3/5',
      'Récit/Nasard 2 2/3', 'Récit/Octavin 2', 'Pédale/C. Bombarde 32', 'Pédale/Bombarde 16', '',
    ],
    [
      '', 'Grand Orgue/Cornet 5 rangs', 'Grand Orgue/Plein Jeu 7 rangs', 'Positif/Basson 16', 'Positif/Trompette 8',
      'Récit/Cornet 5 rangs', 'Récit/Plein Jeu', 'Pédale/Trompette 8', 'Pédale/Clairon 4', '',
    ],
    [
      'Accessoires/Octaves G.O.', 'Grand Orgue/Bombarde 16', 'Grand Orgue/Trompette 8', 'Positif/Cromorne 8', '',
      'Récit/Bombarde 16', 'Récit/Trompette 8', '', '', 'Accessoires/Trémolo',
    ],
    [
      'Accessoires/Octaves R.', 'Grand Orgue/Clairon 4', '', '', '', 'Récit/Clairon 4', '', '', '',
      'Accessoires/Orage',
    ],
  ]),
  Organ('friesach', 'Friesach St. Bartholomäus (Eisenbarth)', [
    ('Hauptwerk (I)', [
      'Praestant 16', 'Principal 8', 'Holzflöte 8', 'Röhrflöte 8', 'Gambe 8', 'Octave 4', 'Spitzflöte 4',
      'Quinte 2⅔', 'Octave 2', 'Mixtur major 4-5f 2⅔', 'Mixtur minor 4f 1⅓', 'Trompete 16', 'Trompete 8',
    ]),
    ('Schwellwerk (II)', [
      'Bourdon 16', 'Principal 8', 'Nachthorn Gedackt 8', 'Corno dolce 8', 'Viola 8', 'Vox celeste 8',
      'Geigenprincipal 4', 'Querflöte 4', 'Nazard 2⅔', 'Flageolett 2', 'Tierce 1⅗', 'Larigot 1⅓',
      'Plein Jeu 4-5f 2', 'Scharff 4f 1', 'Trompete harmonique 8', 'Hautbois 8', 'Clairon 4',
    ]),
    ('Solowerk (III)', [
      'Jubalflöte 8', 'Trichterflöte 4', 'Cornet à pavillon 1-8f 8', 'Trompete en chamade 8', 'Englischhorn 8',
    ]),
    ('Pedal', [
      'Untersatz 32', 'Contrabaß 16', 'Subbaß 16', 'Octavbaß 8', 'Gedackt 8', 'Choralbaß 4', 'Posaune 32',
      'Posaune 16', 'Trompete 8',
    ]),
    ('Koppeln', ['II / I', 'III / I', 'III / II', 'I / P', 'II / P', 'III / P', 'Tremolo II', 'Tremolo III']),
  ]),
  Organ('moseley', "St Anne's Moseley (Brindley & Foster)", [
    ('Great', [
      'Open Diapason Large 8', 'Open Diapason Small 8', 'Dulciana 8', 'Lieblich Gedact 8', 'Principal 4',
      'Clear Flute 4', 'Fifteenth 2', 'Mixture IV', 'Trumpet 8', 'Clarion 4',
    ]),
    ('Swell', [
      'Lieblich Bourdon 16', 'Geigen Principal 8', 'Rohr Flute 8', 'Gamba 8', 'Voix Celeste 8', 'Salicet 4',
      'Flauto Magico 4', 'Piccolo 2', 'Mixture III', 'Contra Fagotto 16', 'Trumpet 8', 'Oboe 8', 'Clarinet 8',
    ]),
    ('Pedal', [
      'Open Diapason 16', 'Echo Bass 16', 'Sub-Bass 16', 'Principal 8', 'Bass Flute 8', 'Fifteenth 4',
      'Trombone 16',
    ]),
    ('Couplers', [
      'Swell to Great', 'Swell to Pedal', 'Great to Pedal', 'Swell Octave', 'Swell Sub-Octave',
      'Swell Unison Off', 'Swell Octave to Great', 'Swell Sub-Octave to Great', 'Great & Pedal Pistons Coupled',
      'Swell Tremulant',
    ]),
  ]),
];

Organ organById(String id) => organs.firstWhere((o) => o.id == id, orElse: () => organs.first);

/// Short name for labels: "Caen", "Friesach", "Moseley".
String organShort(String id) => switch (id) {
      'caen' => 'Caen',
      'friesach' => 'Friesach',
      'moseley' => 'Moseley',
      _ => id,
    };
