import 'package:flutter/material.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'screens/library_screen.dart';
import 'settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // No desktop o just_audio usa o media_kit (libmpv), que faz tom e velocidade em tempo real.
  // Android e iOS continuam com os players nativos.
  JustAudioMediaKit.ensureInitialized(linux: true, windows: true, macOS: true);
  final settings = AppSettings();
  await settings.load();
  runApp(EnsaioApp(settings: settings));
}

class EnsaioApp extends StatelessWidget {
  final AppSettings settings;
  const EnsaioApp({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF7C9CFF);
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark).copyWith(
      surface: const Color(0xFF111113),
      primary: accent,
    );
    return MaterialApp(
      title: 'Ensaio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0A0A0B),
        appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, centerTitle: false),
        sliderTheme: const SliderThemeData(trackHeight: 3),
        listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 20)),
      ),
      home: LibraryScreen(settings: settings),
    );
  }
}
