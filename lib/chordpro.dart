import 'dart:convert';

enum LineKind {
  lyrics,
  space,
  divider,
  comment,
  chorusComment,
  section,
  fixed,
  inline,
}

enum ChordNotation { original, german }

class SheetLine {
  const SheetLine(
    this.text,
    this.kind, {
    this.chorus = false,
    this.bridge = false,
    this.isTab = false,
  });

  final String text;
  final LineKind kind;
  final bool chorus;

  /// Inside a `{start_of_bridge}` block; drawn with a lighter band than chorus.
  final bool bridge;
  final bool isTab;

  bool get isGap => kind == LineKind.space || kind == LineKind.divider;

  bool get isChorusComment => kind == LineKind.chorusComment;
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

  late final bool hasTabs = lines.any((line) => line.isTab && !line.isGap);

  Iterable<SheetLine> get linesWithoutTabs sync* {
    SheetLine? gap;
    var hasContent = false;
    for (final line in lines) {
      if (line.isTab) continue;
      if (line.isGap) {
        if (hasContent && gap?.kind != LineKind.divider) gap = line;
        continue;
      }
      if (gap != null) yield gap;
      gap = null;
      yield line;
      hasContent = true;
    }
  }

  late final bool germanNotes =
      (key?.startsWith('H') ?? false) ||
      lines.any((line) => _germanH.hasMatch(line.text));

  late final String? firstChord = lines
      .where((line) => line.kind != LineKind.fixed)
      .expand((line) => chordMarker.allMatches(line.text))
      .map((match) => match[1]!.trim())
      .where((name) => _parseChord(name) != null)
      .firstOrNull;

  String formatChord(
    String chord,
    int shift, {
    ChordNotation notation = ChordNotation.original,
  }) => transposeChord(
    chord,
    shift,
    flats: key == null ? null : prefersFlats(key, shift, german: germanNotes),
    german: germanNotes,
    germanDisplay: notation == ChordNotation.german,
  );

  String? transposedKey(int shift) {
    final reference = (key ?? firstChord)?.trim();
    final match = reference == null ? null : _note.firstMatch(reference);
    if (match == null || reference == null) return null;
    final minor = _minorMode.hasMatch(
      reference.substring(match.end).trimLeft(),
    );
    return formatChord('${match[0]}${minor ? 'm' : ''}', shift);
  }

  String? suggestKey(String source) {
    final ending = lines.reversed
        .where(
          (line) =>
              !line.isGap &&
              line.kind != LineKind.comment &&
              line.kind != LineKind.chorusComment,
        )
        .take(2)
        .toList();
    if (ending.length == 2 &&
        ending.every((line) => line.kind == LineKind.lyrics) &&
        _keyDivider.hasMatch(ending[1].text.trim())) {
      final footer = ending.first.text.trim();
      final marker = chordMarker.firstMatch(footer);
      final chord = _parseChord(
        marker != null && marker[0] == footer ? marker[1]!.trim() : footer,
      );
      if (chord != null) return _chordKey(chord);
    }

    final chords = [
      for (final token in sourceChords(source))
        if (_parseChord(token.name) case final chord?) _chordKey(chord),
    ];
    if (chords.isEmpty) return null;

    final harmony = chords
        .map(
          (chord) => (
            pitch: pitchOf(chord, german: germanNotes)!,
            minor: chord.endsWith('m'),
          ),
        )
        .toList();
    final candidates = <({int pitch, bool minor}), String>{};
    final counts = <({int pitch, bool minor}), int>{};
    for (var index = 0; index < chords.length; index++) {
      final chord = harmony[index];
      candidates.putIfAbsent(chord, () => chords[index]);
      counts.update(chord, (count) => count + 1, ifAbsent: () => 1);
    }

    // Reward diatonic chords and give the opening and closing chords extra weight.
    String? best;
    num bestScore = double.negativeInfinity;
    for (final candidate in candidates.keys) {
      final majorDegrees = candidate.minor
          ? _minorMajorDegrees
          : _majorMajorDegrees;
      final minorDegrees = candidate.minor
          ? _minorMinorDegrees
          : _majorMinorDegrees;
      var score = counts[candidate]! * 2;
      if (candidate == harmony.first) score += 3;
      if (candidate == harmony.last) score += 4;
      for (final entry in counts.entries) {
        final degree = (entry.key.pitch - candidate.pitch) % 12;
        final degrees = entry.key.minor ? minorDegrees : majorDegrees;
        score += degrees.contains(degree) ? entry.value : -2 * entry.value;
      }
      if (score > bestScore) {
        bestScore = score;
        best = candidates[candidate];
      }
    }
    return best;
  }

