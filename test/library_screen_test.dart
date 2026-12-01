import 'dart:async';
import 'dart:convert';

import 'package:ensaio/main.dart';
import 'package:ensaio/screens/library_screen.dart';
import 'package:ensaio/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('a biblioteca mantém ações e dados em uma tela estreita', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final settings = AppSettings();
    addTearDown(settings.dispose);
    const title = 'Música com um título comprido para a biblioteca';

    await http.runWithClient(() async {
      await tester.pumpWidget(EnsaioApp(settings: settings));
      await tester.pumpAndSettle();

      expect(find.text('Adicionar música'), findsOneWidget);
      expect(find.text('Gravar ideia'), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.textContaining('Tom Am'), findsOneWidget);
      expect(find.textContaining('120 BPM'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Opções de $title'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir música'), findsOneWidget);
    },
        () => MockClient((_) async => http.Response(
              jsonEncode([
                {'id': 'demo', 'title': title, 'status': 'done', 'key': 'Am', 'bpm': 120, 'duration': 203},
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )));
  });

  testWidgets('a biblioteca sai do carregamento e permite tentar de novo', (
    tester,
  ) async {
    final stalled = Completer<http.Response>();
    var requests = 0;
    final settings = AppSettings();
    addTearDown(settings.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: LibraryScreen(settings: settings)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('O servidor não respondeu a tempo.'), findsOneWidget);

      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nenhuma música ainda.'), findsOneWidget);
      expect(requests, 2);
    },
        () => MockClient((_) async {
              requests++;
              if (requests == 1) return stalled.future;
              return http.Response('[]', 200);
            }));
  });
}
