import 'dart:convert';

import 'chordpro.dart';

final _words = RegExp(r'[^\s]+');
final _section = RegExp(
  r'^(intro|verse|pre[- ]?chorus|chorus|refrain|bridge|solo|interlude|outro|instrumental)'
  r'(?:\s*\d+)?\s*:?$',
  caseSensitive: false,
);
final _metadata = RegExp(
  r'^\s*\{\s*(title|t|artist|author|subtitle|st)\s*:\s*(.*?)\s*\}\s*$',
  caseSensitive: false,
);
final _pageMetadata = RegExp(
  r'^\s*(title|artist|author|subtitle)\s*:\s*(.+?)\s*$',
  caseSensitive: false,
);
final _pageByline = RegExp(
  r'^(.+?)\s+(?:guitar\s+)?chords\s+by\s+(.+)$',
  caseSensitive: false,
);
final _pageTitle = RegExp(
  r'^(.+?)\s+(?:guitar\s+)?chords$',
  caseSensitive: false,
);
final _artistByline = RegExp(r'^by\s+(.+)$', caseSensitive: false);
final _block = RegExp(
  r'^\s*\{\s*(sot|eot|sog|eog|start_of_tab|end_of_tab|start_of_grid|end_of_grid)\s*[:}]',
  caseSensitive: false,
);
final _tabLine = RegExp(
  r'^\s*(?:[A-Ha-h](?:[#b♯♭])?[1-7]?|[1-7])?\s*[|│]'
  r'(?=[^\r\n]*(?:\d|[-–—=].*[-–—=]))'
  r'[0-9|│\s–—=xXhHpPbBrRsSvVtT~^/\\().*+<>-]+$',
);
final _tabHeading = RegExp(
  r'^\[?(?:(?:guitar|bass|intro|outro|solo|riff)\s+)?(?:tab(?:s|lature)?)\]?:?$',
  caseSensitive: false,
);
final _pageClutter = RegExp(
  r'^(?:ultimate[- ]guitar(?:\.com)?|guitar chords|log in|sign (?:in|up)|'
  r'print (?:chart|this tab)|download (?:pdf|the app)|get the app|'
  r'add to favou?rites|autoscroll|listen to backing track|view official tab|'
  r'more versions|submit corrections|was this info helpful\?|'
  r'we have an official .+ tab made by our professional guitarists\.?|'
  r'\d[\d,. ]* (?:views?|votes?|ratings?)|https?://\S+)$',
  caseSensitive: false,
);

Uri chordChartSearch(String title, String artist) =>
    Uri.https('www.google.com', '/search', {
      'q': [
        title.trim(),
        artist.trim(),
        'chords',
      ].where((part) => part.isNotEmpty).join(' '),
    });

String? bestChordChart(
  List<String> candidates, {
  required String title,
  required String artist,
}) {
  String? best;
  var bestCount = 0;
  for (final candidate in candidates) {
    try {
      final chart = convertChordChart(
        title: title,
        artist: artist,
        text: candidate,
      );
      final count = chordMarker
          .allMatches(chart)
          .where((marker) => _isChord(marker[1]!.trim()))
          .length;
      if (best == null ||
          count > bestCount ||
          (count == bestCount && chart.length < best.length)) {
        best = chart;
        bestCount = count;
      }
    } on FormatException {
      continue;
    }
  }
  return best;
}

String convertChordChart({
  required String title,
  required String artist,
  required String text,
}) {
  final cleaned = _cleanChart(text, title: title, artist: artist);
  final lines = cleaned.lines;
  final result = <String>[
    '{title: ${_directiveValue(cleaned.title)}}',
    if (cleaned.artist.isNotEmpty)
      '{subtitle: ${_directiveValue(cleaned.artist)}}',
  ];
  var generatedChorus = false;
  var grid = false;
  var foundChords = false;
  for (var index = 0; index < lines.length; index++) {
    final raw = lines[index];
    switch (_block.firstMatch(raw)?[1]?.toLowerCase()) {
      case 'sog':
      case 'start_of_grid':
        grid = true;
        result.add(raw);
        continue;
      case 'eog':
      case 'end_of_grid':
        grid = false;
        result.add(raw);
        continue;
    }
    if (grid) {
      result.add(raw);
      foundChords = foundChords || _gridHasChords(raw);
      continue;
    }
    final heading = _sectionHeading(raw);
    if (heading != null) {
      if (generatedChorus) result.add('{end_of_chorus}');
      generatedChorus = heading.startsChorus;
      if (generatedChorus) result.add('{start_of_chorus}');
      result.add('{comment: ${heading.text}}');
      continue;
    }
    final line = _expandTabs(raw);
    final chords = _chordRow(line);
    if (chords.isEmpty) {
      result.add(raw);
      foundChords = foundChords || _hasInlineChords(raw);
      continue;
    }

    foundChords = true;
    final next = index + 1 < lines.length ? _expandTabs(lines[index + 1]) : '';
    if (next.trim().isEmpty ||
        next.trimLeft().startsWith('{') ||
        next.trimLeft().startsWith('#') ||
        chordMarker.hasMatch(next) ||
        _sectionHeading(next) != null ||
        _chordRow(next).isNotEmpty) {
      result.add(line.replaceAllMapped(_words, (match) => '[${match[0]}]'));
      continue;
    }

    final lyrics = next.padRight(chords.last.start);
    final aligned = StringBuffer();
    var copied = 0;
    for (final chord in chords) {
      aligned
        ..write(lyrics.substring(copied, chord.start))
        ..write('[${chord[0]}]');
      copied = chord.start;
    }
    aligned.write(lyrics.substring(copied));
    result.add(aligned.toString());
    index++;
  }
  if (generatedChorus) result.add('{end_of_chorus}');
  if (!foundChords) {
    throw const FormatException(
      'No chords found. Paste the chord rows along with the lyrics.',
    );
  }
  return '${result.join('\n').trimRight()}\n';
}

