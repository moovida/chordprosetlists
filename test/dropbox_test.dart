import 'dart:io';

import 'package:chordprosetlists/dropbox.dart';
import 'package:chordprosetlists/library.dart';
import 'package:chordprosetlists/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the latest file changes after syncing Dropbox', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dropbox = _DropboxFolder({
      'chart.pro': const SourceFile('[C]Hi', '1'),
      'old.pro': const SourceFile('[D]Goodbye', '2'),
    });
    final library = Library(storage: _WidgetTestStorage(), dropbox: dropbox)
      ..busy = false;
    await library.syncDropbox('/');
    dropbox.files
      ..remove('old.pro')
      ..['chart.pro'] = const SourceFile('[C]Updated lyrics', '3')
      ..['new.pro'] = const SourceFile('[G]New song', '4');
    await tester.pumpWidget(ChordProSetlistsApp(library: library));

    Future<void> openSources() async {
      await tester.tap(find.byTooltip('Library sources'));
      await tester.pumpAndSettle();
    }

    Future<void> syncNow() async {
      await openSources();
      await tester.tap(find.text('Sync now'));
      await tester.pumpAndSettle();
    }

    await syncNow();
    expect(find.text('Latest sync log'), findsOneWidget);
    expect(find.text('New files (1)'), findsOneWidget);
    expect(find.text('new.pro'), findsOneWidget);
    expect(find.text('Removed files (1)'), findsOneWidget);
    expect(find.text('old.pro'), findsOneWidget);
    expect(find.text('Modified files (1)'), findsOneWidget);
    expect(find.text('chart.pro'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await openSources();
    await tester.tap(find.text('Latest sync log'));
    await tester.pumpAndSettle();
    expect(find.text('chart.pro'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await syncNow();
    expect(find.text('No file changes.'), findsOneWidget);
  });

  test('keeps the latest successful Dropbox sync log in the cache', () async {
    final folder = await Directory.systemTemp.createTemp('dropbox-sync-log-');
    addTearDown(() => folder.delete(recursive: true));
    final dropbox = _DropboxFolder({
      'Old.pro': const SourceFile('{title: Old}', '1'),
      'Sets/Practice.lst': const SourceFile('Practice\nOld', '2'),
      'Same.pro': const SourceFile('{title: Same}', '3'),
    });
    final storage = SetlistStorage(folder);
    final library = Library(storage: storage, dropbox: dropbox)..busy = false;
    await library.syncDropbox('/');
    expect(library.latestSync!.added, [
      'Old.pro',
      'Same.pro',
      'Sets/Practice.lst',
    ]);
    expect(library.latestSync!.removed, isEmpty);

    dropbox.files
      ..remove('Old.pro')
      ..['Charts/New.pro'] = const SourceFile('{title: New}', '4')
      ..['Sets/Practice.lst'] = const SourceFile('Practice\nNew', '5')
      ..['Same.pro'] = const SourceFile('{title: Same}', '6');
    await library.refresh();
    final log = library.latestSync!;
    expect(log.added, ['Charts/New.pro']);
    expect(log.removed, ['Old.pro']);
    expect(log.modified, ['Sets/Practice.lst']);

    dropbox.failDownload = true;
    await library.refresh();
    expect(library.issue, isNotNull);
    expect(library.latestSync, same(log));

    await library.reverseSetlistOrder();
    final reopened = Library(storage: storage, dropbox: dropbox);
    await reopened.initialize();
    expect(reopened.latestSync!.added, log.added);
    expect(reopened.latestSync!.removed, log.removed);
    expect(reopened.latestSync!.modified, log.modified);
    expect(reopened.latestSync!.time, log.time.toUtc());

    dropbox.failDownload = false;
    await reopened.refresh();
    expect(reopened.latestSync!.hasChanges, isFalse);
  });

  test(
    'Dropbox saves charts and setlist changes for other devices to sync',
    () async {
      final folder = await Directory.systemTemp.createTemp('dropbox-library-');
      addTearDown(() => folder.delete(recursive: true));
      final dropbox = _DropboxFolder({
        'Charts/One.pro': const SourceFile(
          '{title: One}\n{key: C}\n[C]Hello',
          'a',
        ),
        'Two.pro': const SourceFile('{title: Two}\n[D]World', 'b'),
        'Sets/Practice.lst': const SourceFile(
          'Practice\r\nOne\r\n# keep this note\r\nTwo\r\n',
          'c',
        ),
      });

      Future<Library> device(String name) async {
        final data = await Directory('${folder.path}/$name').create();
        final library = Library(storage: SetlistStorage(data), dropbox: dropbox)
          ..busy = false;
        await library.syncDropbox('/');
        expect(library.issue, isNull);
        return library;
      }

      final phone = await device('phone');
      final tablet = await device('tablet');
      const chart = 'Charts/One.pro';
      await phone.saveSong(
        id: chart,
        sourceIdentity: phone.source.identity,
        expected: phone.songText(chart)!,
        updated: '{title: One}\n{key: C}\n[C]Edited lyrics',
      );
      await expectLater(
        tablet.saveTransposedSong(chart, 2),
        throwsA(isA<LibraryException>()),
      );
      expect(tablet.songText(chart), contains('[C]Hello'));
      await tablet.refresh();
      await tablet.saveTransposedSong(chart, 2);
      expect(
        dropbox.files[chart]!.text,
        '{title: One}\n{key: D}\n[D]Edited lyrics',
      );

      final set = phone.sets.single;
      await phone.moveSong(set, set.entries.first, 1);
      await phone.rename(set, 'Concert');
      expect(
        dropbox.files['Sets/Practice.lst']!.text,
        'Concert\r\nTwo\r\n# keep this note\r\nOne\r\n',
      );
      await expectLater(
        tablet.delete(tablet.sets.single),
        throwsA(isA<LibraryException>()),
      );
      expect(tablet.sets.single.name, 'Practice');

      final copy = await phone.duplicate(set);
      await phone.edit(copy, [copy.entries.last]);
      await phone.create(
        'New set',
        initial: [phone.setSong(phone.byId['Two.pro']!)],
      );
      await phone.addSongs(copy, [phone.byId['Two.pro']!]);
      expect(
        dropbox.files['Concert copy.lst']!.text,
        'Concert copy\nCharts/One.pro\nTwo.pro\n',
      );
      expect(dropbox.files['New set.lst']!.text, 'New set\nTwo.pro\n');
      await phone.delete(set);
      final imported = await phone.importSong(
        sourceIdentity: phone.source.identity,
        text: '{title: Imported}\n[A]New chart',
      );
      expect(dropbox.files[imported.id]!.text, contains('[A]New chart'));
      await tablet.refresh();
      expect(tablet.orderedSetlists.map((set) => set.name), [
        'Concert copy',
        'New set',
      ]);
      expect(
        tablet.orderedSetlists.first.entries.map((entry) => entry.songId),
        [chart, 'Two.pro'],
      );
      expect(tablet.songText(chart), contains('[D]Edited lyrics'));
      expect(tablet.songText(imported.id), contains('[A]New chart'));

      await tablet.reverseSetlistOrder();
      final reopened = Library(storage: tablet.storage, dropbox: dropbox);
      await reopened.initialize();
      expect(reopened.songText(chart), contains('[D]Edited lyrics'));
      expect(reopened.orderedSetlists.map((set) => set.name), [
        'Concert copy',
        'New set',
      ]);
      await phone.reverseSetlistOrder();
      await reopened.reverseSetlistOrder();
    },
  );
}

class _DropboxFolder extends Dropbox {
  _DropboxFolder(this.files);

  final Map<String, SourceFile> files;
  bool failDownload = false;
  int _revision = 0;

  @override
  Future<SongSource> download(
    String path,
    SongSource previous,
    void Function(int, int) onProgress, {
    String? appKey,
    Future<String?> Function()? readCode,
  }) async {
    if (failDownload) throw const LibraryException('Sync failed');
    return SongSource('dropbox', path, {...files}, account: 'account');
  }

  @override
  Future<SourceFile> upload(
    SongSource source,
    String id,
    String updated,
  ) async {
    _checkRevision(source, id);
    return files[id] = SourceFile(updated, '${++_revision}');
  }

  @override
  Future<void> delete(SongSource source, String id) async {
    _checkRevision(source, id);
    files.remove(id);
  }

  void _checkRevision(SongSource source, String id) {
    if (files[id]?.revision != source.files[id]?.revision) {
      throw const LibraryException('The Dropbox file changed.');
    }
  }
}

class _WidgetTestStorage extends SetlistStorage {
  @override
  Future<void> writeEncoded(String name, String data) async {}
}
