import 'dart:io';

import 'package:chordprosetlists/chordpro.dart';
import 'package:chordprosetlists/library.dart';
import 'package:chordprosetlists/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'reads SongBook directives and transposes chords including slash bass',
    () {
      final song = Song.parse('test.pro', '''
{t: First Light}
{st: Demo Artist}
{key: Bb}
{capo: 2}
{soc}
[Bb]Light [F/A]the road
{eoc}
{chorus}
{inline:[Bb] [Eb] [F]}
{sot}
e|---|
{eot}
''');
      expect(song.title, 'First Light');
      expect(song.artist, 'Demo Artist');
      expect(song.capo, '2');
      expect(
        song.lines.where((line) => line.text == '[Bb]Light [F/A]the road'),
        hasLength(2),
      );
      expect(song.lines.any((line) => line.kind == LineKind.inline), isTrue);
      expect(song.lines.last.kind, LineKind.fixed);
      expect(transposeChord('F/A', -2, flats: true), 'Eb/G');
      expect(transposeChord('C#7/G#', 1), 'D7/A');
      expect(transposeChord('A6/9', 2), 'B6/9');
      expect(transposeChord('Bridge', 2), 'Bridge');
      expect(transposeChord('Bb', 0), 'Bb');
      final german = Song.parse('german.pro', '{key: Hm}\n[Hm]Hallo [B/F]');
      expect(german.keyLabel(-1), 'Bm');
      expect(german.formatChord('B/F', 1), 'H/Gb');
    },
  );

  test('imports nested SongBook setlists and reopens edited offline state', () async {
    final workspace = await Directory.systemTemp.createTemp(
      'chordprosetlists-test-',
    );
    addTearDown(() => workspace.delete(recursive: true));
    final folder = await Directory('${workspace.path}/songs').create();
    final nested = await Directory('${folder.path}/sets').create();
    final data = await Directory('${workspace.path}/app').create();
    await File('${folder.path}/song.pro')
        .writeAsString('{t: Set opener}\n{st: Test band}\n[C]Hello');
    await File('${nested.path}/Practice.lst')
        .writeAsString('Practice\nSet opener - Test band\nMissing chart\n');
    final storage = SetlistStorage(data);
    final library = Library(storage: storage)..busy = false;
    await library.useFolder(folder.path);
    expect(library.issue, isNull);
    expect(library.songs.single.title, 'Set opener');
    final original = library.sets.single;
    expect(original.name, 'Practice');
    expect(library.resolve(original.entries[0])?.id, 'song.pro');
    expect(library.resolve(original.entries[1]), isNull);
    final copy = library.duplicate(original);
    library.edit(copy, [copy.entries.first.transpose(3)]);
    library.delete(original);
    library.changeSongKey('song.pro', -2);
    // Disk writes run in order, even when several setlist edits occur together.
    Map<String, dynamic>? saved;
    for (var attempt = 0; attempt < 100; attempt++) {
      saved = await storage.read('setlists');
      if ((saved?['shifts'] as Map?)?.isNotEmpty ?? false) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(saved?['shifts'], isNotEmpty);

    await folder.rename('${workspace.path}/offline');
    final reopened = Library(storage: SetlistStorage(data));
    await reopened.initialize();
    expect(reopened.songs.single.title, 'Set opener');
    expect(reopened.sets.single.name, 'Practice copy');
    expect(reopened.sets.single.entries.single.shift, 3);
    expect(reopened.shiftFor('song.pro'), -2);
  });

  testWidgets('swipes through a setlist and saves its song key on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final song1 = Song.parse(
      'river.pro',
      '{t: The River}\n{key: C}\n[C]A quiet river',
    );
    final song2 = Song.parse(
      'shore.pro',
      '{t: The Shore}\n{key: G}\n[G]Along the shore',
    );
    final library = _PreviewLibrary([song1, song2]);
    final set = Setlist('test', 'Soundcheck', [
      SetSong(song1.id, song1.title),
      SetSong(song2.id, song2.title),
    ]);
    library.sets.add(set);
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.tap(find.text('Setlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Soundcheck'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play set'));
    await tester.pumpAndSettle();
    expect(find.text('Song 1 of 2'), findsOneWidget);
    expect(find.text('The River'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(find.text('Song 2 of 2'), findsOneWidget);
    expect(find.text('The Shore'), findsOneWidget);
    await tester.tap(find.text('G'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Up one semitone'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Ab'), findsOneWidget);
    expect(set.entries[1].shift, 1);
    expect(tester.takeException(), isNull);
  });

  const sampleFolder = String.fromEnvironment('CHORDPROSETLISTS_SAMPLE_FOLDER');
  test(
    'indexes the real SongBook without changing source files',
    () async {
      final data = await Directory.systemTemp.createTemp(
        'chordprosetlists-sample-',
      );
      addTearDown(() => data.delete(recursive: true));
      final library = Library(storage: SetlistStorage(data))..busy = false;
      await library.useFolder(sampleFolder);
      expect(library.issue, isNull);
      expect(library.songs.length, greaterThan(800));
      expect(library.sets.length, 17);
      final entries = library.sets.expand((set) => set.entries).toList();
      final matched = entries
          .where((entry) => library.resolve(entry) != null)
          .length;
      expect(matched, entries.length);
      // Let the background setlist import finish writing before removing the cache.
      for (
        var attempt = 0;
        attempt < 100 && !await File('${data.path}/setlists.json').exists();
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    },
    skip: sampleFolder.isEmpty
        ? 'Enable with CHORDPROSETLISTS_SAMPLE_FOLDER.'
        : false,
  );
}

class _PreviewLibrary extends Library {
  _PreviewLibrary(List<Song> preview) {
    songs = preview;
    byId = {for (final song in preview) song.id: song};
    busy = false;
  }

  @override
  void edit(Setlist set, List<SetSong> entries) {
    set.entries = entries;
    notifyListeners();
  }
}
