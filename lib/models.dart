class KeyInfo {
  final String tonic;
  final String mode;
  final String name;
  final double confidence;

  KeyInfo({required this.tonic, required this.mode, required this.name, required this.confidence});

  factory KeyInfo.fromJson(Map<String, dynamic> j) => KeyInfo(
        tonic: j['tonic'] as String,
        mode: j['mode'] as String,
        name: j['name'] as String,
        confidence: (j['confidence'] as num).toDouble(),
      );
}

class ChordSegment {
  final double start;
  final double end;
  final String chord;

  ChordSegment({required this.start, required this.end, required this.chord});

  factory ChordSegment.fromJson(Map<String, dynamic> j) => ChordSegment(
        start: (j['start'] as num).toDouble(),
        end: (j['end'] as num).toDouble(),
        chord: j['chord'] as String,
      );
}

class Analysis {
  final double duration;
  final double bpm;
  final List<double> beats;
  final KeyInfo key;
  final List<ChordSegment> chords;

  Analysis({
    required this.duration,
    required this.bpm,
    required this.beats,
    required this.key,
    required this.chords,
  });

  factory Analysis.fromJson(Map<String, dynamic> j) => Analysis(
        duration: (j['duration'] as num).toDouble(),
        bpm: (j['bpm'] as num).toDouble(),
        beats: (j['beats'] as List).map((e) => (e as num).toDouble()).toList(),
        key: KeyInfo.fromJson(j['key'] as Map<String, dynamic>),
        chords: (j['chords'] as List)
            .map((e) => ChordSegment.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  /// Índice do acorde que toca em [seconds] (busca binária), ou -1.
  int chordIndexAt(double seconds) {
    var lo = 0;
    var hi = chords.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = chords[mid];
      if (seconds < c.start) {
        hi = mid - 1;
      } else if (seconds >= c.end) {
        lo = mid + 1;
      } else {
        return mid;
      }
    }
    return -1;
  }
}

class Take {
  final String id;
  final String name;
  final String? instrument;
  final double offset;

  Take({required this.id, required this.name, this.instrument, required this.offset});

  factory Take.fromJson(Map<String, dynamic> j) => Take(
        id: j['id'] as String,
        name: j['name'] as String,
        instrument: j['instrument'] as String?,
        offset: (j['offset'] as num?)?.toDouble() ?? 0,
      );
}

class Song {
  final String id;
  final String title;
  final String status; // queued | processing | done | error
  final String? stage;
  final String? error;
  final double? duration;
  final List<String> stems;
  final Analysis? analysis;
  final double? bpm;
  final String? keyName;
  final List<Take> takes;
  final bool separate;

  Song({
    required this.id,
    required this.title,
    required this.status,
    this.stage,
    this.error,
    this.duration,
    required this.stems,
    this.analysis,
    this.bpm,
    this.keyName,
    this.takes = const [],
    this.separate = true,
  });

  Take? takeById(String id) {
    for (final t in takes) {
      if (t.id == id) return t;
    }
    return null;
  }

  bool isTake(String stem) => stem.startsWith('take_');

  bool get isDone => status == 'done';
  bool get isBusy => status == 'queued' || status == 'processing';
  bool get hasError => status == 'error';

  factory Song.fromJson(Map<String, dynamic> j) {
    final analysis = j['analysis'] == null ? null : Analysis.fromJson(j['analysis'] as Map<String, dynamic>);
    return Song(
      id: j['id'] as String,
      title: j['title'] as String,
      status: j['status'] as String,
      stage: j['stage'] as String?,
      error: j['error'] as String?,
      duration: (j['duration'] as num?)?.toDouble(),
      stems: ((j['stems'] as List?) ?? const []).cast<String>(),
      analysis: analysis,
      bpm: (j['bpm'] as num?)?.toDouble() ?? analysis?.bpm,
      keyName: (j['key'] as String?) ?? analysis?.key.name,
      takes: ((j['takes'] as List?) ?? const [])
          .map((e) => Take.fromJson(e as Map<String, dynamic>))
          .toList(),
      separate: (j['separate'] as bool?) ?? true,
    );
  }
}
