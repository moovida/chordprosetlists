import 'dart:convert';

enum LineKind { lyrics, space, comment, section, fixed, inline }

class SheetLine {
  const SheetLine(this.text, this.kind, {this.chorus = false});

  final String text;
  final LineKind kind;
  final bool chorus;
}

class Song {
  Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.key,
    required this.lines,
    required this.tags,
    this.capo,
    this.subtitle = '',
  });

  final String id;
  final String title;
  final String artist;
  final String subtitle;
  final String? key;
  final String? capo;
  final List<SheetLine> lines;
  final List<String> tags;

  late final bool germanNotes =
      (key?.startsWith('H') ?? false) ||
      lines.any((line) => _germanH.hasMatch(line.text));

  late final String? firstChord = lines
      .where((line) => line.kind != LineKind.fixed)
      .expand((line) => chordMarker.allMatches(line.text))
      .map((match) => match[1]!)
      .where((name) {
        final chord = _chord.firstMatch(name);
        return chord != null && _suffix.hasMatch(chord[2]!);
      })
      .firstOrNull;

  String formatChord(String chord, int shift) => transposeChord(
    chord,
    shift,
    flats: key == null ? null : prefersFlats(key, shift, german: germanNotes),
    german: germanNotes,
  );

  String? keyLabel(int shift) {
    final original = key;
    if (original != null) return formatChord(original, shift);
    return shift == 0 ? null : '${shift > 0 ? '+' : ''}$shift';
  }

  String get filename => id.split('/').last;
  late final String searchText = '$title $artist $filename ${tags.join(' ')}'
      .toLowerCase();

  factory Song.parse(String id, String source) {
    var title = stem(id).replaceAll('_', ' ');
    var artist = '';
    var subtitle = '';
    String? key;
    String? capo;
    final lines = <SheetLine>[];
    final tags = <String>[];
    var chorus = false;
    var fixed = false;
    final directive = RegExp(r'^\{\s*([^:}\s]+)\s*(?::\s*(.*?))?\s*\}$');
    final lastChorus = <SheetLine>[];
    for (final raw in const LineSplitter().convert(
      source.replaceFirst('\uFEFF', ''),
    )) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('#')) continue;
      final match = directive.firstMatch(trimmed);
      if (match != null) {
        final value = match[2] ?? '';
        switch (match[1]!.toLowerCase()) {
          case 'title':
          case 't':
            if (value.isNotEmpty) title = value;
          case 'artist':
            artist = value.isEmpty ? artist : value;
          case 'subtitle':
          case 'st':
            if (subtitle.isEmpty) subtitle = value;
          case 'key':
            key = value.isEmpty ? null : value;
          case 'capo':
            capo = value.isEmpty ? null : value;
          case 'tag':
          case 'tags':
            tags.add(value);
          case 'c':
          case 'ci':
          case 'cb':
          case 'comment':
          case 'comment_italic':
          case 'comment_box':
            if (value.isNotEmpty) {
              lines.add(SheetLine(value, LineKind.comment, chorus: chorus));
            }
          case 'inline':
            lines.add(SheetLine(value, LineKind.inline, chorus: chorus));
          case 'soc':
          case 'start_of_chorus':
            chorus = true;
            lastChorus.clear();
            lines.add(
              SheetLine(
                value.isEmpty ? 'Chorus' : value,
                LineKind.section,
                chorus: true,
              ),
            );
          case 'eoc':
          case 'end_of_chorus':
            chorus = false;
          case 'chorus':
            if (lastChorus.isEmpty) {
              lines.add(
                const SheetLine(
                  'Repeat chorus',
                  LineKind.section,
                  chorus: true,
                ),
              );
            } else {
              lines.add(
                SheetLine(
                  value.isEmpty ? 'Chorus' : value,
                  LineKind.section,
                  chorus: true,
                ),
              );
              lines.addAll(lastChorus);
            }
          case 'sot':
          case 'start_of_tab':
          case 'start_of_grid':
            fixed = true;
          case 'eot':
          case 'end_of_tab':
          case 'end_of_grid':
            fixed = false;
          case 'sov':
          case 'start_of_verse':
          case 'start_of_bridge':
          case 'start_of_part':
            if (value.isNotEmpty || match[1] == 'start_of_bridge') {
              lines.add(
                SheetLine(value.isEmpty ? 'Bridge' : value, LineKind.section),
              );
            }
          case 'new_page':
          case 'np':
          case 'column_break':
          case 'colb':
            lines.add(const SheetLine('', LineKind.space));
        }
        continue;
      }
      final line = SheetLine(
        fixed ? raw.replaceAll('\t', '    ') : raw.trimRight(),
        trimmed.isEmpty
            ? LineKind.space
            : fixed
            ? LineKind.fixed
            : LineKind.lyrics,
        chorus: chorus,
      );
      if (line.kind != LineKind.space ||
          lines.isNotEmpty && lines.last.kind != LineKind.space) {
        lines.add(line);
        if (chorus) lastChorus.add(line);
      }
    }
    while (lines.isNotEmpty && lines.last.kind == LineKind.space) {
      lines.removeLast();
    }
    return Song(
      id: id,
      title: title,
      artist: artist.isEmpty ? subtitle : artist,
      subtitle: subtitle,
      key: key,
      lines: lines,
      tags: tags,
      capo: capo,
    );
  }
}

