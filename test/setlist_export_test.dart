import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:chordprosetlists/library.dart';
import 'package:chordprosetlists/setlist_export.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  late Library library;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('setlist-export-');
    addTearDown(() => folder.delete(recursive: true));
    await Directory('${folder.path}/songs/other').create(recursive: true);
    await File('${folder.path}/songs/Demo.pro').writeAsString(
      '{title: Prima canzone}\n{key: C}\n[C]Caffè e [G/B]musica\n'
      '{sog}\n| C G/B |\n{eog}\n'
      '${List.filled(15, '[Am]A very long line').join(' ')}\n'
      '${List.generate(85, (i) => '[C]Verse ${i + 1}').join('\n')}\n',
    );
    await File('${folder.path}/songs/other/Demo.pro')
        .writeAsString('{title: Seconda canzone}\n[F♯]Finale\n');
    await Directory('${folder.path}/cache').create();
    library = Library(
      storage: SetlistStorage(Directory('${folder.path}/cache')),
    )..busy = false;
    await library.useFolder('${folder.path}/songs');
    addTearDown(library.dispose);
  });

  test('ZIP round-trips setlist order, duplicate charts, and keys', () async {
    final setlist = Setlist('export', 'Show / Night', const [
      SetSong('Demo.pro', 'Prima', shift: 2),
      SetSong('other/Demo.pro', 'Seconda'),
      SetSong('Demo.pro', 'Prima'),
      SetSong('Demo.pro', 'Prima again', shift: 2),
    ]);
    final zip = ZipDecoder().decodeBytes(
      await SetlistExport(library, setlist).zip(),
    );
    expect(zip.files, hasLength(4));

    final extracted = await Directory('${folder.path}/extracted').create();
    for (final entry in zip) {
      await File('${extracted.path}/${entry.name}').writeAsBytes(entry.content);
    }
    await Directory('${folder.path}/reimport').create();
    final reimported = Library(
      storage: SetlistStorage(Directory('${folder.path}/reimport')),
    )..busy = false;
    addTearDown(reimported.dispose);
    await reimported.useFolder(extracted.path);
    await reimported.reverseSetlistOrder();

    final imported = reimported.sets.single;
    expect(imported.name, 'Show / Night');
    expect(imported.entries.map((entry) => reimported.resolve(entry)!.title), [
      'Prima canzone',
      'Seconda canzone',
      'Prima canzone',
      'Prima canzone',
    ]);
    expect(imported.entries.map((entry) => reimported.resolve(entry)!.key), [
      'D',
      null,
      'C',
      'D',
    ]);
    expect(imported.entries.first.songId, imported.entries.last.songId);
    final transposed = reimported.songText(imported.entries.first.songId)!;
    expect(transposed, contains('[D]Caffè e [A/C#]musica'));
    expect(transposed, contains('| D A/C# |'));
  });

  test('PDF uses A4 and paginates long songs', () async {
    final setlist = Setlist('export', 'Show', const [
      SetSong('Demo.pro', 'Prima', shift: 2),
      SetSong('other/Demo.pro', 'Seconda'),
    ]);
    final font = await rootBundle.load('assets/fonts/DejaVuSansMono.ttf');
    final bytes = await SetlistExport(library, setlist).pdf(font);
    final pdf = latin1.decode(bytes);
    expect(pdf, startsWith('%PDF-'));

    final pages = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)')
        .allMatches(pdf)
        .toList();
    expect(pages.length, greaterThan(2));
    for (final page in pages) {
      expect(double.parse(page[1]!), closeTo(595.28, 0.02));
      expect(double.parse(page[2]!), closeTo(841.89, 0.02));
    }
  });

  test('export identifies an unresolved song before generating a file', () {
    final setlist = Setlist('export', 'Show', const [
      SetSong('', 'Missing chart'),
    ]);
    expect(
      () => SetlistExport(library, setlist),
      throwsA(
        isA<LibraryException>().having(
          (error) => error.message,
          'message',
          contains('Song 1 (“Missing chart”) is unavailable.'),
        ),
      ),
    );
  });
}
