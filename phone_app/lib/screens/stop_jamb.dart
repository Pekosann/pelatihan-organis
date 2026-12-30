// The stops of an organ laid out like its own Hauptwerk screen (Organ.jamb): tap = on / off.
// On = the division's strong colour; couplers, anches and other controls turn dark grey.
import 'package:material_ui/material_ui.dart';

/// (off, on) colours of a division's buttons, as on the Caen "Simple Jamb" page.
(Color, Color) jambColors(String division) => switch (division) {
      'Grand Orgue' => (const Color(0xFFFAF5E4), const Color(0xFFFFC61A)),
      'Positif' => (const Color(0xFFF7E8F1), const Color(0xFFE8364A)),
      'Récit' => (const Color(0xFFE4F1F9), const Color(0xFF2FBDEB)),
      'Pédale' => (const Color(0xFFEAF6E5), const Color(0xFF55CF22)),
      _ => (const Color(0xFFEDEBF3), const Color(0xFF85858F)),
    };

/// "Montre 16" -> ("Montre", "16"), "Copule R. au P." -> ("Copule", "R. au P."): the button's two lines.
(String, String) jambLines(String stop) {
  final m = RegExp(r'^(.*?) (\d.*|R\. au P\.|G\.O\.|Ped\.|P\.|R\.)$').firstMatch(stop);
  return m == null ? (stop, '') : (m[1]!, m[2]!);
}

class StopJamb extends StatelessWidget {
  final List<List<String>> rows; // Organ.jamb
  final Set<String> stops; // "Division/Stop"
  final VoidCallback onChanged;
  const StopJamb({super.key, required this.rows, required this.stops, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: const Color(0xFF17171A), borderRadius: BorderRadius.circular(6)),
        child: Column(children: [
          for (final row in rows)
            Row(children: [for (final cell in row) Expanded(child: SizedBox(height: 50, child: _cell(cell)))]),
        ]),
      );

  Widget _cell(String cell) {
    if (cell.isEmpty) return const SizedBox();
    if (cell.startsWith('#')) {
      return Center(
        child: FittedBox(
          child: Text(cell.substring(1),
              style: const TextStyle(color: Colors.white, fontSize: 14, fontStyle: FontStyle.italic)),
        ),
      );
    }
    final cut = cell.indexOf('/');
    final (name, size) = jambLines(cell.substring(cut + 1));
    final (off, on) = jambColors(cell.substring(0, cut));
    final isOn = stops.contains(cell);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        selected: isOn,
        child: Material(
          color: isOn ? on : off,
          borderRadius: BorderRadius.circular(3),
          child: InkWell(
            key: ValueKey(cell),
            borderRadius: BorderRadius.circular(3),
            onTap: () {
              isOn ? stops.remove(cell) : stops.add(cell);
              onChanged();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final t in [name, if (size.isNotEmpty) size])
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(t, maxLines: 1, style: const TextStyle(color: Colors.black, fontSize: 14, height: 1.2)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
