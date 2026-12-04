import 'dart:io';

import 'package:chordprosetlists/chart_import.dart';
import 'package:chordprosetlists/chordpro.dart';
import 'package:chordprosetlists/library.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'turns an aligned chart into ChordPro and keeps existing inline chords',
    () {
      final query = chordChartSearch('First & Last', 'The Artist');
      expect(query.host, 'www.google.com');
      expect(query.queryParameters['q'], 'First & Last The Artist chords');

      expect(
        convertChordChart(
          title: 'First & Last',
          artist: 'The Artist',
          text:
              '[Intro]\nC G/B\n\n[Chorus 2]\nC\tG/B\nSing it again\n'
              'Already [Am]inline\n\n[Verse 2]\nDm     G\nHello! Goodbye',
        ),
        '{title: First & Last}\n{subtitle: The Artist}\n'
        '{comment: Intro}\n[C] [G/B]\n\n'
        '{start_of_chorus}\n{comment: Chorus 2}\n[C]Sing it [G/B]again\n'
        'Already [Am]inline\n\n{end_of_chorus}\n{comment: Verse 2}\n'
        '[Dm]Hello! [G]Goodbye\n',
      );
      expect(
        () => convertChordChart(
          title: 'Example',
          artist: '',
          text: 'Just lyrics here.',
        ),
        throwsFormatException,
      );
    },
  );

  test('drops tabs and page controls while retaining music and metadata', () {
    final chart = convertChordChart(
      title: 'The Song',
      artist: 'The Band',
      text: '''
Ultimate Guitar
The Song chords by Another Artist
3,281 views
{t: Older Title}
{artist: Another Artist}
{st: Chord chart}
{key: C}
{capo: 2}
[Verse 1]
C     G
First line
{sot}
e|---0-2h3----|
This line is inside the tab block
{eot}
[G]Next line
[Guitar Tab]
e|---0-----3--|
H|---1h3------|
|---12/14-----|
{start_of_grid}
| C G |
{end_of_grid}
{comment: Play softly}
[Am]Last line
Add to favourites
Was this info helpful?
https://example.com/song
''',
    );
    expect(
      chart,
      '{title: The Song}\n{subtitle: The Band}\n{key: C}\n{capo: 2}\n'
      '{comment: Verse 1}\n[C]First [G]line\n\n[G]Next line\n\n'
      '{start_of_grid}\n| C G |\n{end_of_grid}\n{comment: Play softly}\n'
      '[Am]Last line\n',
    );
    final parsed = Song.parse('import.pro', chart);
    expect(
      (parsed.title, parsed.subtitle, parsed.artist),
      ('The Song', 'The Band', 'The Band'),
    );
  });

  test(
    'uses embedded title and artist or a page byline when fields are blank',
    () {
      for (final header in [
        '{t: The Song}\n{artist: The Band}',
        'Title: The Song\nAuthor: The Band',
        'The Song guitar chords by The Band',
        'The Song guitar chords\nby The Band',
        '{title: The Song}\n{st: The Band}',
      ]) {
        expect(
          convertChordChart(title: '', artist: '', text: '$header\n[C]Words'),
          '{title: The Song}\n{subtitle: The Band}\n[C]Words\n',
        );
      }
      expect(
        () => convertChordChart(
          title: 'Only tab',
          artist: '',
          text: '{start_of_tab}\n[C] e|----0---|\n{end_of_tab}',
        ),
        throwsFormatException,
      );
    },
  );

  test('chooses the candidate with the most recognized chords', () {
    final chart = bestChordChart(
      ['Page footer', 'C  G\nOne line', 'C  G\nOne line\nF  Am\nTwo lines'],
      title: 'Example',
      artist: '',
    );
    expect(chart, '{title: Example}\n[C]One[G] line\n[F]Two[Am] lines\n');
  });

  test('imports a new file without overwriting an existing chart', () async {
    final root = await Directory.systemTemp.createTemp('chart-import-');
    addTearDown(() => root.delete(recursive: true));
    final folder = await Directory('${root.path}/songs').create();
    final cache = await Directory('${root.path}/cache').create();
    final library = Library(storage: SetlistStorage(cache))..busy = false;
    final original = File('${folder.path}/Example.pro');
    await original.writeAsString('{title: Example}\n[C]Original');
    await library.useFolder(folder.path);
    final imported = await library.importSong(
      sourceIdentity: library.source.identity,
      text: '{title: Example}\n[G]Imported',
    );
    expect(imported.id, 'Example 2.pro');
    expect(await original.readAsString(), contains('[C]Original'));
    expect(
      await File('${folder.path}/${imported.id}').readAsString(),
      contains('[G]Imported'),
    );
    expect(library.songText(imported.id), contains('[G]Imported'));
  });

  const folder = String.fromEnvironment('CHORDPROSETLISTS_SAMPLE_FOLDER');
  test('round trips aligned chord rows made from the SongBook', () async {
    var songsChecked = 0;
    var linesChecked = 0;
    await for (final entity in Directory(folder).list(recursive: true)) {
      if (entity is! File || !isSong(entity.path)) continue;
      final song = Song.parse(
        entity.path,
        decodeSong(await entity.readAsBytes()),
      );
      var checked = 0;
      for (final line in song.lines) {
        if (line.kind != LineKind.lyrics || line.text.contains('\t')) continue;
        final above = _placeChordsAboveLyrics(line.text);
        if (above == null) continue;
        final result = convertChordChart(
          title: 'Round trip',
          artist: '',
          text: above,
        );
        final converted = result.split('\n')[1];
        if (converted != line.text) {
          fail(
            'Chord alignment changed in ${song.filename} (source line ${song.lines.indexOf(line) + 1}).',
          );
        }
        if (++checked == 4) break;
      }
      if (checked > 0) songsChecked++;
      linesChecked += checked;
    }
    expect(songsChecked, greaterThan(500));
    stdout.writeln(
      'Verified $linesChecked aligned chord rows from $songsChecked SongBook charts.',
    );
  }, skip: folder.isEmpty ? 'Enable with CHORDPROSETLISTS_SAMPLE_FOLDER.' : false);
}

String? _placeChordsAboveLyrics(String line) {
  final markers = chordMarker.allMatches(line).toList();
  if (markers.isEmpty) return null;
  final lyrics = line.replaceAll(chordMarker, '');
  if (lyrics.trim().isEmpty ||
      lyrics.trimLeft().startsWith(RegExp(r'[#\{\[]')) ||
      lyrics.trim().split(RegExp(r'\s+')).every(isChordSymbol)) {
    return null;
  }
  final above = StringBuffer();
  var removed = 0;
  for (final mark in markers) {
    final chord = mark[1]!;
    if (!isChordSymbol(chord)) return null;
    final column = mark.start - removed;
    if (column < above.length || column > lyrics.trimRight().length) {
      return null;
    }
    above
      ..write(' ' * (column - above.length))
      ..write(chord);
    above.write(' ');
    removed += mark[0]!.length;
  }
  return '$above\n$lyrics';
}