  String transposeSource(String source, int shift) {
    final targetKey = transposedKey(shift);
    if (targetKey == null || shift % 12 == 0) return source;
    final bom = source.startsWith('\uFEFF') ? '\uFEFF' : '';
    final body = bom.isEmpty ? source : source.substring(1);
    var hasKey = false;
    var inGrid = false;
    var inTab = false;

    String transposeMarkers(String value) =>
        value.replaceAllMapped(chordMarker, (match) {
          final chord = match[1]!;
          final name = chord.trim();
          final transposed = formatChord(name, shift);
          return '[${chord.replaceFirst(name, transposed)}]';
        });

    final updated = body.replaceAllMapped(_sourceLine, (lineMatch) {
      final line = lineMatch[0]!;
      if (line.trimLeft().startsWith('#')) return line;
      final keyMatch = _keyDirective.firstMatch(line);
      if (keyMatch != null) {
        hasKey = true;
        final name = keyMatch[2]!;
        final updatedKey = _parseChord(name) == null
            ? targetKey
            : formatChord(name, shift);
        return '${keyMatch[1]}$updatedKey${keyMatch[3]}';
      }
      final directive = _sourceDirective.firstMatch(line)?[1]?.toLowerCase();
      switch (directive) {
        case 'start_of_grid':
        case 'sog':
          inGrid = true;
        case 'end_of_grid':
        case 'eog':
          inGrid = false;
        case 'start_of_tab':
        case 'sot':
          inTab = true;
        case 'end_of_tab':
        case 'eot':
          inTab = false;
        case 'inline':
        case 'c':
        case 'ci':
        case 'cb':
        case 'comment':
        case 'comment_italic':
        case 'comment_box':
          return transposeMarkers(line);
        case null:
          if (inTab) return line;
          if (inGrid) {
            final firstBar = line.indexOf('|');
            final lastBar = line.lastIndexOf('|');
            if (firstBar >= 0 && lastBar > firstBar) {
              final measures = line.substring(firstBar, lastBar);
              final transposed = measures.replaceAllMapped(_gridToken, (token) {
                if (token[1] == null) return token[0]!;
                return '${token[1]}${formatChord(token[2]!, shift)}';
              });
              return '${line.substring(0, firstBar)}${transposeMarkers(transposed)}${line.substring(lastBar)}';
            }
          }
          return transposeMarkers(line);
      }
      return line;
    });
    return hasKey ? '$bom$updated' : _prependKey(bom, updated, targetKey);
  }

