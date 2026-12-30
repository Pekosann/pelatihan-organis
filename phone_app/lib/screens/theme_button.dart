// App-bar button: Light / Dark / Sepia for the whole app and the sheet viewer.
import 'package:material_ui/material_ui.dart';

import '../setlists.dart';

const _sepiaPaper = Color(0xFFF4ECD8);

ThemeData appTheme(String mode) {
  if (mode == 'sepia') {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF8D6E63),
      surface: _sepiaPaper,
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: _sepiaPaper,
      useMaterial3: true,
    );
  }
  return ThemeData(colorSchemeSeed: const Color(0xFF3F51B5), useMaterial3: true);
}

final darkAppTheme =
    ThemeData(colorSchemeSeed: const Color(0xFF3F51B5), brightness: Brightness.dark, useMaterial3: true);

class ThemeModeButton extends StatelessWidget {
  const ThemeModeButton({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Light / Dark / Sepia',
      icon: const Icon(Icons.palette_outlined),
      onSelected: (m) {
        colorMode.value = m;
        savePrefs();
      },
      itemBuilder: (_) => [
        for (final (m, label, icon) in const [
          ('light', 'Light', Icons.light_mode_outlined),
          ('dark', 'Dark', Icons.dark_mode_outlined),
          ('sepia', 'Sepia', Icons.coffee_outlined),
        ])
          CheckedPopupMenuItem(
            value: m,
            checked: colorMode.value == m,
            child: Row(children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)]),
          ),
      ],
    );
  }
}
