const _sharps = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const _flats = ['C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'];

final _rootRe = RegExp(r'^([A-G])([#b]?)(.*)$');

int? noteIndex(String note) {
  final i = _sharps.indexOf(note);
  if (i >= 0) return i;
  final j = _flats.indexOf(note);
  return j >= 0 ? j : null;
}

/// Tons que costumam ser escritos com bemol.
bool prefersFlats(String keyName) {
  const flatKeys = {'F', 'Bb', 'Eb', 'Ab', 'Db', 'Dm', 'Gm', 'Cm', 'Fm', 'Bbm', 'Ebm'};
  return flatKeys.contains(keyName);
}

/// Transpõe um acorde como "C#m7" ou "G/B" em [semitones]. "N" (sem acorde) passa direto.
String transposeChord(String chord, int semitones, {bool flats = false}) {
  if (chord == 'N' || (semitones == 0 && !flats)) return chord;
  final parts = chord.split('/');
  final out = parts.map((p) {
    final m = _rootRe.firstMatch(p);
    if (m == null) return p;
    final idx = noteIndex(m.group(1)! + m.group(2)!);
    if (idx == null) return p;
    final n = (idx + semitones) % 12;
    final names = flats ? _flats : _sharps;
    return names[n < 0 ? n + 12 : n] + m.group(3)!;
  });
  return out.join('/');
}

/// Nome do tom depois de transpor, já com a grafia (sustenido/bemol) adequada.
String transposeKey(String keyName, int semitones) {
  final sharp = transposeChord(keyName, semitones);
  final flat = transposeChord(keyName, semitones, flats: true);
  return prefersFlats(flat) ? flat : sharp;
}

const stemLabels = {
  'vocals': 'Voz',
  'drums': 'Bateria',
  'bass': 'Baixo',
  'guitar': 'Guitarra',
  'piano': 'Piano',
  'other': 'Outros',
  'mix': 'Mix',
};

String stemLabel(String stem) => stemLabels[stem] ?? stem;