({List<String> lines, String title, String artist}) _cleanChart(
  String text, {
  required String title,
  required String artist,
}) {
  final lines = <String>[];
  String? sourceTitle;
  String? sourceArtist;
  String? sourceSubtitle;
  var tab = false;
  var grid = false;
  var started = false;
  var foundPageTitle = false;
  final titleText = title.trim();
  final artistText = artist.trim();

  void addTabGap() {
    if (lines.lastOrNull?.trim().isNotEmpty ?? false) lines.add('');
  }

  for (final raw in const LineSplitter().convert(
    text.replaceFirst(RegExp(r'^\uFEFF'), ''),
  )) {
    final line = raw.replaceAll('\u00a0', ' ');
    final trimmed = line.trim();
    final block = _block.firstMatch(trimmed)?[1]?.toLowerCase();
    switch (block) {
      case 'sot':
      case 'start_of_tab':
        tab = true;
        addTabGap();
        continue;
      case 'eot':
      case 'end_of_tab':
        tab = false;
        continue;
    }
    if (tab) continue;

    switch (block) {
      case 'sog':
      case 'start_of_grid':
        grid = true;
        started = true;
      case 'eog':
      case 'end_of_grid':
        grid = false;
        lines.add(line);
        continue;
    }
    if (grid) {
      lines.add(line);
      continue;
    }

    final metadata =
        _metadata.firstMatch(trimmed) ??
        (started ? null : _pageMetadata.firstMatch(trimmed));
    if (metadata != null) {
      final value = metadata[2]!.trim();
      if (value.isNotEmpty) {
        switch (metadata[1]!.toLowerCase()) {
          case 'title':
          case 't':
            sourceTitle ??= value;
          case 'artist':
          case 'author':
            sourceArtist ??= value;
          case 'subtitle':
          case 'st':
            sourceSubtitle ??= value;
        }
      }
      continue;
    }

    if (_tabLine.hasMatch(trimmed) || _tabHeading.hasMatch(trimmed)) {
      addTabGap();
      continue;
    }
    if (_pageClutter.hasMatch(trimmed)) continue;
    if (!started) {
      final byline = _pageByline.firstMatch(trimmed);
      if (byline != null) {
        sourceTitle ??= byline[1]!.trim();
        sourceArtist ??= byline[2]!.trim();
        foundPageTitle = true;
        continue;
      }
      final heading = trimmed.toLowerCase();
      final knownTitle = (titleText.isEmpty ? sourceTitle : titleText)
          ?.toLowerCase();
      final knownArtist =
          (artistText.isEmpty ? sourceArtist ?? sourceSubtitle : artistText)
              ?.toLowerCase();
      final pageTitle = _pageTitle.firstMatch(trimmed)?.group(1)?.trim();
      if (pageTitle != null || heading == knownTitle) {
        sourceTitle ??= pageTitle;
        foundPageTitle = true;
        continue;
      }
      final credit = foundPageTitle ? _artistByline.firstMatch(trimmed) : null;
      if (credit != null) {
        sourceArtist ??= credit[1]!.trim();
        continue;
      }
      if (trimmed.isEmpty && lines.isEmpty ||
          const {
            'chords',
            'print',
            'transpose',
            'simplify',
          }.contains(heading) ||
          knownArtist != null &&
              (heading == knownArtist || heading == 'by $knownArtist')) {
        continue;
      }
      started =
          _sectionHeading(trimmed) != null ||
          _hasInlineChords(trimmed) ||
          _chordRow(trimmed).isNotEmpty;
    }
    lines.add(line);
  }

  return (
    lines: lines,
    title: titleText.isNotEmpty ? titleText : sourceTitle ?? 'Imported song',
    artist: artistText.isNotEmpty
        ? artistText
        : sourceArtist ?? sourceSubtitle ?? '',
  );
}

bool _hasInlineChords(String line) =>
    !line.trimLeft().startsWith('#') &&
    chordMarker.allMatches(line).any((match) => _isChord(match[1]!.trim()));

bool _gridHasChords(String line) =>
    _hasInlineChords(line) ||
    (line.trimLeft().startsWith('|') &&
        _words
            .allMatches(line.replaceAll('|', ' '))
            .any((match) => _isChord(match[0]!)));

String _directiveValue(String value) => value
    .trim()
    .replaceAll(RegExp(r'[{}]'), '')
    .replaceAll(RegExp(r'[\r\n]+'), ' ');

bool _isChord(String word) =>
    isChordSymbol(word) || word == 'N.C.' || word == 'NC';

List<RegExpMatch> _chordRow(String line) {
  final words = _words.allMatches(line).toList();
  return words.every((word) => _isChord(word[0]!)) ? words : [];
}

({String text, bool startsChorus})? _sectionHeading(String line) {
  var text = line.trim();
  if (text.startsWith('[') && text.endsWith(']')) {
    text = text.substring(1, text.length - 1).trim();
  }
  final section = _section.firstMatch(text);
  if (section == null) return null;
  final name = section[1]!.toLowerCase();
  return (text: text, startsChorus: name == 'chorus' || name == 'refrain');
}

String _expandTabs(String line) {
  if (!line.contains('\t')) return line;
  final expanded = StringBuffer();
  for (final char in line.codeUnits) {
    if (char == 9) {
      expanded.write(' ' * (8 - expanded.length % 8));
    } else {
      expanded.writeCharCode(char);
    }
  }
  return expanded.toString();
}