String stem(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

bool isSong(String path) => RegExp(
  r'\.(pro|cho|chopro|chordpro|crd|chord)$',
  caseSensitive: false,
).hasMatch(path);
bool isSetlist(String path) => path.toLowerCase().endsWith('.lst');

String decodeSong(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

const sharpNotes = [
  'C',
  'C#',
  'D',
  'D#',
  'E',
  'F',
  'F#',
  'G',
  'G#',
  'A',
  'A#',
  'B',
];
const flatNotes = [
  'C',
  'Db',
  'D',
  'Eb',
  'E',
  'F',
  'Gb',
  'G',
  'Ab',
  'A',
  'Bb',
  'B',
];
const _roots = {
  'C': 0,
  'D': 2,
  'E': 4,
  'F': 5,
  'G': 7,
  'A': 9,
  'B': 11,
  'H': 11,
};
final _note = RegExp(r'^([A-H])([#b♯♭]?)');
final _chord = RegExp(r'^([A-H][#b♯♭]?)([^/]*)(.*)$');
final _suffix = RegExp(
  r'^(?:(?:minor|major|maj|min|dim|aug|sus|omit|add|alt|no|m|M|o)|[0-9 #b♯♭+°øΔ(),−-])*$',
);
final _bass = RegExp(r'/([A-H][#b♯♭]?)(?=$|/)');
final _germanH = RegExp(r'\[H(?:[m#b♯♭0-9+°øΔ/]|\])|/H(?:[b#♯♭/]|\])');
final chordMarker = RegExp(r'\[([^\[\]]+)\]');

int? pitchOf(String? value, {bool german = false}) {
  final match = value == null ? null : _note.firstMatch(value);
  if (match == null) return null;
  final accidental = match[2];
  final root = german && match[1] == 'B' ? 10 : _roots[match[1]]!;
  return (root +
          switch (accidental) {
            '#' || '♯' => 1,
            'b' || '♭' => -1,
            _ => 0,
          }) %
      12;
}

bool prefersFlats(String? key, int shift, {bool german = false}) {
  final pitch = pitchOf(key, german: german);
  if (pitch == null) return false;
  final minor = RegExp(
    r'^[A-H][#b♯♭]?m(?!aj)',
    caseSensitive: true,
  ).hasMatch(key!);
  final majorPitch = (pitch + shift + (minor ? 3 : 0)) % 12;
  return {1, 3, 5, 8, 10}.contains(majorPitch) ||
      majorPitch == 6 && (key.contains('b') || key.contains('♭'));
}

String noteName(int pitch, {required bool flats, bool german = false}) {
  if (german && pitch == 10) return 'B';
  if (german && pitch == 11) return 'H';
  return (flats ? flatNotes : sharpNotes)[pitch];
}

String transposeChord(
  String chord,
  int shift, {
  bool? flats,
  bool german = false,
}) {
  if (shift % 12 == 0) return chord;
  final matched = _chord.firstMatch(chord);
  if (matched == null) return chord;
  final suffix = matched[2]!;
  final slash = matched[3]!;
  if (!_suffix.hasMatch(suffix) ||
      slash.isNotEmpty &&
          !RegExp(r'^(?:/(?:[A-H][#b♯♭]?|\d+))+$').hasMatch(slash)) {
    return chord;
  }
  final root = matched[1]!;
  final useFlats = flats ?? (root.endsWith('b') || root.endsWith('♭'));
  String transpose(String note) => noteName(
    (pitchOf(note, german: german)! + shift) % 12,
    flats: useFlats,
    german: german,
  );
  return '${transpose(root)}$suffix${slash.replaceAllMapped(_bass, (bass) => '/${transpose(bass[1]!)}')}';
}