  String? keyLabel(
    int shift, {
    ChordNotation notation = ChordNotation.original,
  }) {
    final original = key;
    if (original != null) {
      return formatChord(original, shift, notation: notation);
    }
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
    var bridge = false;
    var fixed = false;
    var inTab = false;
    var blankRows = 0;
    final lastChorus = <SheetLine>[];
    void addLine(SheetLine line) {
      if (inTab) {
        line = SheetLine(
          line.text,
          line.kind,
          chorus: line.chorus,
          bridge: line.bridge,
          isTab: true,
        );
      } else if (bridge && !line.chorus && !line.bridge) {
        line = SheetLine(line.text, line.kind, bridge: true);
      }
      lines.add(line);
      if (chorus && line.chorus) lastChorus.add(line);
    }

    void addBlankRows() {
      if (blankRows == 0) return;
      final kind = blankRows >= 2 && !fixed ? LineKind.divider : LineKind.space;
      blankRows = 0;
      final previous = lines.lastOrNull;
      if (previous == null) return;
      if (previous.isGap) {
        if (previous.kind == LineKind.divider || kind == LineKind.space) return;
        lines.removeLast();
        if (identical(lastChorus.lastOrNull, previous)) lastChorus.removeLast();
      }
      addLine(SheetLine('', kind, chorus: chorus));
    }

    void separateChoruses() {
      if (lines.lastOrNull?.chorus == true) {
        lines.add(const SheetLine('', LineKind.space));
      }
    }

    void addChorusLabel(String value) {
      if (value.isNotEmpty && value.trim().toLowerCase() != 'chorus') {
        lines.add(SheetLine(value, LineKind.section, chorus: true));
      }
    }

    for (final raw in const LineSplitter().convert(
      source.replaceFirst('\uFEFF', ''),
    )) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        blankRows++;
        continue;
      }
      addBlankRows();
      if (trimmed.startsWith('#')) continue;
      final match = _directive.firstMatch(trimmed);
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
            if (value.isNotEmpty && !_genericSection.hasMatch(value)) {
              final kind = _chorusCue.hasMatch(value)
                  ? LineKind.chorusComment
                  : LineKind.comment;
              addLine(SheetLine(value, kind, chorus: chorus));
            }
          case 'inline':
            addLine(SheetLine(value, LineKind.inline, chorus: chorus));
          case 'soc':
          case 'start_of_chorus':
            separateChoruses();
            chorus = true;
            lastChorus.clear();
            addChorusLabel(value);
          case 'eoc':
          case 'end_of_chorus':
            chorus = false;
            if (lines.lastOrNull?.isGap == true && lines.last.chorus) {
              final gap = lines.removeLast();
              lines.add(SheetLine('', gap.kind));
            }
            while (lastChorus.lastOrNull?.isGap == true) {
              lastChorus.removeLast();
            }
          case 'chorus':
            separateChoruses();
            if (lastChorus.isEmpty) {
              lines.add(
                const SheetLine(
                  'Repeat refrain',
                  LineKind.section,
                  chorus: true,
                ),
              );
            } else {
              addChorusLabel(value);
              lines.addAll(lastChorus.skipWhile((line) => line.isGap));
            }
          case 'sot':
          case 'start_of_tab':
            // Separate tab staves written as consecutive blocks.
            if (lines.lastOrNull case final previous?
                when !previous.isGap && previous.kind != LineKind.section) {
              lines.add(
                SheetLine(
                  '',
                  LineKind.space,
                  chorus: chorus,
                  bridge: bridge,
                  isTab: previous.isTab,
                ),
              );
            }
            inTab = true;
            fixed = true;
          case 'sog':
          case 'start_of_grid':
            inTab = false;
            fixed = true;
          case 'eot':
          case 'end_of_tab':
          case 'eog':
          case 'end_of_grid':
            inTab = false;
            fixed = false;
          case 'sob':
          case 'start_of_bridge':
            bridge = !chorus;
            if (value.isNotEmpty && !_genericSection.hasMatch(value)) {
              addLine(SheetLine(value, LineKind.section, chorus: chorus));
            }
          case 'eob':
          case 'end_of_bridge':
            bridge = false;
            if (lines.lastOrNull case final gap? when gap.isGap && gap.bridge) {
              lines
                ..removeLast()
                ..add(SheetLine('', gap.kind));
            }
          case 'sov':
          case 'start_of_verse':
          case 'start_of_part':
            if (value.isNotEmpty && !_genericSection.hasMatch(value)) {
              addLine(SheetLine(value, LineKind.section, chorus: chorus));
            }
          case 'new_page':
          case 'np':
          case 'column_break':
          case 'colb':
            lines.add(const SheetLine('', LineKind.space));
        }
        continue;
      }
      if (!fixed) {
        final label = trimmed.startsWith('[') && trimmed.endsWith(']')
            ? trimmed.substring(1, trimmed.length - 1).trim()
            : trimmed;
        if (_genericSection.hasMatch(label)) continue;
      }
      addLine(
        SheetLine(
          fixed ? raw.replaceAll('\t', '    ') : raw.trimRight(),
          fixed ? LineKind.fixed : LineKind.lyrics,
          chorus: chorus,
        ),
      );
    }
    while (lines.lastOrNull?.isGap == true) {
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
const _solfege = {
  'A': 'LA',
  'B': 'SI',
  'C': 'DO',
  'D': 'RE',
  'E': 'MI',
  'F': 'FA',
  'G': 'SOL',
};
const _rootPattern = r'(?:SOL|DO|RE|MI|FA|LA|SI|Sol|Do|Re|Mi|Fa|La|Si|[A-H])';
const _accidental = r'[#b♯♭]?';
final _note = RegExp('^($_rootPattern)($_accidental)');
final _chord = RegExp('^($_rootPattern$_accidental)([^/]*)(.*)\$');
final _suffix = RegExp(
  r'^(?:(?:minor|major|maj|min|dim|aug|sus|omit|add|alt|no|m|M|o)|[0-9 #b♯♭+°øΔ(),−-])*$',
);
final _slashParts = RegExp(
  '^(?:/(?:$_rootPattern$_accidental|[0-9]+[+#b−-]?))+\$',
);
final _bass = RegExp('/($_rootPattern$_accidental)(?=\$|/)');
final _minorMode = RegExp(r'^m(?!aj)');
final _chorusCue = RegExp(r'^chorus\b', caseSensitive: false);
final _genericSection = RegExp(
  r'^(?:verse|bridge)(?:\s+(?:\d+|[ivxlcdm]+))?\s*:?$',
  caseSensitive: false,
);
final _sourceLine = RegExp(r'[^\r\n]+');
final _sourceNewline = RegExp(r'\r\n|\n|\r');
final _directive = RegExp(r'^\{\s*([^:}\s]+)\s*(?::\s*(.*?))?\s*\}$');
final _sourceDirective = RegExp(r'^\s*\{\s*([^:}\s]+)');
final _keyDirective = RegExp(
  r'^(\s*\{\s*key\s*:\s*)([^}]*?)(\s*\}\s*)$',
  caseSensitive: false,
);
final _bareKeyDirective = RegExp(
  r'^\s*\{\s*key\s*\}\s*$',
  caseSensitive: false,
);
final _keyName = RegExp(
  '^$_rootPattern$_accidental(?:m|min|minor|M|maj|major)?\$',
);
final _keyDivider = RegExp(r'^-{3,}$');
const _majorMajorDegrees = {0, 5, 7};
const _majorMinorDegrees = {2, 4, 9};
const _minorMajorDegrees = {3, 7, 8, 10};
const _minorMinorDegrees = {0, 5, 7};
final _gridToken = RegExp(r'\[[^\[\]]+\]|([\s|])([^|\s\[\]]+)(?=[\s|]|$)');
final _germanH = RegExp(r'\[H(?:[m#b♯♭0-9+°øΔ/]|\])|/H(?:[b#♯♭/]|\])');
final chordMarker = RegExp(r'\[([^\[\]]+)\]');

final _chordWhitespace = RegExp(r'\s');
final _repeatMarker = RegExp(
  r'^\(?\s*(?:[x×]\s*\d+|\d+\s*[x×])\s*\)?$',
  caseSensitive: false,
);

/// Whether [text] is a chord-only run followed by a repeat count, such as
/// `[A] [D] x3`, `[A] [D] 3x` or `[A] [D] (x3)`. Such lines render the count
/// on the chord row instead of as a lyric beneath it.
bool isChordRepeatLine(String text) {
  final matches = chordMarker.allMatches(text);
  if (matches.isEmpty) return false;
  final last = matches.last;
  if (text
      .substring(0, last.start)
      .replaceAll(chordMarker, '')
      .trim()
      .isNotEmpty) {
    return false;
  }
  return _repeatMarker.hasMatch(text.substring(last.end).trim());
}

/// Chords keep their original lyric offsets, but only move lyrics at a word
/// boundary when extra space is needed.
List<({String text, List<({String name, int offset})> chords})> chordedLyrics(
  String source,
) {
  final lyrics = source.replaceAll(chordMarker, '');
  final anchors = <int, List<({String name, int offset})>>{};
  var removed = 0;
  for (final match in chordMarker.allMatches(source)) {
    final offset = match.start - removed;
    var anchor = offset;
    if (offset < lyrics.length && !_chordWhitespace.hasMatch(lyrics[offset])) {
      while (anchor > 0 && !_chordWhitespace.hasMatch(lyrics[anchor - 1])) {
        anchor--;
      }
    }
    (anchors[anchor] ??= []).add((name: match[1]!, offset: offset - anchor));
    removed += match.end - match.start;
  }
  final starts = {0, ...anchors.keys}.toList();
  return [
    for (var index = 0; index < starts.length; index++)
      (
        text: lyrics.substring(
          starts[index],
          index + 1 < starts.length ? starts[index + 1] : lyrics.length,
        ),
        chords: anchors[starts[index]] ?? const [],
      ),
  ];
}

typedef SourceChord = ({String name, int start, int end, bool bracketed});

Iterable<SourceChord> sourceChords(String source) sync* {
  var inTab = false;
  var inGrid = false;
  for (final lineMatch in _sourceLine.allMatches(source)) {
    final line = lineMatch[0]!;
    final trimmed = line.trim();
    if (trimmed.startsWith('#')) continue;
    final directive = _directive.firstMatch(trimmed)?[1]?.toLowerCase();
    switch (directive) {
      case 'start_of_tab':
      case 'sot':
        inTab = true;
        continue;
      case 'end_of_tab':
      case 'eot':
        inTab = false;
        continue;
      case 'start_of_grid':
      case 'sog':
        inGrid = true;
        continue;
      case 'end_of_grid':
      case 'eog':
        inGrid = false;
        continue;
      case 'inline':
      case 'c':
      case 'ci':
      case 'cb':
      case 'comment':
      case 'comment_italic':
      case 'comment_box':
        break;
      case null:
        if (inTab) continue;
        final marker = chordMarker.firstMatch(trimmed);
        if (!inGrid &&
            marker != null &&
            marker[0] == trimmed &&
            _genericSection.hasMatch(marker[1]!.trim())) {
          continue;
        }
      default:
        continue;
    }

    final firstBar = line.indexOf('|');
    final lastBar = line.lastIndexOf('|');
    if (directive == null && inGrid && firstBar >= 0 && firstBar < lastBar) {
      for (final token in _gridToken.allMatches(
        line.substring(firstBar, lastBar),
      )) {
        final name = token[2];
        if (name == null || !isChordSymbol(name)) continue;
        yield (
          name: name,
          start: lineMatch.start + firstBar + token.start + 1,
          end: lineMatch.start + firstBar + token.end,
          bracketed: false,
        );
      }
    }
    for (final marker in chordMarker.allMatches(line)) {
      final name = marker[1]!.trim();
      if (name.isEmpty) continue;
      yield (
        name: name,
        start: lineMatch.start + marker.start,
        end: lineMatch.start + marker.end,
        bracketed: true,
      );
    }
  }
}

int? pitchOf(String? value, {bool german = false}) {
  final match = value == null ? null : _note.firstMatch(value);
  if (match == null) return null;
  final accidental = match[2];
  final name = match[1]!;
  final letter = name.length == 1
      ? name
      : _solfege.entries
            .firstWhere((entry) => entry.value == name.toUpperCase())
            .key;
  final root = german && name == 'B' ? 10 : _roots[letter]!;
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
  final root = _note.firstMatch(key!)!;
  final minor = _minorMode.hasMatch(key.substring(root.end).trimLeft());
  final majorPitch = (pitch + shift + (minor ? 3 : 0)) % 12;
  return {1, 3, 5, 8, 10}.contains(majorPitch) ||
      majorPitch == 6 && (key.contains('b') || key.contains('♭'));
}

String noteName(int pitch, {required bool flats, bool german = false}) {
  if (german && pitch == 10) return 'B';
  if (german && pitch == 11) return 'H';
  return (flats ? flatNotes : sharpNotes)[pitch];
}

RegExpMatch? _parseChord(String chord) {
  final match = _chord.firstMatch(chord);
  if (match == null || !_suffix.hasMatch(match[2]!)) return null;
  final slash = match[3]!;
  return slash.isEmpty || _slashParts.hasMatch(slash) ? match : null;
}

bool isChordSymbol(String value) => _parseChord(value) != null;

bool isKeyName(String value) => _keyName.hasMatch(value);

String _chordKey(RegExpMatch chord) =>
    '${chord[1]}${_minorMode.hasMatch(chord[2]!.trimLeft()) ? 'm' : ''}';

String _prependKey(String bom, String source, String key) {
  final newline = _sourceNewline.firstMatch(source)?.group(0) ?? '\n';
  return '$bom{key: $key}$newline$source';
}

String setSourceKey(String source, String key) {
  final bom = source.startsWith('\uFEFF') ? '\uFEFF' : '';
  final body = source.substring(bom.length);
  var hasKey = false;
  final updated = body.replaceAllMapped(_sourceLine, (match) {
    final line = match[0]!;
    final directive = _keyDirective.firstMatch(line);
    if (directive != null) {
      hasKey = true;
      return '${directive[1]}$key${directive[3]}';
    }
    if (_bareKeyDirective.hasMatch(line)) {
      hasKey = true;
      return line.replaceFirst('}', ': $key}');
    }
    return line;
  });
  return hasKey ? '$bom$updated' : _prependKey(bom, body, key);
}

String transposeChord(
  String chord,
  int shift, {
  bool? flats,
  bool german = false,
  bool germanDisplay = false,
}) {
  final unchangedPitch = shift % 12 == 0;
  if (unchangedPitch && !germanDisplay) return chord;
  final matched = _parseChord(chord);
  if (matched == null) return chord;
  final suffix = matched[2]!;
  final slash = matched[3]!;
  final root = matched[1]!;
  final useFlats = flats ?? (root.endsWith('b') || root.endsWith('♭'));
  String transpose(String note) {
    if (unchangedPitch) {
      return switch (note) {
        'Bb' || 'B♭' => 'B',
        'B' when !german => 'H',
        _ => note,
      };
    }
    final name = _note.firstMatch(note)![1]!;
    final solfege = name.length > 1;
    final pitch = (pitchOf(note, german: german)! + shift) % 12;
    final rotated = noteName(
      pitch,
      flats: useFlats,
      german: (german || germanDisplay) && !solfege,
    );
    if (!solfege) return rotated;
    final spelling = _solfege[rotated[0]]!;
    return '${name == name.toUpperCase() ? spelling : spelling[0] + spelling.substring(1).toLowerCase()}${rotated.substring(1)}';
  }

  return '${transpose(root)}$suffix${slash.replaceAllMapped(_bass, (bass) => '/${transpose(bass[1]!)}')}';
}
