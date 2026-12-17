import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'chordpro.dart';
import 'library.dart';

class SetlistExport {
  factory SetlistExport(Library library, Setlist setlist) {
    final songs = <_ExportSong>[];
    for (final (index, entry) in setlist.entries.indexed) {
      final song = library.resolve(entry);
      final source = library.songText(entry.songId);
      if (song == null || source == null) {
        throw LibraryException(
          'Song ${index + 1} (“${entry.label}”) is unavailable. '
          'Use Find song to resolve it before exporting.',
        );
      }
      songs.add(_ExportSong(song, source, entry.shift));
    }
    return SetlistExport._(setlist.name, songs, library.chordNotation);
  }

  SetlistExport._(this.name, this._songs, this._notation);

  final String name;
  final List<_ExportSong> _songs;
  final ChordNotation _notation;

  String get filenameBase => _fileBase(name, 'Setlist');

  Future<Uint8List> zip() => Isolate.run(_buildZip);

  Uint8List _buildZip() {
    final archive = Archive();
    final names = <(String, int), String>{};
    final used = <String>{};
    final title = name.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    final playlist = StringBuffer(
      title.isEmpty || title.startsWith('#') ? filenameBase : title,
    )..writeln();
    for (final item in _songs) {
      final filename = names.putIfAbsent((item.song.id, item.shift % 12), () {
        final base = _fileBase(stem(item.song.id), 'Song');
        var filename = '$base.chordpro';
        var suffix = 2;
        while (!used.add(filename.toLowerCase())) {
          filename = '$base ${suffix++}.chordpro';
        }

        var source = item.transposedSource;
        // A chart without a title directive derives its title from its filename.
        if (stem(filename) != stem(item.song.id) &&
            Song.parse(filename, source).title != item.song.title) {
          final bom = source.startsWith('\uFEFF') ? '\uFEFF' : '';
          source =
              '$bom{title: ${item.song.title}}\n'
              '${source.substring(bom.length)}';
        }
        archive.addFile(ArchiveFile.string(filename, source));
        return filename;
      });
      playlist.writeln(filename);
    }
    archive.addFile(
      ArchiveFile.string('$filenameBase.lst', playlist.toString()),
    );
    return ZipEncoder().encodeBytes(archive);
  }

  Future<Uint8List> pdf(ByteData fontData) =>
      Isolate.run(() => _buildPdf(fontData));

  Future<Uint8List> _buildPdf(ByteData fontData) {
    final document = pw.Document(title: name);
    final font = pw.Font.ttf(fontData);
    final theme = pw.ThemeData.withFont(base: font);
    for (final item in _songs) {
      final song = item.song;
      final chart = item.shift % 12 == 0
          ? song
          : Song.parse(song.id, item.transposedSource);
      final writtenKey = chart.key ?? song.transposedKey(item.shift);
      final key = writtenKey == null
          ? null
          : song.formatChord(writtenKey, 0, notation: _notation);
      final details = [
        if (song.artist.isNotEmpty) song.artist,
        if (key != null) 'Key $key',
        if (song.capo case final capo?) 'Capo $capo',
      ].join('   ·   ');
      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(_margin),
          theme: theme,
          maxPages: math.max(1, chart.lines.length) * 2 + 20,
          header: (_) => pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 12),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  song.title,
                  maxLines: 3,
                  style: const pw.TextStyle(fontSize: 20),
                ),
                if (details.isNotEmpty)
                  pw.Text(
                    details,
                    maxLines: 3,
                    style: const pw.TextStyle(fontSize: 10),
                  ),
              ],
            ),
          ),
          footer: (context) => pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              '${context.pageNumber} / ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
          build: (context) => [
            if (chart.lines.isEmpty) pw.SizedBox(),
            for (final line in chart.lines)
              ..._printLine(
                line,
                font.getFont(context),
                (chord) => song.formatChord(chord, 0, notation: _notation),
              ),
          ],
        ),
      );
    }
    return document.save();
  }
}

class _ExportSong {
  const _ExportSong(this.song, this.source, this.shift);

  final Song song;
  final String source;
  final int shift;

  String get transposedSource => song.transposeSource(source, shift);
}

String _fileBase(String name, String fallback) {
  final cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
      .replaceFirst(RegExp(r'^[.#\s]+'), '');
  final base = String.fromCharCodes(cleaned.runes.take(60))
      .replaceFirst(RegExp(r'[.\s]+$'), '');
  if (base.isEmpty) return fallback;
  if (RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
    caseSensitive: false,
  ).hasMatch(base)) {
    return '_$base';
  }
  return base;
}

