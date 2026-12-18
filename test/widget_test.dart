import 'dart:io';

import 'package:chordprosetlists/chordpro.dart';
import 'package:chordprosetlists/editor.dart';
import 'package:chordprosetlists/library.dart';
import 'package:chordprosetlists/main.dart';
import 'package:chordprosetlists/performance.dart';
import 'package:chordprosetlists/sheet.dart';
import 'package:chordprosetlists/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      expect(song.hasTabs, isTrue);
      expect(transposeChord('F/A', -2), 'D#/G');
      expect(transposeChord('A#', 0), 'Bb');
      expect(transposeChord('Ebm7/Db', 0), 'D#m7/C#');
      expect(transposeChord('A#', 0, germanDisplay: true), 'B');
      expect(transposeChord('Eb', 0, germanDisplay: true), 'D#');
      expect(transposeChord('C#7/G#', 1), 'D7/A');
      expect(transposeChord('A6/9', 2), 'B6/9');
      expect(transposeChord('Bridge', 2), 'Bridge');
      expect(transposeChord('Bb', 0), 'Bb');
      final german = Song.parse('german.pro', '{key: Hm}\n[Hm]Hallo [B/F]');
      expect(german.keyLabel(-1), 'Bm');
      expect(german.formatChord('B/F', 1), 'H/F#');
      expect(
        song.formatChord('Bbmaj7/B', 0, notation: ChordNotation.german),
        'Bmaj7/H',
      );
      expect(
        song.formatChord('A/B♭', 0, notation: ChordNotation.german),
        'A/B',
      );
      expect(song.formatChord('Bb', 1, notation: ChordNotation.german), 'H');
      expect(
        german.formatChord('B/H', 0, notation: ChordNotation.german),
        'B/H',
      );
      expect(song.keyLabel(0, notation: ChordNotation.german), 'B');
      expect(
        song.transposeSource('{key: Bb}\n[Bb]Light', 1),
        '{key: B}\n[B]Light',
      );
    },
  );

  test(
    'rewrites source chord symbols and keys while preserving other text',
    () {
      const raw =
          '{title: Evening [C]}\r\n{key: C}\r\n'
          '# [C] belongs to a comment\r\n'
          '[C]Opening [Am/E]line [D7/5-] [Bridge]\r\n'
          '{inline:[SOL/SI] [DO]}\r\n'
          '{start_of_grid}\r\n| C Am/E | F [ C ] |\r\n{end_of_grid}\r\n'
          '{sot}\r\ne|--[C]--|\r\n{eot}\r\n'
          '{key: G}\r\n[G]Modulation';
      final song = Song.parse('evening.pro', raw);
      expect(
        song.transposeSource(raw, 2),
        '{title: Evening [C]}\r\n{key: D}\r\n'
        '# [C] belongs to a comment\r\n'
        '[D]Opening [Bm/F#]line [E7/5-] [Bridge]\r\n'
        '{inline:[LA/DO#] [RE]}\r\n'
        '{start_of_grid}\r\n| D Bm/F# | G [ D ] |\r\n{end_of_grid}\r\n'
        '{sot}\r\ne|--[C]--|\r\n{eot}\r\n'
        '{key: A}\r\n[A]Modulation',
      );

      const unkeyed = '{title: Dawn}\r\n[C#m/G#]Morning';
      expect(
        Song.parse('dawn.pro', unkeyed).transposeSource(unkeyed, 1),
        '{key: Dm}\r\n{title: Dawn}\r\n[Dm/A]Morning',
      );
    },
  );

  test(
    'orders dated setlists in both directions and keeps undated names last',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'chordprosetlists-sort-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final library = Library(storage: SetlistStorage(folder));
      const names = [
        'Simon',
        '2026 Generica',
        '09.08.2025 Rehearsal',
        '2026-06-05 Festa Tom',
        '2025_10_10 Nuechterne Trinker',
        '2026-02-31 Invalid',
      ];
      library.sets.addAll([for (final name in names) Setlist(name, name, [])]);

      List<String> sortedNames() =>
          library.orderedSetlists.map((set) => set.name).toList();
      expect(sortedNames(), [
        names[3],
        names[1],
        names[4],
        names[2],
        names[5],
        names[0],
      ]);
      await library.reverseSetlistOrder();
      expect(sortedNames(), [
        names[2],
        names[4],
        names[1],
        names[3],
        names[5],
        names[0],
      ]);
      expect(library.sets.map((set) => set.name), names);
      expect(
        (await library.storage.read('setlists'))?['newestSetlistsFirst'],
        false,
      );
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
    final copy = await library.duplicate(original);
    await library.edit(copy, [copy.entries.first.transpose(3)]);
    await library.delete(original);
    library.setThemeMode(ThemeMode.light);
    library.setChordNotation(ChordNotation.german);
    await library.reverseSetlistOrder();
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
    expect(reopened.appearance.value, ThemeMode.light);
    expect(reopened.chordNotation, ChordNotation.german);
    expect(reopened.newestSetlistsFirst, isFalse);
  });

  test('links unmatched playlist songs once they appear on reload', () async {
    final workspace = await Directory.systemTemp.createTemp('relink-');
    addTearDown(() => workspace.delete(recursive: true));
    final folder = await Directory('${workspace.path}/songs').create();
    final data = await Directory('${workspace.path}/data').create();
    await File('${folder.path}/Set.lst').writeAsString(
      "Set\nOpener - Band\nI Still Haven't Found - U2\n",
    );
    await File(
      '${folder.path}/opener.pro',
    ).writeAsString('{title: Opener}\n{subtitle: Band}\n[G]A');
    final song = File('${folder.path}/u2-found.pro');
    await song.writeAsString('{title: Found}\n{subtitle: U2}\n[A]B');
    final library = Library(storage: SetlistStorage(data))..busy = false;
    await library.useFolder(folder.path);
    final set = library.sets.single;
    expect(set.entries.map((entry) => entry.songId), ['opener.pro', '']);

    await song.writeAsString(
      "{title: I Still Haven't Found}\n{subtitle: U2}\n[A]B",
    );
    await library.refresh();
    expect(set.entries.map((entry) => entry.songId), [
      'opener.pro',
      'u2-found.pro',
    ]);
  });

  test(
    'shows local playlists from the active folder after reopening',
    () async {
      final workspace = await Directory.systemTemp.createTemp(
        'chordprosetlists-folders-',
      );
      addTearDown(() => workspace.delete(recursive: true));
      final first = await Directory('${workspace.path}/first').create();
      final second = await Directory('${workspace.path}/second').create();
      final data = await Directory('${workspace.path}/data').create();
      final firstFile = File('${first.path}/Concert.lst');
      final secondFile = File('${second.path}/Concert.lst');
      const firstText = 'Concert\nOpener\nCloser\n';
      const secondText = 'Concert\nCloser\nOpener\n';
      await firstFile.writeAsString(firstText);
      await secondFile.writeAsString(secondText);
      await File('${second.path}/Encore.lst')
          .writeAsString('Concert\nEncore\n');

      final storage = SetlistStorage(data);
      final library = Library(storage: storage)..busy = false;
      await library.useFolder(first.path);
      final firstSet = library.orderedSetlists.single;
      final shared = await library.create('Shared set');
      await library.useFolder(second.path);
      final secondSets = library.orderedSetlists
          .where((set) => set.name == 'Concert')
          .toList();
      expect(
        secondSets.map((set) => set.entries.first.label),
        unorderedEquals(['Closer', 'Encore']),
      );
      expect(library.orderedSetlists, contains(shared));
      expect(library.orderedSetlists, isNot(contains(firstSet)));
      await library.reverseSetlistOrder();

      final reopened = Library(storage: storage);
      await reopened.initialize();
      expect(
        reopened.orderedSetlists.map((set) => set.id),
        unorderedEquals([shared.id, ...secondSets.map((set) => set.id)]),
      );
      await reopened.useFolder(first.path);
      expect(
        reopened.orderedSetlists.map((set) => set.id),
        unorderedEquals([firstSet.id, shared.id]),
      );
      expect(reopened.orderedSetlists.first.entries.first.label, 'Opener');
      expect(await firstFile.readAsString(), firstText);
      expect(await secondFile.readAsString(), secondText);
    },
  );

  test(
    'relinks an existing playlist and writes song moves to the original file',
    () async {
      final workspace = await Directory.systemTemp.createTemp(
        'chordprosetlists-move-',
      );
      addTearDown(() => workspace.delete(recursive: true));
      final folder = await Directory('${workspace.path}/songs').create();
      final nested = await Directory('${folder.path}/sets').create();
      final data = await Directory('${workspace.path}/data').create();
      final playlist = File('${nested.path}/Concert.lst');
      const original =
          'Concert\r\n  Lead [Am]  \r\n# midpoint\r\nCloser\r\nEncore\r\n';
      await playlist.writeAsBytes([0xef, 0xbb, 0xbf, ...original.codeUnits]);
      final storage = SetlistStorage(data);
      final first = Library(storage: storage)..busy = false;
      await first.useFolder(folder.path);
      await first.reverseSetlistOrder();

      final legacy = (await storage.read('setlists'))!;
      final legacySet = (legacy['sets'] as List).single as Map<String, dynamic>;
      legacySet.remove('file');
      await storage.write('setlists', legacy.cast<String, Object>());

      final library = Library(storage: storage);
      await library.initialize();
      final set = library.sets.single;
      await library.moveSong(set, set.entries.first, 2);
      const reordered =
          'Concert\r\nCloser\r\n# midpoint\r\nEncore\r\n  Lead [Am]  \r\n';
      expect(await playlist.readAsBytes(), [
        0xef,
        0xbb,
        0xbf,
        ...reordered.codeUnits,
      ]);
      expect(set.entries.map((entry) => entry.label), [
        'Closer',
        'Encore',
        'Lead [Am]',
      ]);

      const external = 'Concert\nEncore\nLead [Am]\nCloser\n';
      await playlist.writeAsString(external);
      await expectLater(
        library.moveSong(set, set.entries.first, 2),
        throwsA(isA<LibraryException>()),
      );
      expect(await playlist.readAsString(), external);
      expect(set.entries.first.label, 'Closer');

      await library.refresh();
      expect(set.entries.map((entry) => entry.label), [
        'Encore',
        'Lead [Am]',
        'Closer',
      ]);
      await library.moveSong(set, set.entries[1], 0);
      expect(
        await playlist.readAsString(),
        'Concert\nLead [Am]\nEncore\nCloser\n',
      );

      final copy = await library.duplicate(set);
      await library.moveSong(copy, copy.entries.last, 0);
      final newPlaylist = File('${folder.path}/Concert copy.lst');
      expect(
        await newPlaylist.readAsString(),
        'Concert copy\nCloser\nLead [Am]\nEncore\n',
      );
      expect(
        await playlist.readAsString(),
        'Concert\nLead [Am]\nEncore\nCloser\n',
      );
      await library.refresh();
      expect(library.sets, hasLength(2));
    },
  );

  test('saves reordered pCloud lists as local playlist files', () async {
    final folder = await Directory.systemTemp.createTemp(
      'chordprosetlists-cloud-order-',
    );
    addTearDown(() => folder.delete(recursive: true));
    final storage = SetlistStorage(folder);
    const downloaded = 'Remote set\nOpener\nFinale\n';
    await storage.write(
      'source',
      const SongSource('cloud', '/SongBook', {
        'Remote set.lst': SourceFile(downloaded),
      }, account: 'test').toJson(),
    );

    final library = Library(storage: storage);
    await library.initialize();
    final set = library.sets.single;
    await library.moveSong(set, set.entries.last, 0);
    expect(
      await File('${folder.path}/playlists/Remote set.lst').readAsString(),
      'Remote set\nFinale\nOpener\n',
    );
    expect(library.source.files['Remote set.lst']!.text, downloaded);
  });

  testWidgets('double-tapping a song number moves it to the entered position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final entries = [
      for (final name in ['Opener', 'Middle', 'Finale']) SetSong(name, name),
    ];
    final library = _PreviewLibrary([]);
    final set = Setlist('test', 'Rehearsal', entries);
    library.sets.add(set);
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.tap(find.text('Setlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rehearsal'));
    await tester.pumpAndSettle();

    final number = find.byTooltip('Double-tap to move song').first;
    await tester.tap(number);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(number);
    await tester.pumpAndSettle();
    expect(find.text('Move song'), findsOneWidget);
    final field = find.byType(TextField);
    await tester.enterText(field, '4');
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a number from 1 to 3.'), findsOneWidget);

    await tester.enterText(field, '3');
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    expect(set.entries.map((entry) => entry.label), [
      'Middle',
      'Finale',
      'Opener',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('frames each chorus without printing its generic heading', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final song = Song.parse('refrain.pro', """
[C]First verse
{soc:Chorus}
[C]Sing it again
{inline:[G] [C]}
{eoc}
{chorus}
[C]Last verse
""");
    expect(song.lines.where((line) => line.chorus).map((line) => line.text), [
      '[C]Sing it again',
      '[G] [C]',
      '[C]Sing it again',
      '[G] [C]',
    ]);

    for (final brightness in Brightness.values) {
      final rows = await _fitRows(tester, song, brightness: brightness);
      expect(
        rows.map(
          (row) => row.properties.label?.replaceAll(RegExp(r'\s+'), ' '),
        ),
        ['C First verse', 'C Sing it again', 'C Sing it again', 'C Last verse'],
      );
      final frame = AppPalette.forBrightness(brightness).chorusFrame;
      expect(_sheetPaint(), paintsExactlyCountTimes(#drawRRect, 4));
      expect(
        _sheetPaint(),
        paints
          ..rrect(
            color: frame.withValues(alpha: .10),
            style: PaintingStyle.fill,
          )
          ..rrect(color: frame, style: PaintingStyle.stroke),
      );
    }
  });

  testWidgets('hides inline directives and generic verse and bridge headings', (
    tester,
  ) async {
    final song = Song.parse('headings.pro', '''
{start_of_verse:Verse 1}
{inline:[D] [G]}
[C]First line
{comment: Bridge}
[Verse II]
Bridge:
{start_of_bridge}
{start_of_bridge:Middle eight}
[Am]Last line
[A] [E]
''');
    final rows = await _fitRows(tester, song, fit: false);
    expect(rows.map((row) => row.properties.label), [
      'C First line',
      'Middle eight',
      'Am Last line',
      'A   E',
    ]);
  });

  testWidgets('draws one verse divider for a run of blank rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final song = Song.parse(
      'verses.pro',
      '\n\n[C]First verse\n\n[C]Second verse\n\n \n\n[C]Third verse\n\n\n',
    );
    expect(song.lines.map((line) => line.kind), [
      LineKind.lyrics,
      LineKind.space,
      LineKind.lyrics,
      LineKind.divider,
      LineKind.lyrics,
    ]);

    for (final fit in [true, false]) {
      final rows = await _fitRows(tester, song, fit: fit);
      expect(rows, hasLength(3));
      expect(
        rows[2].rect.top - rows[1].rect.bottom,
        greaterThan(rows[1].rect.top - rows[0].rect.bottom),
      );
      expect(_sheetPaint(), paintsExactlyCountTimes(#drawLine, 1));
    }
  });

  testWidgets('gives explicit chorus comments more space than ordinary notes', (
    tester,
  ) async {
    final song = Song.parse(
      'cues.pro',
      '{c:Intro}\n[C]First verse\n{comment:Chorus 2}\n[G]Sing along',
    );
    expect(
      song.lines.where((line) => line.isChorusComment).single.text,
      'Chorus 2',
    );

    final rows = await _fitRows(tester, song, fit: false);
    expect(rows[0].properties.label, 'Intro');
    expect(rows[2].properties.label, 'Chorus 2');
    expect(rows[2].rect.height, greaterThan(rows[0].rect.height));
    expect(_sheetPaint(), paintsExactlyCountTimes(#drawRRect, 2));
    final frame = AppPalette.light.chorusFrame;
    expect(
      _sheetPaint(),
      paints
        ..rrect(color: frame.withValues(alpha: .10), style: PaintingStyle.fill)
        ..rrect(color: frame, style: PaintingStyle.stroke),
    );
  });

  testWidgets('keeps a short chord intro with lyrics in fit mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final song = Song.parse(
      'intro.pro',
      [
        '[A][G][D][A][G][D]',
        '',
        for (var index = 1; index <= 24; index++)
          '[C]Verse line ${index.toString().padLeft(2, '0')} continues',
      ].join('\n'),
    );
    final rows = await _fitRows(tester, song);
    expect(rows, hasLength(25));
    expect(rows.first.properties.label, 'A G D A G D');
    expect(rows[1].rect.left, rows.first.rect.left);
    expect(rows.map((row) => row.rect.left).toSet(), hasLength(2));
    expect(_sheetPaint(), paintsExactlyCountTimes(#drawLine, 1));
  });

  testWidgets('switches appearance in the library and song viewer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );

    const window = MethodChannel('eu.gantdev.chordprosetlists/window');
    final fullscreenRequests = <Object?>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(window, (call) async {
      expect(call.method, 'setFullscreen');
      fullscreenRequests.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));

    final song = Song.parse(
      'morning.pro',
      '{title: Morning}\n{key: Bb}\n[Bb/B]Daybreak',
    );
    final library = _PreviewLibrary([song]);
    await tester.pumpWidget(ChordProSetlistsApp(library: library));

    AppPalette palette() =>
        tester.element(find.byTooltip('Appearance')).palette;
    expect(palette(), AppPalette.dark);

    Future<void> selectAppearance(Object choice) async {
      await tester.tap(find.byTooltip('Appearance'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<Object> && widget.value == choice,
        ),
      );
      await tester.pumpAndSettle();
    }

    await selectAppearance(ThemeMode.light);
    expect(palette(), AppPalette.light);

    await selectAppearance(ChordNotation.german);
    await tester.tap(find.text('Morning'));
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(ChordSheet)).palette, AppPalette.light);
    final sheet = _sheetPaint();
    final painter = tester.widget<CustomPaint>(sheet).painter!;
    final rows = painter.semanticsBuilder!(tester.getSize(sheet));
    expect(rows.single.properties.label, 'B/H Daybreak');
    expect(find.byType(AppBar), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(fullscreenRequests, Platform.isAndroid ? [true, false] : isEmpty);

    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    await selectAppearance(ThemeMode.system);
    expect(palette(), AppPalette.dark);
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.light;
    await tester.pumpAndSettle();
    expect(palette(), AppPalette.light);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wraps chorded lyrics at readable sizes on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final song = Song.parse(
      'phone.pro',
      '[C]Over the hills and [G]into the evening light',
    );
    final rows = await _fitRows(tester, song, fit: false);
    expect(rows.length, greaterThan(1));
    expect(rows.first.rect.height, closeTo(53, .01));
    expect(rows.every((row) => row.rect.right <= 320), isTrue);
    expect(
      rows
          .map((row) => row.properties.label)
          .join(' ')
          .replaceAll(RegExp(r'\s+'), ' '),
      'C Over the hills and G into the evening light',
    );
  });

  testWidgets('keeps lyrics joined across consecutive mid-word chords', (
    tester,
  ) async {
    final song = Song.parse('word.pro', '[Cmaj7]Hal[G/B][Am7]lelu[D7]jah');
    final rows = await _fitRows(tester, song, fit: false);
    expect(rows.single.properties.label, 'Cmaj7 G/B Am7 D7 Hallelujah');
  });

  testWidgets(
    'keeps setlist actions and the song picker usable on a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.binding.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(
        tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
      );

      final song = Song.parse(
        'morning.pro',
        '{title: Morning Light}\n[C]Daybreak',
      );
      final library = _PreviewLibrary([song]);
      final set = Setlist('phone', '2026-06-05 Summer Concert', []);
      library.sets.add(set);
      await tester.pumpWidget(ChordProSetlistsApp(library: library));

      expect(find.byTooltip('Song options'), findsOneWidget);
      await tester.tap(find.text('Setlists'));
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('Reverse date order').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text(set.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add songs'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      tester.view.physicalSize = const Size(640, 320);
      tester.view.viewInsets = const FakeViewPadding(bottom: 176);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Morning');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(320, 640);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(set.entries.single.songId, song.id);

      await tester.tap(find.byTooltip('Setlist options'));
      await tester.pumpAndSettle();
      expect(find.text('Export ChordPro ZIP…'), findsOneWidget);
      expect(find.text('Export A4 PDF…'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play set'));
      await tester.pumpAndSettle();
      final sheet = find.byType(ChordSheet);
      expect(tester.widget<ChordSheet>(sheet).fit, isFalse);
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fit whole song'));
      await tester.pumpAndSettle();
      expect(tester.widget<ChordSheet>(sheet).fit, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('adds a song from the bottom of a long setlist', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final song = Song.parse('morning.pro', '{title: Morning}\n[C]Daybreak');
    final added = Song.parse('evening.pro', '{title: Evening}\n[G]Nightfall');
    final set = Setlist('long', 'Long setlist', [
      for (var index = 0; index < 25; index++) SetSong(song.id, song.title),
    ]);
    final library = _PreviewLibrary([song, added])..sets.add(set);
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.tap(find.text('Setlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(set.name));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('25'), 240);
    expect(find.text('Add songs').hitTestable(), findsNothing);
    await tester.tap(find.byTooltip('Add songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(added.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1'));
    await tester.pumpAndSettle();

    expect(set.entries, hasLength(26));
    expect(set.entries.last.songId, added.id);
    expect(find.text('Add songs').hitTestable(), findsNothing);
    expect(find.byTooltip('Add songs').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'desktop playback keeps Back, title, and key in one windowed overlay',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('eu.gantdev.chordprosetlists/window');
      final windowRequests = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        windowRequests.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final song = Song.parse(
        'first.pro',
        '{title: First Light}\n{key: C}\n[C]Daybreak',
      );
      final library = _PreviewLibrary([song]);
      library.sets.add(
        Setlist('test', 'Desktop gig', [SetSong(song.id, song.title)]),
      );
      await tester.pumpWidget(ChordProSetlistsApp(library: library));
      await tester.tap(find.text('Desktop gig'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play set'));
      await tester.pumpAndSettle();

      final overlay = find.byType(NavigationToolbar);
      expect(overlay, findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      for (final control in [
        find.byTooltip('Back'),
        find.text('First Light'),
        find.text('C'),
      ]) {
        expect(
          tester.getRect(overlay).contains(tester.getCenter(control)),
          isTrue,
        );
      }
      expect(
        tester.getTopLeft(find.byType(ChordSheet)).dy,
        greaterThanOrEqualTo(tester.getRect(overlay).bottom),
      );
      expect(windowRequests, isEmpty);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Playing order'), findsOneWidget);
      expect(windowRequests, isEmpty);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testWidgets('renders the desktop navigation in debug mode', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const folder = '/music/active/SongBook';
    final library = _PreviewLibrary([])
      ..source = const SongSource('local', folder, {});
    library.sets.add(Setlist('test', 'Soundcheck', []));
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.pumpAndSettle();
    expect(find.text(folder).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Soundcheck'));
    await tester.pumpAndSettle();
    expect(find.text('Playing order'), findsOneWidget);
    expect(find.text(folder).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('navigates the filtered library in its displayed sort order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final library = _PreviewLibrary([
      Song.parse(
        'alpha.pro',
        '{title: Alpha Live}\n{artist: Middle}\n[C]Lyrics',
      ),
      Song.parse('beta.pro', '{title: Beta}\n{artist: Various}\n[C]Lyrics'),
      Song.parse('delta.pro', '{title: Delta Live}\n{artist: Zeta}\n[C]Lyrics'),
      Song.parse(
        'gamma.pro',
        '{title: Gamma Live}\n{artist: Ahead}\n[C]Lyrics',
      ),
    ]);
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.enterText(find.byType(TextField), 'Live');
    await tester.tap(find.byTooltip('Sort songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort by artist'));
    await tester.pumpAndSettle();

    String current() =>
        tester.widget<ChordSheet>(find.byType(ChordSheet)).song.title;
    await tester.tap(find.text('Alpha Live'));
    await tester.pumpAndSettle();
    expect(current(), 'Alpha Live');

    await tester.drag(find.byType(PageView), const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(current(), 'Delta Live');

    await tester.drag(find.byType(PageView), const Offset(350, 0));
    await tester.pumpAndSettle();
    expect(current(), 'Alpha Live');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(current(), 'Gamma Live');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(current(), 'Gamma Live');
  });

  test('suggests a key from the footer or the chart harmony', () {
    String? suggest(String source) =>
        Song.parse('chart.pro', source).suggestKey(source);

    expect(suggest('[C]Verse\n----\n\n[Hm7/F#]\n{tag: verified}'), 'Hm');
    expect(suggest('[D]Verse\n---\nBb'), 'Bb');
    expect(suggest('---\n[Em]\n[G][C][D][G]\n[C][D][G]'), 'G');
    expect(suggest('{sog}\n| Am Dm E7 Am |\n{eog}'), 'Am');
    expect(suggest('# [Am]\n{sot}\n[D]\n{eot}\nOnly lyrics'), isNull);
    expect(
      setSourceKey('\uFEFF[C]Lyrics\r\n', 'G'),
      '\uFEFF{key: G}\r\n[C]Lyrics\r\n',
    );
  });

  testWidgets('reloads new songs from the local folder', (tester) async {
    final workspace = Directory.systemTemp.createTempSync('reload-folder-');
    addTearDown(() => workspace.delete(recursive: true));
    final folder = Directory('${workspace.path}/songs')..createSync();
    final data = Directory('${workspace.path}/data')..createSync();
    File('${folder.path}/shore.pro').writeAsStringSync('{t: The Shore}\n[G]A');
    final library = Library(storage: SetlistStorage(data))..busy = false;
    await tester.runAsync(() => library.useFolder(folder.path));
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.pumpAndSettle();
    expect(find.text('The River'), findsNothing);

    File('${folder.path}/river.pro').writeAsStringSync('{t: The River}\n[D]B');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Reload songs from disk'));
      for (var attempt = 0; attempt < 100 && library.busy; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(library.byId['river.pro']?.title, 'The River');
    expect(find.text('The River'), findsOneWidget);
  });

  testWidgets('sets the chart key from the setlist song menu', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workspace = Directory.systemTemp.createTempSync('setlist-song-key-');
    addTearDown(() => workspace.delete(recursive: true));
    final folder = Directory('${workspace.path}/songs')..createSync();
    final data = Directory('${workspace.path}/data')..createSync();
    const body = '{t: The Shore}\r\n[G]Along the shore\r\n----\r\n[Bb]\r\n';
    final chart = File('${folder.path}/shore.pro')..writeAsStringSync(body);
    final library = Library(storage: SetlistStorage(data))..busy = false;
    await tester.runAsync(() => library.useFolder(folder.path));
    const entry = SetSong('shore.pro', 'The Shore');
    library.sets.add(Setlist('test', 'Soundcheck', [entry]));
    await tester.pumpWidget(ChordProSetlistsApp(library: library));
    await tester.tap(find.text('Setlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Soundcheck'));
    await tester.pumpAndSettle();

    Future<void> openKey() async {
      await tester.tap(find.byTooltip('Song options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set key'));
      await tester.pumpAndSettle();
    }

    Future<void> save() async {
      await tester.runAsync(() async {
        await tester.tap(find.text('Save'));
        for (var attempt = 0; attempt < 100 && library.busy; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
    }

    await openKey();
    expect(find.text('Bb'), findsOneWidget);
    await save();
    expect(library.resolve(entry)?.key, 'Bb');
    expect(chart.readAsStringSync(), '{key: Bb}\r\n$body');

    await openKey();
    await tester.enterText(find.byType(TextFormField), 'F#m');
    await save();
    expect(find.text('F#m'), findsOneWidget);
    expect(library.resolve(entry)?.key, 'F#m');
    expect(chart.readAsStringSync(), '{key: F#m}\r\n$body');
  });

  testWidgets('tabs start hidden and only songs with tabs offer the toggle', (
    tester,
  ) async {
    const grid = '{sog}\n| C G |\n{eog}';
    final song = Song.parse(
      'riff.pro',
      'Lyrics\n\n{start_of_tab}\ne|--0--|\n{end_of_tab}\n\n$grid',
    );
    final other = Song.parse('grid.pro', '$grid\n{sot}\n\n{eot}');
    expect(song.linesWithoutTabs.map((line) => line.text), [
      'Lyrics',
      '',
      '| C G |',
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Performance(
          items: [
            PerformanceItem(song, song.title, 0),
            PerformanceItem(other, other.title, 0),
          ],
          start: 0,
          onSaveKey: (_, _) async => throw UnimplementedError(),
          onEdit: (_) async => null,
        ),
      ),
    );
    Iterable<String?> labels() {
      final sheet = _sheetPaint();
      final painter = tester.widget<CustomPaint>(sheet).painter!;
      return painter.semanticsBuilder!(tester.getSize(sheet)).map(
        (row) => row.properties.label,
      );
    }

    Future<void> tapControl(String tooltip) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(labels(), ['Lyrics', '| C G |']);
    await tapControl('Show tabs');
    expect(labels(), ['Lyrics', 'e|--0--|', '| C G |']);
    await tapControl('Next song');
    expect(find.text('TAB'), findsNothing);
    expect(labels(), ['| C G |']);
    await tapControl('Previous song');
    await tapControl('Hide tabs');
    expect(labels(), ['Lyrics', '| C G |']);
  });

  testWidgets('centers and highlights the current song in the picker', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = List.generate(40, (index) {
      final artist = index.isEven ? '\n{st: Demo Artist}' : '';
      final song = Song.parse(
        'track-$index.pro',
        '{t: Track ${index + 1}}$artist\n[C]Lyrics',
      );
      return PerformanceItem(song, song.title, 0);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Performance(
          items: items,
          start: 19,
          onSaveKey: (_, _) async => throw UnimplementedError(),
          onEdit: (_) async => null,
        ),
      ),
    );

    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next song'));
    await tester.pumpAndSettle();
    final counter = find.text('Song 21 of 40');
    await tester.tap(counter);
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    final selected = find.descendant(
      of: sheet,
      matching: find.byWidgetPredicate(
        (widget) => widget is ListTile && widget.selected,
      ),
    );
    final scrollable = find.descendant(
      of: sheet,
      matching: find.byType(Scrollable),
    );
    expect(
      find.descendant(of: selected, matching: find.text('Track 21')),
      findsOneWidget,
    );
    expect(
      tester.getCenter(selected).dy,
      closeTo(tester.getCenter(scrollable).dy, 1),
    );
    expect(
      tester.widget<ListTile>(selected).selectedTileColor,
      AppPalette.light.selection,
    );

    final next = find.descendant(of: sheet, matching: find.text('Track 22'));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Song 22 of 40'), findsOneWidget);
  });

  testWidgets('swipes through a setlist and saves its song key on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workspace = Directory.systemTemp.createTempSync(
      'chordprosetlists-key-ui-',
    );
    addTearDown(() => workspace.delete(recursive: true));
    final folder = Directory('${workspace.path}/songs')..createSync();
    final data = Directory('${workspace.path}/data')..createSync();
    File('${folder.path}/river.pro')
        .writeAsStringSync('{t: The River}\n{key: C}\n[C]A quiet river');
    final shore = File('${folder.path}/shore.pro')
      ..writeAsStringSync('{t: The Shore}\n{key: G}\n[G]Along the shore');
    final library = Library(storage: SetlistStorage(data))..busy = false;
    await tester.runAsync(() => library.useFolder(folder.path));
    final song1 = library.byId['river.pro']!;
    final song2 = library.byId['shore.pro']!;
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
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('The River'), findsNothing);
    final fullSheetSize = tester.getSize(find.byType(ChordSheet));

    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.text('Song 1 of 2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('The River'),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(ChordSheet)), fullSheetSize);
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);

    await tester.drag(find.byType(PageView), const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(find.text('Song 2 of 2'), findsNothing);
    expect(
      tester.widget<ChordSheet>(find.byType(ChordSheet)).song.title,
      'The Shore',
    );
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.text('Song 2 of 2'), findsOneWidget);
    expect(find.text('The Shore'), findsOneWidget);
    await tester.tap(find.text('G'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Up one semitone'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('G#'), findsOneWidget);
    expect(set.entries[1].shift, 0);
    expect(
      shore.readAsStringSync(),
      '{t: The Shore}\n{key: G}\n[G]Along the shore',
    );

    await tester.tap(find.byTooltip('Previous song'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next song'));
    await tester.pumpAndSettle();
    expect(find.text('G#'), findsOneWidget);

    await tester.tap(find.text('G#'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      for (var attempt = 0; attempt < 100 && library.busy; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(set.entries[0].shift, 0);
    expect(set.entries[1].shift, 0);
    expect(
      shore.readAsStringSync(),
      '{t: The Shore}\n{key: G#}\n[G#]Along the shore',
    );

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play set'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-350, 0));
    await tester.pumpAndSettle();
    final sheet = tester.widget<ChordSheet>(find.byType(ChordSheet));
    expect(sheet.shift, 0);
    expect(sheet.song.key, 'G#');
    expect(tester.takeException(), isNull);
  });

  test(
    'writes a transposed chart file and clears prior shifts for that song',
    () async {
      final workspace = await Directory.systemTemp.createTemp(
        'chordprosetlists-key-',
      );
      addTearDown(() => workspace.delete(recursive: true));
      final folder = await Directory('${workspace.path}/songs').create();
      final data = await Directory('${workspace.path}/data').create();
      final chart = File('${folder.path}/practice.pro');
      await chart.writeAsString(
        '{title: Practice}\r\n{key: C}\r\n[C]Start [G/B]here\r\n',
      );
      final storage = SetlistStorage(data);
      final library = Library(storage: storage)..busy = false;
      await library.useFolder(folder.path);
      library.changeSongKey('practice.pro', 2);
      library.sets.addAll([
        Setlist('a', 'First set', const [
          SetSong('practice.pro', 'Practice', shift: 2),
          SetSong('other.pro', 'Other', shift: 3),
        ]),
        Setlist('b', 'Second set', const [
          SetSong('practice.pro', 'Practice', shift: -2),
        ]),
      ]);

      final saved = await library.saveTransposedSong('practice.pro', 2);
      expect(saved.key, 'D');
      expect(
        await chart.readAsString(),
        '{title: Practice}\r\n{key: D}\r\n[D]Start [A/C#]here\r\n',
      );
      expect(library.shiftFor(saved.id), 0);
      expect(library.sets.map((set) => set.entries.first.shift), [0, 0]);
      expect(library.sets.first.entries.last.shift, 3);

      final reopened = Library(storage: storage);
      await reopened.initialize();
      expect(reopened.byId[saved.id]?.key, 'D');
      expect(reopened.shiftFor(saved.id), 0);
      expect(reopened.sets.map((set) => set.entries.first.shift), [0, 0]);
    },
  );

  test('writes a transposed pCloud chart to an offline ChordPro file', () async {
    final folder = await Directory.systemTemp.createTemp(
      'chordprosetlists-cloud-key-',
    );
    addTearDown(() => folder.delete(recursive: true));
    const original = '{title: Practice}\n{key: C}\n[C]Start';
    final storage = SetlistStorage(folder);
    await storage.write(
      'source',
      const SongSource('cloud', '/SongBook', {
        'practice.pro': SourceFile(original),
      }, account: 'api.pcloud.com:42').toJson(),
    );
    final library = Library(storage: storage);
    await library.initialize();
    await library.saveTransposedSong('practice.pro', 2);

    const edited = '{title: Practice}\n{key: D}\n[D]Start';
    final copy = File(
      '${folder.path}/charts/cloud/api.pcloud.com-42/folder-SongBook/songs/practice.pro',
    );
    expect(await copy.readAsString(), edited);
    expect(library.songText('practice.pro'), edited);
    expect(library.source.files['practice.pro']!.text, original);
  });

  test(
    'saves local edits in place and detects a file changed on disk',
    () async {
      final workspace = await Directory.systemTemp.createTemp(
        'chordprosetlists-edit-',
      );
      addTearDown(() => workspace.delete(recursive: true));
      final folder = await Directory('${workspace.path}/songs').create();
      final data = await Directory('${workspace.path}/data').create();
      final chart = File('${folder.path}/draft.pro');
      await chart.writeAsString('{title: Draft}\n[C]First line');
      final library = Library(storage: SetlistStorage(data))..busy = false;
      await library.useFolder(folder.path);
      final before = library.songText('draft.pro')!;
      final saved = await library.saveSong(
        id: 'draft.pro',
        sourceIdentity: library.source.identity,
        expected: before,
        updated: '{title: Ready}\n[D]Second line',
      );
      expect(saved.title, 'Ready');
      expect(await chart.readAsString(), '{title: Ready}\n[D]Second line');
      expect(library.songs.single.title, 'Ready');
      await chart.writeAsString('{title: External change}');
      await expectLater(
        library.saveSong(
          id: 'draft.pro',
          sourceIdentity: library.source.identity,
          expected: library.songText('draft.pro')!,
          updated: '{title: Another edit}',
        ),
        throwsA(isA<LibraryException>()),
      );
      expect(await chart.readAsString(), '{title: External change}');
    },
  );

  test(
    'keeps an offline cloud edit across refresh and can restore the download',
    () async {
      final data = await Directory.systemTemp.createTemp(
        'chordprosetlists-cloud-edit-',
      );
      addTearDown(() => data.delete(recursive: true));
      final storage = SetlistStorage(data);
      Future<void> cache(String title) => storage.write(
        'source',
        SongSource('cloud', '/SongBook', {
          'song.pro': SourceFile('{title: $title}'),
        }, account: 'test').toJson(),
      );
      await cache('Original');
      final library = Library(storage: storage);
      await library.initialize();
      await library.saveSong(
        id: 'song.pro',
        sourceIdentity: library.source.identity,
        expected: '{title: Original}',
        updated: '{title: My version}',
      );
      expect(library.source.files['song.pro']!.text, '{title: Original}');
      await cache('New download');
      final reopened = Library(storage: storage);
      await reopened.initialize();
      expect(reopened.songs.single.title, 'My version');
      await reopened.saveSong(
        id: 'song.pro',
        sourceIdentity: reopened.source.identity,
        expected: '{title: My version}',
        updated: '{title: New download}',
      );
      expect(reopened.songs.single.title, 'New download');
      expect(await storage.read('song-edits'), isEmpty);
    },
  );

  testWidgets(
    'colors ChordPro syntax and previews and saves the edited chart',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const raw = '{title: Draft}\n# note\n[C]Words';
      String? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: SongEditor(
            song: Song.parse('draft.pro', raw),
            source: raw,
            destination: 'draft.pro',
            save: (value) async {
              saved = value;
              return Song.parse('draft.pro', value);
            },
          ),
        ),
      );
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      final controller = editable.controller as ChordProEditingController;
      final span = controller.buildTextSpan(
        context: tester.element(find.byType(EditableText)),
        withComposing: false,
      );
      expect(span.toPlainText(), raw);
      expect(
        span.children!
            .whereType<TextSpan>()
            .map((span) => span.style?.color)
            .whereType<Color>()
            .toSet(),
        unorderedEquals([
          AppPalette.light.directive,
          AppPalette.light.comment,
          AppPalette.light.accent,
        ]),
      );
      await tester.enterText(
        find.byType(TextField),
        '{title: Concert chart}\n[D]Words',
      );
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(find.text('Concert chart'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, '{title: Concert chart}\n[D]Words');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('inserts and edits individual chords in the chart source', (
    tester,
  ) async {
    const raw = '{title: Draft [Dm]}\n# [A]\n[C]Hel[G]lo [C]again';
    await tester.pumpWidget(
      MaterialApp(
        home: SongEditor(
          song: Song.parse('draft.pro', raw),
          source: raw,
          destination: 'draft.pro',
          save: (value) async => Song.parse('draft.pro', value),
        ),
      ),
    );
    final field = find.byType(EditableText);
    final editable = tester.state<EditableTextState>(field);
    final controller = editable.widget.controller;
    Finder chip(String name) => find.widgetWithText(ActionChip, name);

    Future<void> tapChord(String marker, {bool last = false}) async {
      final start = last
          ? controller.text.lastIndexOf(marker)
          : controller.text.indexOf(marker);
      final render = editable.renderEditable;
      final rect = render
          .getBoxesForSelection(
            TextSelection(
              baseOffset: start,
              extentOffset: start + marker.length,
            ),
          )
          .single
          .toRect();
      await tester.tapAt(render.localToGlobal(rect.center));
      await tester.pumpAndSettle();
    }

    expect(find.byType(ActionChip), findsNWidgets(2));
    await tapChord('[Dm]');
    expect(find.byType(PopupMenuItem<Object>), findsNothing);
    controller.selection = TextSelection.collapsed(offset: raw.indexOf('lo'));
    await tester.tap(chip('G'));
    await tester.pumpAndSettle();
    expect(controller.text, contains('[C]Hel[G][G]lo [C]again'));

    await tapChord('[G]');
    final menu = find.byType(PopupMenuItem<Object>);
    await tester.tap(find.descendant(of: menu, matching: find.text('C')));
    await tester.pumpAndSettle();
    expect(controller.text, contains('[C]Hel[C][G]lo [C]again'));

    await tapChord('[G]');
    await tester.tap(find.text('Custom chord…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'F#m7/A');
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    expect(controller.text, contains('[C]Hel[C][F#m7/A]lo [C]again'));
    expect(chip('F#m7/A'), findsOneWidget);
    expect(chip('G'), findsNothing);

    await tapChord('[C]', last: true);
    await tester.tap(find.text('Delete chord'));
    await tester.pumpAndSettle();
    expect(
      controller.text,
      '{title: Draft [Dm]}\n# [A]\n[C]Hel[C][F#m7/A]lo again',
    );
  });

  const sampleFolder = String.fromEnvironment('CHORDPROSETLISTS_SAMPLE_FOLDER');
  testWidgets('balances You Got It and Tequila Sunrise on a desktop display', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1295, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final filename in [
      'Roy Orbison-You got it.pro',
      'eagles-tequila_sunrise.pro',
    ]) {
      final bytes = File('$sampleFolder/$filename').readAsBytesSync();
      final song = Song.parse(filename, decodeSong(bytes));
      final rows = await _fitRows(tester, song);
      final heights = <double, double>{};
      for (final row in rows) {
        heights[row.rect.left] = row.rect.bottom;
      }
      expect(heights.length, greaterThan(1), reason: song.title);
      final ordered = heights.values.toList()..sort();
      expect(
        ordered.first / ordered.last,
        greaterThanOrEqualTo(.599),
        reason: song.title,
      );
      expect(rows[1].rect.left, rows.first.rect.left, reason: song.title);
    }
  }, skip: sampleFolder.isEmpty);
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

Future<List<CustomPainterSemantics>> _fitRows(
  WidgetTester tester,
  Song song, {
  Brightness brightness = Brightness.light,
  bool fit = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: chordProSetlistsTheme(brightness),
      home: ChordSheet(
        song: song,
        shift: 0,
        showChords: true,
        fit: fit,
        zoom: 1,
      ),
    ),
  );
  await tester.pumpAndSettle();
  final sheet = _sheetPaint();
  final painter = tester.widget<CustomPaint>(sheet).painter!;
  return painter.semanticsBuilder!(tester.getSize(sheet));
}

Finder _sheetPaint() => find.descendant(
  of: find.byType(ChordSheet),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is CustomPaint && widget.painter?.semanticsBuilder != null,
  ),
);

class _PreviewLibrary extends Library {
  _PreviewLibrary(List<Song> preview) {
    songs = preview;
    byId = {for (final song in preview) song.id: song};
    busy = false;
  }

  @override
  void setThemeMode(ThemeMode mode) {
    appearance.value = mode;
    notifyListeners();
  }

  @override
  void setChordNotation(ChordNotation notation) {
    chordNotation = notation;
    notifyListeners();
  }

  @override
  Future<void> moveSong(Setlist set, SetSong entry, int to) async {
    final entries = [...set.entries];
    entries.remove(entry);
    entries.insert(to, entry);
    await edit(set, entries);
  }

  @override
  Future<void> edit(Setlist set, List<SetSong> entries) async {
    set.entries = entries;
    notifyListeners();
  }
}
