import 'package:flutter/material.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'screens/library_screen.dart';
import 'settings.dart';
import 'theme.dart';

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
    return MaterialApp(
      title: 'Ensaio',
      debugShowCheckedModeBanner: false,
      theme: buildEnsaioTheme(),
      home: LibraryScreen(settings: settings),
    );
  }
}
