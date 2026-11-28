import 'package:flutter_test/flutter_test.dart';
import 'package:ensaio/models.dart';
import 'package:ensaio/music/chords.dart';

void main() {
  group('transposeChord', () {
    test('sobe e desce semitons', () {
      expect(transposeChord('C', 2), 'D');
      expect(transposeChord('Am', 3), 'Cm');
      expect(transposeChord('B', 1), 'C');
      expect(transposeChord('C', -1), 'B');
      expect(transposeChord('F#m', -6), 'Cm');
    });

    test('mantém sufixo e baixo invertido', () {
      expect(transposeChord('G7', 2), 'A7');
      expect(transposeChord('C/E', 2), 'D/F#');
    });

    test('usa bemol quando pedido', () {
      expect(transposeChord('C', 1, flats: true), 'Db');
      expect(transposeChord('A#', 0, flats: true), 'Bb');
    });

    test('sem acorde passa direto', () {
      expect(transposeChord('N', 5), 'N');
    });
  });

  test('transposeKey escolhe a grafia comum', () {
    expect(transposeKey('C', 5), 'F');
    expect(transposeKey('C', 10), 'Bb');
    expect(transposeKey('G', 1), 'Ab');
    expect(transposeKey('E', 2), 'F#');
    expect(transposeKey('Am', 5), 'Dm');
  });

  test('chordIndexAt encontra o acorde pela posição', () {
    final a = Analysis(
      duration: 6,
      bpm: 120,
      beats: const [],
      key: KeyInfo(tonic: 'C', mode: 'major', name: 'C', confidence: 1),
      chords: [
        ChordSegment(start: 0, end: 2, chord: 'C'),
        ChordSegment(start: 2, end: 4, chord: 'G'),
        ChordSegment(start: 4, end: 6, chord: 'Am'),
      ],
    );
    expect(a.chordIndexAt(0), 0);
    expect(a.chordIndexAt(2.5), 1);
    expect(a.chordIndexAt(5.9), 2);
    expect(a.chordIndexAt(7), -1);
  });
}