const _margin = 36.0;
final _printWidth = PdfPageFormat.a4.width - 2 * _margin;
final _wrapTokens = RegExp(r'\[[^\[\]]+\]|\s+');

List<pw.Widget> _printLine(
  SheetLine line,
  PdfFont font,
  String Function(String) formatChord,
) {
  if (line.isGap) {
    return [pw.SizedBox(height: line.kind == LineKind.divider ? 10 : 6)];
  }
  final fixed = line.kind == LineKind.fixed;
  final annotation =
      line.kind == LineKind.comment ||
      line.kind == LineKind.chorusComment ||
      line.kind == LineKind.section;
  final lyricSize = fixed ? 10.0 : 11.0;
  const chordSize = 10.0;
  final lyricColor = annotation ? PdfColors.grey800 : PdfColors.black;
  final lineText = line.text.replaceAll('\t', '    ');
  final chordRun =
      lineText.replaceAll(chordMarker, '').trim().isEmpty ||
      isChordRepeatLine(lineText);

  ({
    double width,
    bool chords,
    List<({String text, double x, bool chord})> runs,
  })
  layout(String text) {
    final runs = <({String text, double x, bool chord})>[];
    final repeat = !fixed && isChordRepeatLine(text);
    var lyricX = 0.0;
    var chordEdge = 0.0;
    void lyrics(String value) {
      if (value.isEmpty) return;
      if (repeat) lyricX = math.max(lyricX, chordEdge);
      runs.add((text: value, x: lyricX, chord: false));
      lyricX += font.stringMetrics(value).advanceWidth * lyricSize;
    }

    if (fixed) {
      lyrics(text);
    } else {
      for (final run in chordedLyrics(text)) {
        if (run.chords.isNotEmpty) lyricX = math.max(lyricX, chordEdge);
        for (final marker in run.chords) {
          final chord = formatChord(marker.name.trim());
          if (chord.isEmpty) continue;
          final prefix = run.text.substring(0, marker.offset);
          final offset = font.stringMetrics(prefix).advanceWidth * lyricSize;
          final x = math.max(lyricX + offset, chordEdge);
          runs.add((text: chord, x: x, chord: true));
          chordEdge =
              x + font.stringMetrics(chord).advanceWidth * chordSize + 4;
        }
        lyrics(run.text);
      }
    }
    return (
      width: math.max(lyricX, chordEdge),
      chords: chordEdge > 0,
      runs: runs,
    );
  }

  pw.Widget row(String text) {
    final measured = layout(text);
    final scale = measured.width > _printWidth
        ? _printWidth / measured.width
        : 1.0;
    final repeat = !fixed && isChordRepeatLine(text);
    final lyricOffset = measured.chords && !repeat ? 11.0 : 0.0;
    final hasLyrics =
        fixed || text.replaceAll(chordMarker, '').trim().isNotEmpty;
    return pw.SizedBox(
      width: _printWidth,
      height: (lyricOffset + (hasLyrics ? 14 : 2)) * scale,
      child: pw.Stack(
        children: [
          for (final run in measured.runs)
            if (run.text.trim().isNotEmpty)
              pw.Positioned(
                left: run.x * scale,
                top: run.chord ? 0 : lyricOffset * scale,
                child: pw.Text(
                  run.text,
                  softWrap: false,
                  style: pw.TextStyle(
                    fontSize:
                        (run.chord || repeat ? chordSize : lyricSize) * scale,
                    color: run.chord ? PdfColors.blueGrey900 : lyricColor,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  if (fixed || layout(lineText).width <= _printWidth) return [row(lineText)];

  // Keep markers with their words and permit chord-only runs to wrap by chord.
  final rows = <pw.Widget>[];
  var start = 0;
  var previous = 0;
  final ends = [
    for (final token in _wrapTokens.allMatches(lineText))
      if (token.end < lineText.length &&
          (chordRun || !token[0]!.startsWith('[')))
        token.end,
    lineText.length,
  ];
  for (final end in ends) {
    if (previous > start &&
        layout(lineText.substring(start, end).trim()).width > _printWidth) {
      rows.add(row(lineText.substring(start, previous).trim()));
      start = previous;
    }
    previous = end;
  }
  rows.add(row(lineText.substring(start).trim()));
  return rows;
}
