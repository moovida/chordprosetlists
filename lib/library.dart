import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'chordpro.dart';
import 'dropbox.dart';
import 'theme.dart' show SectionStyles;

class SetSong {
  const SetSong(this.songId, this.label, {this.shift = 0});

  factory SetSong.fromJson(Map<String, dynamic> json) => SetSong(
    json['song'] as String,
    json['label'] as String,
    shift: json['shift'] as int? ?? 0,
  );

  final String songId;
  final String label;
  final int shift;

  String? get writtenKey => _writtenKey.firstMatch(label)?[1];

  static final _writtenKey = RegExp(r'\s+\[([A-H][#b♯♭]?(?:m|min|maj)?)\]$');

  SetSong transpose(int value) => SetSong(songId, label, shift: value);

  Map<String, Object> toJson() => {
    'song': songId,
    'label': label,
    'shift': shift,
  };
}

class _PlaylistFile {
  const _PlaylistFile(this.root, this.path, this.text);

  factory _PlaylistFile.fromJson(Map<String, dynamic> json) => _PlaylistFile(
    json['root'] as String,
    json['path'] as String,
    json['text'] as String,
  );

  final String root;
  final String path;
  final String text;

  Map<String, String> toJson() => {'root': root, 'path': path, 'text': text};
}

class _PlaylistDocument {
  _PlaylistDocument(String text)
    : newline = _lineBreak.firstMatch(text)?.group(0) ?? '\n',
      lines = text.split(_lineBreak);

  static final _lineBreak = RegExp(r'\r\n|\n|\r');
  final String newline;
  final List<String> lines;

  static bool _isEntry(String line) {
    final trimmed = line.trim();
    return trimmed.isNotEmpty && !trimmed.startsWith('#');
  }

  late final int _header = lines.indexWhere(_isEntry);
  String? get title => _header < 0 ? null : lines[_header].trim();
  Iterable<String> get labels => _header < 0
      ? const []
      : lines.skip(_header + 1).where(_isEntry).map((line) => line.trim());

  String withOrder(List<String> labels, {String? title}) {
    final order = labels.iterator;
    final original = {
      for (final line in lines.skip(_header + 1).where(_isEntry))
        line.trim(): line,
    };
    final result = lines.take(_header + 1).toList();
    if (title != null && title != this.title) result[_header] = title;
    var lastSong = result.length;
    for (final line in lines.skip(_header + 1)) {
      if (!_isEntry(line)) {
        result.add(line);
      } else {
        if (order.moveNext()) {
          result.add(original[order.current] ?? order.current);
        }
        lastSong = result.length;
      }
    }
    final extras = <String>[];
    while (order.moveNext()) {
      extras.add(original[order.current] ?? order.current);
    }
    result.insertAll(lastSong, extras);
    return result.join(newline);
  }
}

class Setlist {
  Setlist(this.id, this.name, this.entries);

  factory Setlist.fromJson(Map<String, dynamic> json) =>
      Setlist(
          json['id'] as String,
          json['name'] as String,
          (json['entries'] as List)
              .map((entry) => SetSong.fromJson(entry as Map<String, dynamic>))
              .toList(),
        )
        .._file = json['file'] is Map<String, dynamic>
            ? _PlaylistFile.fromJson(json['file'] as Map<String, dynamic>)
            : null;

  final String id;
  String name;
  List<SetSong> entries;
  _PlaylistFile? _file;

  static final _datePattern = RegExp(
    r'(?<!\d)(\d{1,4})[-_./](\d{1,2})[-_./](\d{1,4})(?!\d)',
  );
  static final _yearPattern = RegExp(r'^\s*(\d{4})(?!\d|[-_./]\d)');

  int? get _dateKey {
    for (final match in _datePattern.allMatches(name)) {
      final first = match[1]!;
      final last = match[3]!;
      final yearFirst = first.length == 4 && last.length <= 2;
      if (!yearFirst && (last.length != 4 || first.length > 2)) continue;
      final year = int.parse(yearFirst ? first : last);
      final month = int.parse(match[2]!);
      final day = int.parse(yearFirst ? last : first);
      final date = DateTime.utc(year, month, day);
      if (year > 0 &&
          date.year == year &&
          date.month == month &&
          date.day == day) {
        return year * 10000 + month * 100 + day;
      }
    }
    final year = int.tryParse(_yearPattern.firstMatch(name)?[1] ?? '');
    return year == null || year == 0 ? null : year * 10000;
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'entries': entries,
    'file': ?_file,
  };
}

class SourceFile {
  const SourceFile(this.text, [this.revision]);

  final String text;
  final String? revision;

  factory SourceFile.fromJson(Map<String, dynamic> json) =>
      SourceFile(json['text'] as String, json['revision'] as String?);

  Map<String, Object?> toJson() => {'text': text, 'revision': revision};
}

class SongSource {
  const SongSource(this.kind, this.path, this.files, {this.account = ''});

  final String kind;
  final String path;
  final String account;
  final Map<String, SourceFile> files;

  bool get isDropbox => kind == 'dropbox';
  String get identity =>
      '$kind:$account:${isDropbox ? path.toLowerCase() : path}';
  String get locationLabel => switch (kind) {
    'local' => path,
    'cloud' => 'pCloud · $path',
    'dropbox' => 'Dropbox · $path',
    _ => label,
  };

  String get label => switch (kind) {
    'local' =>
      path
              .split(Platform.pathSeparator)
              .where((part) => part.isNotEmpty)
              .lastOrNull ??
          path,
    'cloud' => path == '/' ? 'pCloud' : 'pCloud · ${path.split('/').last}',
    'dropbox' => path == '/' ? 'Dropbox' : 'Dropbox · ${path.split('/').last}',
    _ => 'Demo library',
  };

  factory SongSource.fromJson(Map<String, dynamic> json) => SongSource(
    json['kind'] as String,
    json['path'] as String,
    (json['files'] as Map<String, dynamic>).map(
      (path, file) =>
          MapEntry(path, SourceFile.fromJson(file as Map<String, dynamic>)),
    ),
    account: json['account'] as String? ?? '',
  );

  Map<String, Object> toJson() => {
    'kind': kind,
    'path': path,
    'account': account,
    'files': files,
  };
}

class SyncLog {
  SyncLog._(
    this.time,
    List<String> added,
    List<String> removed,
    List<String> modified,
  ) : added = List.unmodifiable(added),
      removed = List.unmodifiable(removed),
      modified = List.unmodifiable(modified);

  factory SyncLog._between(SongSource previous, SongSource next) {
    final before = previous.identity == next.identity
        ? previous.files
        : const <String, SourceFile>{};
    final added = <String>[];
    final modified = <String>[];
    for (final MapEntry(key: path, value: file) in next.files.entries) {
      final old = before[path];
      if (old == null) {
        added.add(path);
      } else if (old.text != file.text) {
        modified.add(path);
      }
    }
    final removed = before.keys.where((path) => !next.files.containsKey(path));
    return SyncLog._(
      DateTime.now(),
      added..sort(),
      removed.toList()..sort(),
      modified..sort(),
    );
  }

  factory SyncLog._fromJson(Map<String, dynamic> json) => SyncLog._(
    DateTime.parse(json['time'] as String),
    (json['added'] as List).cast<String>(),
    (json['removed'] as List).cast<String>(),
    (json['modified'] as List).cast<String>(),
  );

  final DateTime time;
  final List<String> added;
  final List<String> removed;
  final List<String> modified;

  bool get hasChanges =>
      added.isNotEmpty || removed.isNotEmpty || modified.isNotEmpty;

  Map<String, Object> _toJson() => {
    'time': time.toUtc().toIso8601String(),
    'added': added,
    'removed': removed,
    'modified': modified,
  };
}

class Library extends ChangeNotifier {
  Library({SetlistStorage? storage, Dropbox? dropbox})
    : storage = storage ?? SetlistStorage(),
      dropbox = dropbox ?? Dropbox();

  final SetlistStorage storage;
  final PCloud cloud = PCloud();
  final Dropbox dropbox;
  final appearance = ValueNotifier(ThemeMode.dark);
  ChordNotation chordNotation = ChordNotation.original;
  final sectionStyles = ValueNotifier(const SectionStyles());
  SongSource source = _demo;
  List<Song> songs = [];
  Map<String, Song> byId = {};
  final sets = <Setlist>[];
  bool _newestSetlistsFirst = true;
  final _imports = <String>{};
  final songShifts = <String, int>{};
  final _songEdits = <String, String>{};
  bool busy = true;
  String? issue;
  String? progress;
  SyncLog? _latestSync;
  SyncLog? get latestSync => _latestSync;
  Future<void> _pendingSave = Future<void>.value();

  static bool get desktop =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  Future<void> initialize() async {
    try {
      await storage.open();
      final prefs = await storage.read('setlists');
      if (prefs != null) {
        sets.addAll(
          (prefs['sets'] as List).map(
            (item) => Setlist.fromJson(item as Map<String, dynamic>),
          ),
        );
        _imports.addAll((prefs['imports'] as List).cast<String>());
        _newestSetlistsFirst = prefs['newestSetlistsFirst'] != false;
        songShifts.addAll((prefs['shifts'] as Map? ?? {}).cast<String, int>());
        appearance.value =
            ThemeMode.values.asNameMap()[prefs['themeMode']] ?? ThemeMode.dark;
        chordNotation =
            ChordNotation.values.asNameMap()[prefs['chordNotation']] ??
            ChordNotation.original;
        sectionStyles.value = SectionStyles.fromJson(prefs['sectionStyles']);
      }
      final edits = await storage.read('song-edits');
      if (edits != null) _songEdits.addAll(edits.cast<String, String>());
      final previous = await storage.read('source');
      if (previous != null) source = SongSource.fromJson(previous);
      if (previous?['latestSync'] case final Map<String, dynamic> log) {
        _latestSync = SyncLog._fromJson(log);
      }
      _index();
      final samplePath = Platform.environment['HOME'] == null
          ? null
          : '${Platform.environment['HOME']}/TMP/SongBook';
      final local = source.kind == 'local'
          ? source.path
          : previous == null &&
                desktop &&
                samplePath != null &&
                await Directory(samplePath).exists()
          ? samplePath
          : null;
      if (local != null) {
        await _replace(await _readLocal(local, source), preserveEmptyLog: true);
      } else {
        _importLists();
      }
    } catch (error) {
      issue = _message(error);
    } finally {
      if (songs.isEmpty && source.kind == 'demo') _index();
      busy = false;
      notifyListeners();
    }
  }

  void setThemeMode(ThemeMode mode) {
    if (appearance.value == mode) return;
    appearance.value = mode;
    _save();
  }

  void setChordNotation(ChordNotation notation) {
    if (chordNotation == notation) return;
    chordNotation = notation;
    _save();
  }

  void setSectionStyles(SectionStyles styles) {
    if (sectionStyles.value == styles) return;
    sectionStyles.value = styles;
    _save();
  }

  @override
  void dispose() {
    appearance.dispose();
    sectionStyles.dispose();
    super.dispose();
  }

  Future<void> useFolder(String path) => _load(() => _readLocal(path, source));

  Future<void> refresh() async {
    if (source.kind == 'local') {
      await useFolder(source.path);
    } else if (source.kind == 'cloud') {
      await syncCloud(source.path);
    } else if (source.isDropbox) {
      await syncDropbox(source.path);
    }
  }

  Future<void> syncCloud(String path, {String? clientId}) => _load(() async {
    if (clientId != null) await cloud.connect(clientId);
    return cloud.download(path, source, (done, total) {
      progress = 'Downloading $done of $total';
      notifyListeners();
    });
  });

  Future<void> syncDropbox(
    String path, {
    String? appKey,
    Future<String?> Function()? readCode,
  }) => _load(
    () => dropbox.download(
      path,
      source,
      (done, total) {
        progress = 'Downloading $done of $total';
        notifyListeners();
      },
      appKey: appKey,
      readCode: readCode,
    ),
  );

  Future<void> _load(Future<SongSource> Function() read) async {
    if (busy) return;
    busy = true;
    progress = 'Reading song library…';
    issue = null;
    notifyListeners();
    try {
      await _replace(await read());
    } catch (error) {
      issue = _message(error);
    } finally {
      busy = false;
      progress = null;
      notifyListeners();
    }
  }

  static String _message(Object error) => switch (error) {
    LibraryException(:final message) => message,
    FileSystemException(:final message) =>
      'Could not read or save your library. $message',
    SocketException() || TimeoutException() =>
      'Connection interrupted. Your cached songs are available.',
    _ => 'Could not finish the operation. Check your source and try again.',
  };

  Future<void> _replace(
    SongSource next, {
    bool preserveEmptyLog = false,
  }) async {
    final changes = SyncLog._between(source, next);
    final log =
        preserveEmptyLog &&
            !changes.hasChanges &&
            source.identity == next.identity
        ? _latestSync
        : changes;
    await _writeSource(next, log);
    source = next;
    _latestSync = log;
    _index();
    _importLists();
  }

  Future<void> _writeSource(SongSource value, SyncLog? log) => storage.write(
    'source',
    {...value.toJson(), 'latestSync': ?log?._toJson()},
  );

  void _index() {
    songs =
        [
          for (final entry in source.files.entries)
            if (isSong(entry.key)) Song.parse(entry.key, songText(entry.key)!),
        ]..sort((a, b) {
          final result = a.title.trim().toLowerCase().compareTo(
            b.title.trim().toLowerCase(),
          );
          if (result != 0) return result;
          return a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        });
    byId = {for (final song in songs) song.id: song};
  }

  String? songText(String id) {
    final original = source.files[id]?.text;
    if (original == null) return null;
    return _songEdits[_songKey(id)] ?? original;
  }

  bool get canImportSongs => source.kind == 'local' || source.isDropbox;

  Future<Song> importSong({
    required String sourceIdentity,
    required String text,
  }) async {
    if (busy) {
      throw const LibraryException('The library is busy. Try again shortly.');
    }
    if (!canImportSongs || source.identity != sourceIdentity) {
      throw const LibraryException(
        'Choose a local or Dropbox library before saving this chart.',
      );
    }
    if (text.trim().isEmpty) {
      throw const LibraryException('Enter the chart text before saving.');
    }
    final chart = Song.parse('Imported song.pro', text);
    final name = [
      chart.title,
      if (chart.artist.isNotEmpty) chart.artist,
    ].join(' - ');
    busy = true;
    issue = null;
    notifyListeners();
    try {
      final basename = _fileBasename(name, fallback: 'Imported song');
      final known = source.files.keys.map((path) => path.toLowerCase()).toSet();
      var id = '$basename.pro';
      var suffix = 2;
      while (known.contains(id.toLowerCase()) ||
          !source.isDropbox &&
              await FileSystemEntity.type(
                    '${source.path}${Platform.pathSeparator}$id',
                    followLinks: false,
                  ) !=
                  FileSystemEntityType.notFound) {
        id = '$basename ${suffix++}.pro';
      }
      final saved = source.isDropbox
          ? await dropbox.upload(source, id, text)
          : await _writeLocalFile(source.path, id, null, text);
      await _updateCachedFile(id, saved);
      _index();
      _importLists();
      return byId[id]!;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<Song> saveTransposedSong(String id, int shift) async {
    final song = byId[id];
    final current = songText(id);
    if (song == null || current == null) {
      throw const LibraryException(
        'The chart is unavailable. Reopen it before saving.',
      );
    }
    if (song.transposedKey(shift) == null) {
      throw const LibraryException(
        'Add a key or chord to the chart before saving a transposition.',
      );
    }
    return saveSong(
      id: id,
      sourceIdentity: source.identity,
      expected: current,
      updated: song.transposeSource(current, shift),
      resetKeyOffsets: true,
    );
  }

  Future<Song> saveSong({
    required String id,
    required String sourceIdentity,
    required String expected,
    required String updated,
    bool resetKeyOffsets = false,
  }) async {
    if (busy) {
      throw const LibraryException(
        'The library is busy. Try saving again shortly.',
      );
    }
    final original = source.files[id]?.text;
    if (source.identity != sourceIdentity ||
        original == null ||
        songText(id) != expected ||
        !isSong(id)) {
      throw const LibraryException(
        'This chart has changed since you opened it. Copy your edits before reopening the chart.',
      );
    }
    busy = true;
    issue = null;
    notifyListeners();
    try {
      if (source.kind == 'local') {
        final saved = await _writeLocalFile(source.path, id, original, updated);
        await _updateCachedFile(id, saved);
      } else if (source.isDropbox) {
        final saved = await dropbox.upload(source, id, updated);
        await _updateCachedFile(id, saved);
      } else {
        await storage.writeOfflineChart(
          source,
          id,
          updated,
          previousEdit: _songEdits[_songKey(id)],
          create: resetKeyOffsets,
        );
        final edits = {..._songEdits};
        final key = _songKey(id);
        if (updated == original) {
          edits.remove(key);
        } else {
          edits[key] = updated;
        }
        await storage.write('song-edits', edits);
        _songEdits
          ..clear()
          ..addAll(edits);
      }
      if (resetKeyOffsets) {
        var changed = songShifts.remove(_songKey(id)) != null;
        for (final set in sets) {
          if (!_isSetlistAvailable(set) ||
              !set.entries.any(
                (entry) => entry.songId == id && entry.shift != 0,
              )) {
            continue;
          }
          set.entries = [
            for (final entry in set.entries)
              if (entry.songId == id) entry.transpose(0) else entry,
          ];
          changed = true;
        }
        if (changed) {
          _save();
          await _pendingSave;
        }
      }
      _index();
      return byId[id]!;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Song? resolve(SetSong entry) => byId[entry.songId];

  String _songKey(String songId) => '${source.identity}:$songId';
  int shiftFor(String songId) => songShifts[_songKey(songId)] ?? 0;

  void changeSongKey(String songId, int shift) {
    final key = _songKey(songId);
    if (shift == 0) {
      songShifts.remove(key);
    } else {
      songShifts[key] = shift;
    }
    _save();
  }

  bool get newestSetlistsFirst => _newestSetlistsFirst;

  bool _isSetlistAvailable(Setlist set) {
    final file = set._file;
    if (file == null) return true;
    if (isDropboxSet(set)) return file.root == source.identity;

    // Imported and app-created playlists in a song folder are tracked by
    // source. Playlists written to the app's offline storage are shared.
    final folderImport = 'local::${file.root}/${file.path}';
    return !_imports.contains(folderImport) ||
        (source.kind == 'local' && file.root == source.path);
  }

  List<Setlist> get orderedSetlists {
    final dated = [
      for (final set in sets)
        if (_isSetlistAvailable(set)) (set: set, date: set._dateKey),
    ];
    dated.sort((left, right) {
      final order = switch ((left.date, right.date)) {
        (null, null) => 0,
        (null, _) => 1,
        (_, null) => -1,
        (final a?, final b?) =>
          _newestSetlistsFirst ? b.compareTo(a) : a.compareTo(b),
      };
      if (order != 0) return order;
      return left.set.name.toLowerCase().compareTo(
        right.set.name.toLowerCase(),
      );
    });
    return [for (final entry in dated) entry.set];
  }

  Future<void> reverseSetlistOrder() {
    _newestSetlistsFirst = !_newestSetlistsFirst;
    _save();
    return _pendingSave;
  }

  Future<Setlist> create(String name, {List<SetSong>? initial}) async {
    final set = Setlist(_id(), name, initial ?? []);
    if (source.isDropbox) await _saveDropboxPlaylist(set, name, set.entries);
    sets.insert(0, set);
    _save();
    return set;
  }

  Future<Setlist> duplicate(Setlist original) async {
    var name = '${original.name} copy';
    var counter = 2;
    while (sets.any((set) => set.name == name)) {
      name = '${original.name} copy ${counter++}';
    }
    final copy = Setlist(_id(), name, [...original.entries]);
    if (source.isDropbox) await _saveDropboxPlaylist(copy, name, copy.entries);
    sets.insert(sets.indexOf(original) + 1, copy);
    _save();
    return copy;
  }

  Future<void> rename(Setlist set, String name) async {
    if (isDropboxSet(set)) await _saveDropboxPlaylist(set, name, set.entries);
    set.name = name;
    _save();
  }

  Future<void> delete(Setlist set) async {
    if (isDropboxSet(set)) {
      await _changeDropboxPlaylist(set, () async {
        final path = set._file!.path;
        await dropbox.delete(source, path);
        await _updateCachedFile(path, null);
      });
    }
    sets.remove(set);
    _save();
  }

  Future<void> edit(Setlist set, List<SetSong> entries) async {
    if (isDropboxSet(set)) await _saveDropboxPlaylist(set, set.name, entries);
    set.entries = entries;
    _save();
  }

  SetSong setSong(Song song) =>
      SetSong(song.id, song.title, shift: shiftFor(song.id));

  Future<void> addSongs(Setlist set, Iterable<Song> songs) =>
      edit(set, [...set.entries, ...songs.map(setSong)]);

  bool isDropboxSet(Setlist set) =>
      set._file?.root.startsWith('dropbox:') ?? false;

  Future<void> _changeDropboxPlaylist(
    Setlist set,
    Future<void> Function() change,
  ) async {
    if (busy) {
      throw const LibraryException('The library is busy. Try again shortly.');
    }
    final file = set._file;
    if (!source.isDropbox ||
        (file != null &&
            (file.root != source.identity ||
                source.files[file.path]?.text != file.text))) {
      throw const LibraryException(
        'This Dropbox setlist changed. Sync now and try again.',
      );
    }

    busy = true;
    issue = null;
    notifyListeners();
    try {
      await change();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _saveDropboxPlaylist(
    Setlist set,
    String name,
    List<SetSong> entries,
  ) => _changeDropboxPlaylist(set, () async {
    final file = set._file;
    final document = file == null ? null : _PlaylistDocument(file.text);
    final known = document?.labels.toSet() ?? {};
    final labels = [
      for (final entry in entries)
        if (known.contains(entry.label) && set.entries.contains(entry))
          entry.label
        else
          _dropboxPlaylistLabel(entry),
    ];
    final path = file?.path ?? _newDropboxPlaylistPath(name);
    final text = document == null
        ? [name, ...labels, ''].join('\n')
        : document.withOrder(labels, title: name);
    if (file?.text == text) return;
    final saved = await dropbox.upload(source, path, text);
    await _updateCachedFile(path, saved);
    set._file = _PlaylistFile(source.identity, path, saved.text);
  });

  String _newDropboxPlaylistPath(String name) {
    final basename = _fileBasename(name, fallback: 'Setlist');
    final known = source.files.keys.map((path) => path.toLowerCase()).toSet();
    var filename = '$basename.lst';
    var suffix = 2;
    while (known.contains(filename.toLowerCase())) {
      filename = '$basename ${suffix++}.lst';
    }
    return filename;
  }

  String _dropboxPlaylistLabel(SetSong entry) {
    final song = resolve(entry);
    if (song == null) return entry.label;
    final key =
        entry.writtenKey ??
        (entry.shift == 0 ? null : song.transposedKey(entry.shift));
    return key == null ? song.id : '${song.id} [$key]';
  }

  Future<void> _updateCachedFile(String id, SourceFile? saved) async {
    final files = {...source.files};
    if (saved == null) {
      files.remove(id);
    } else {
      files[id] = saved;
    }
    source = SongSource(
      source.kind,
      source.path,
      files,
      account: source.account,
    );
    try {
      await _writeSource(source, _latestSync);
    } on FileSystemException {
      issue = 'The file was saved. The offline cache could not be updated.';
    }
  }

  Future<void> moveSong(Setlist set, SetSong entry, int to) async {
    if (busy) {
      throw const LibraryException(
        'The library is busy. Try moving the song again shortly.',
      );
    }
    final from = set.entries.indexOf(entry);
    if (!sets.contains(set) || from < 0 || to < 0 || to >= set.entries.length) {
      throw const LibraryException(
        'The setlist changed. Choose the song position again.',
      );
    }
    if (from == to) return;

    final entries = [...set.entries];
    entries.insert(to, entries.removeAt(from));
    if (isDropboxSet(set)) {
      await edit(set, entries);
      await _pendingSave;
      return;
    }
    busy = true;
    notifyListeners();
    try {
      final original = set._file;
      if (original != null) {
        final document = _PlaylistDocument(original.text);
        final knownLabels = document.labels.toSet();
        final text = document.withOrder([
          for (final item in entries)
            if (knownLabels.contains(item.label))
              item.label
            else
              _playlistLabel(item),
        ]);
        await _writeLocalFile(
          original.root,
          original.path,
          original.text,
          text,
        );
        set._file = _PlaylistFile(original.root, original.path, text);
      } else {
        set._file = await _createPlaylistFile(set, entries);
      }
      await edit(set, entries);
      await _pendingSave;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  String _playlistLabel(SetSong entry) {
    final song = resolve(entry);
    // Keep imported references, including symbols in their key annotations.
    if (song == null || entry.label != song.title || song.artist.isEmpty) {
      return entry.label;
    }
    return '${song.title} - ${song.artist}';
  }

  Future<_PlaylistFile> _createPlaylistFile(
    Setlist set,
    List<SetSong> entries,
  ) async {
    final local = source.kind == 'local';
    final folder = local
        ? Directory(source.path)
        : await storage.playlistDirectory();
    final root = await folder.resolveSymbolicLinks();
    final basename = _fileBasename(set.name, fallback: 'Setlist');
    var filename = '$basename.lst';
    var suffix = 2;
    while ((local && source.files.containsKey(filename)) ||
        await FileSystemEntity.type(
              '$root${Platform.pathSeparator}$filename',
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
      filename = '$basename ${suffix++}.lst';
    }
    final text = [
      set.name,
      for (final entry in entries) _playlistLabel(entry),
      '',
    ].join('\n');
    await _writeLocalFile(root, filename, null, text);
    if (local) _imports.add('${source.identity}/$filename');
    return _PlaylistFile(root, filename, text);
  }

  String _fileBasename(String name, {required String fallback}) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceFirst(RegExp(r'^[.\s]+'), '');
    return cleaned.isEmpty
        ? fallback
        : String.fromCharCodes(cleaned.runes.take(60));
  }

  void _importLists() {
    final known = <String, Set<String>>{};
    for (final song in songs) {
      final names = {
        song.id,
        song.filename,
        stem(song.id),
        song.title,
        '${song.title} - ${song.artist}',
        '${song.artist} - ${song.title}',
        if (song.subtitle.isNotEmpty) '${song.title} - ${song.subtitle}',
      };
      for (final name in names) {
        known.putIfAbsent(_normalize(name), () => {}).add(song.id);
      }
    }

    String? match(String path) {
      if (byId.containsKey(path)) return path;
      final matches = known[_normalize(path)];
      if (matches == null || matches.isEmpty) return null;
      if (matches.length == 1) return matches.single;
      final candidates = matches.toList()..sort();
      final chart = source.files[candidates.first]!.text;
      if (!candidates.every(
        (candidate) => source.files[candidate]!.text == chart,
      )) {
        return null;
      }
      // Either file displays the same chart. Prefer the artist-title filename.
      return candidates.firstWhere((id) {
        final song = byId[id]!;
        return _normalize(stem(id)) ==
            _normalize('${song.artist} ${song.title}');
      }, orElse: () => candidates.first);
    }

    List<SetSong> parseEntries(Iterable<String> labels) {
      final entries = <SetSong>[];
      for (final label in labels) {
        final path = label
            .replaceFirst(SetSong._writtenKey, '')
            .replaceAll('\\', '/');
        final id = match(path) ?? match(path.split('/').last) ?? '';
        final entry = SetSong(id, label);
        final song = byId[id];
        final german = song?.germanNotes ?? false;
        final original = pitchOf(song?.key, german: german);
        final target = pitchOf(entry.writtenKey, german: german);
        if (original == null || target == null) {
          entries.add(entry);
        } else {
          final distance = (target - original) % 12;
          entries.add(entry.transpose(distance > 6 ? distance - 12 : distance));
        }
      }
      return entries;
    }

    var changed = false;
    final documents = {
      for (final item in source.files.entries)
        if (isSetlist(item.key)) item.key: _PlaylistDocument(item.value.text),
    };
    if (source.isDropbox) {
      sets.removeWhere((set) {
        final file = set._file;
        if (file == null ||
            file.root != source.identity ||
            documents[file.path]?.title != null) {
          return false;
        }
        changed = true;
        return true;
      });
      for (final item in documents.entries) {
        final title = item.value.title;
        if (title == null) continue;
        final id = item.key;
        final text = source.files[id]!.text;
        final linked = sets
            .where(
              (set) =>
                  set._file?.root == source.identity && set._file?.path == id,
            )
            .firstOrNull;
        final entries = parseEntries(item.value.labels);
        if (linked != null &&
            linked._file!.text == text &&
            _sameEntries(linked.entries, entries)) {
          continue;
        }
        final set = linked ?? Setlist(_id(), title, entries);
        set.name = title;
        set.entries = entries;
        set._file = _PlaylistFile(source.identity, id, text);
        if (linked == null) sets.add(set);
        changed = true;
      }
      if (changed) _save();
      return;
    }

    for (final item in documents.entries) {
      final document = item.value;
      final title = document.title;
      if (title == null) continue;
      final id = item.key;
      final importId = '${source.identity}/$id';
      final text = source.files[id]!.text;
      final localFile = source.kind == 'local'
          ? _PlaylistFile(source.path, id, text)
          : null;

      if (_imports.contains(importId)) {
        if (localFile == null) continue;
        final linked = sets
            .where(
              (set) =>
                  set._file?.root == localFile.root && set._file?.path == id,
            )
            .firstOrNull;
        if (linked != null) {
          if (linked._file!.text == text) {
            // The list is unchanged, but songs may have been added or renamed
            // since it was imported: link entries that still have no song.
            final fresh = {
              for (final entry in parseEntries(document.labels))
                entry.label: entry,
            };
            final missing = linked.entries.where(
              (entry) =>
                  !byId.containsKey(entry.songId) &&
                  byId.containsKey(fresh[entry.label]?.songId),
            );
            if (missing.isNotEmpty) {
              linked.entries = [
                for (final entry in linked.entries)
                  if (byId.containsKey(entry.songId))
                    entry
                  else
                    fresh[entry.label] ?? entry,
              ];
              changed = true;
            }
            continue;
          }
          if (_PlaylistDocument(linked._file!.text).title != title) {
            linked.name = title;
          }
          final prior = <String, List<SetSong>>{};
          final oldLabels = _PlaylistDocument(linked._file!.text).labels
              .toSet();
          for (final entry in linked.entries) {
            final label = oldLabels.contains(entry.label)
                ? entry.label
                : _playlistLabel(entry);
            prior.putIfAbsent(label, () => []).add(entry);
          }
          linked.entries = [
            for (final entry in parseEntries(document.labels))
              if (prior[entry.label]?.isNotEmpty ?? false)
                entry.transpose(prior[entry.label]!.removeAt(0).shift)
              else
                entry,
          ];
          linked._file = localFile;
          changed = true;
        } else if (documents.values
                .where((other) => other.title == title)
                .length ==
            1) {
          // Older versions saved copies without remembering their original path.
          final matches = sets
              .where((set) => set.name == title && set._file == null)
              .toList();
          final labels = document.labels.toSet();
          if (matches.length == 1 &&
              matches.single.entries.any(
                (entry) => labels.contains(entry.label),
              )) {
            matches.single._file = localFile;
            changed = true;
          }
        }
        continue;
      }

      sets.add(
        Setlist(_id(), title, parseEntries(document.labels)).._file = localFile,
      );
      _imports.add(importId);
      changed = true;
    }
    if (changed) _save();
  }

  bool _sameEntries(List<SetSong> left, List<SetSong> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      final a = left[index];
      final b = right[index];
      if (a.songId != b.songId || a.label != b.label || a.shift != b.shift) {
        return false;
      }
    }
    return true;
  }

  void _save() {
    final snapshot = jsonEncode({
      'sets': sets,
      'imports': _imports.toList(),
      'shifts': songShifts,
      'themeMode': appearance.value.name,
      'chordNotation': chordNotation.name,
      'sectionStyles': sectionStyles.value.toJson(),
      'newestSetlistsFirst': _newestSetlistsFirst,
    });
    _pendingSave = _pendingSave.then((_) async {
      try {
        await storage.writeEncoded('setlists', snapshot);
      } catch (error) {
        issue = _message(error);
        notifyListeners();
      }
    });
    notifyListeners();
  }
}

String _id() => List.generate(
  16,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

String _normalize(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[‘’`]'), "'")
    .replaceAll(RegExp(r'[‐–—_]'), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

class LibraryException implements Exception {
  const LibraryException(this.message);
  final String message;
}

class SetlistStorage {
  SetlistStorage([this._directory]);

  Directory? _directory;

  Future<void> open() async {
    if (_directory != null) return;
    final support = await getApplicationSupportDirectory();
    _directory = await Directory('${support.path}/chordprosetlists')
        .create(recursive: true);
    if (Platform.isLinux) {
      await _restoreLinuxData(support);
    }
  }

  Future<void> _restoreLinuxData(Directory support) async {
    final previous = [
      Directory('${support.path}/stagebook'),
      Directory(
        '${support.parent.path}/org.hydrologis.chordprosetlists/stagebook',
      ),
    ];
    for (final name in ['setlists', 'source']) {
      if (await File('${_directory!.path}/$name.json').exists()) continue;
      for (final directory in previous) {
        final file = File('${directory.path}/$name.json');
        if (await file.exists()) {
          await writeEncoded(name, await file.readAsString());
          break;
        }
      }
    }
  }

  Future<Directory> playlistDirectory() =>
      Directory('${_directory!.path}/playlists').create(recursive: true);

  Future<void> writeOfflineChart(
    SongSource source,
    String id,
    String text, {
    required String? previousEdit,
    required bool create,
  }) async {
    final separator = Platform.pathSeparator;
    final folders = [
      'charts',
      source.kind,
      if (source.account.isNotEmpty) source.account.replaceAll(':', '-'),
      for (final part in source.path.split('/'))
        if (part.isNotEmpty) 'folder-$part',
      'songs',
      ...id.split('/'),
    ];
    if (folders.any(
      (part) =>
          part.isEmpty ||
          part == '.' ||
          part == '..' ||
          part.contains(separator),
    )) {
      throw const LibraryException(
        'The chart cannot be saved at its offline path.',
      );
    }
    final relative = folders.join('/');
    final root = await _directory!.resolveSymbolicLinks();
    final file = File('$root$separator${folders.join(separator)}');
    final exists = await file.exists();
    if (!exists && !create) return;

    String? expected;
    if (exists) {
      expected = previousEdit ?? decodeSong(await file.readAsBytes());
    } else {
      await file.parent.create(recursive: true);
    }
    await _writeLocalFile(root, relative, expected, text);
  }

  Future<Map<String, dynamic>?> read(String name) async {
    final file = File('${_directory!.path}/$name.json');
    if (!await file.exists()) return null;
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> write(String name, Map<String, Object> value) =>
      writeEncoded(name, jsonEncode(value));

  Future<void> writeEncoded(String name, String data) async {
    final file = File('${_directory!.path}/$name.json');
    final pending = File('${file.path}.tmp');
    await pending.writeAsString(data, flush: true);
    await pending.rename(file.path);
  }
}

Future<SongSource> _readLocal(String path, SongSource previous) async {
  final root = await Directory(path).resolveSymbolicLinks();
  final prefix = root.endsWith(Platform.pathSeparator)
      ? root
      : '$root${Platform.pathSeparator}';
  final files = <String, SourceFile>{};
  await for (final entity in Directory(
    root,
  ).list(recursive: true, followLinks: false)) {
    if (entity is! File || !isSong(entity.path) && !isSetlist(entity.path)) {
      continue;
    }
    final id = entity.path
        .substring(prefix.length)
        .replaceAll(Platform.pathSeparator, '/');
    if (id.split('/').any((part) => part.startsWith('.'))) continue;
    final stat = await entity.stat();
    final revision = '${stat.modified.microsecondsSinceEpoch}:${stat.size}';
    final cached = previous.kind == 'local' && previous.path == root
        ? previous.files[id]
        : null;
    files[id] = cached?.revision == revision
        ? cached!
        : SourceFile(decodeSong(await entity.readAsBytes()), revision);
  }
  return SongSource('local', root, files);
}

Future<SourceFile> _writeLocalFile(
  String root,
  String id,
  String? expected,
  String updated,
) async {
  final separator = Platform.pathSeparator;
  final prefix = root.endsWith(separator) ? root : '$root$separator';
  final file = File('$prefix${id.replaceAll('/', separator)}');
  if (await file.parent.resolveSymbolicLinks() != file.parent.path) {
    throw const LibraryException(
      'The file path has changed. Refresh the folder and try again.',
    );
  }
  Future<List<int>?> readExisting() async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) {
      throw const LibraryException(
        'The path no longer points to a regular file.',
      );
    }
    return file.readAsBytes();
  }

  final before = await readExisting();
  const conflict = LibraryException(
    'The file has changed on disk. Refresh the folder before trying again.',
  );
  if ((before == null ? null : decodeSong(before)) != expected) throw conflict;
  List<int> encoded = utf8.encode(updated);
  if (before != null) {
    try {
      utf8.decode(before);
      const bom = [0xef, 0xbb, 0xbf];
      if (!updated.startsWith('\uFEFF') &&
          before.length >= 3 &&
          listEquals(before.take(3).toList(), bom)) {
        encoded = [...bom, ...encoded];
      }
    } on FormatException {
      if (updated.codeUnits.every((unit) => unit <= 255)) {
        encoded = latin1.encode(updated);
      }
    }
  }

  final scratch = await file.parent.createTemp('.chordprosetlists-');
  try {
    final pending = File('${scratch.path}${separator}content');
    if (Platform.isLinux && before != null) {
      final copy = await Process.run('cp', [
        '--preserve=mode',
        '--',
        file.path,
        pending.path,
      ]);
      if (copy.exitCode != 0) {
        throw const LibraryException(
          'Could not prepare an editable copy of this file. Check its permissions.',
        );
      }
    }
    await pending.writeAsBytes(encoded, flush: true);
    if (await file.parent.resolveSymbolicLinks() != file.parent.path ||
        !listEquals(before, await readExisting())) {
      throw conflict;
    }
    final stat = await pending.stat();
    await pending.rename(file.path);
    return SourceFile(
      decodeSong(encoded),
      '${stat.modified.microsecondsSinceEpoch}:${stat.size}',
    );
  } finally {
    try {
      await scratch.delete(recursive: true);
    } on FileSystemException {
      // A temporary folder cleanup failure does not invalidate a saved chart.
    }
  }
}

class PCloud {
  static const callbackScheme = 'eu.gantdev.chordprosetlists';
  static const callback = '$callbackScheme://oauth';
  static const defaultClientId = String.fromEnvironment('PCLOUD_CLIENT_ID');
  static const _servers = {'api.pcloud.com', 'eapi.pcloud.com'};
  static const _mobile = MethodChannel('eu.gantdev.chordprosetlists/cloud');

  Future<void> connect(String clientId) async {
    final random = Random.secure();
    final state = base64UrlEncode(
      List.generate(32, (_) => random.nextInt(256)),
    );
    final auth = Uri.https('my.pcloud.com', '/oauth2/authorize', {
      'response_type': 'token',
      'client_id': clientId,
      'redirect_uri': callback,
      'state': state,
    });
    final String response;
    try {
      response = (await _mobile.invokeMethod<String>(
        'authorize',
        auth.toString(),
      ))!;
    } catch (_) {
      throw const LibraryException(
        'pCloud sign-in did not finish. Check the client ID and redirect URI, or try again.',
      );
    }
    final redirect = Uri.parse(response);
    final data = Uri.splitQueryString(redirect.fragment);
    final token = data['access_token'];
    final host = data['hostname'];
    final user = data['uid'];
    if (redirect.scheme != callbackScheme ||
        redirect.host != 'oauth' ||
        token == null ||
        token.isEmpty ||
        !_servers.contains(host) ||
        user == null ||
        data['state'] != state) {
      throw const LibraryException(
        'pCloud did not return valid sign-in details.',
      );
    }
    await _mobile.invokeMethod<void>(
      'save',
      jsonEncode({'token': token, 'host': host, 'user': user}),
    );
  }

  Future<void> disconnect() => _mobile.invokeMethod<void>('disconnect');

  Future<SongSource> download(
    String path,
    SongSource previous,
    void Function(int, int) onProgress,
  ) async {
    final stored = await _mobile.invokeMethod<String>('read');
    if (stored == null) {
      throw const LibraryException(
        'Connect your pCloud account in Library sources.',
      );
    }
    final credentials = jsonDecode(stored) as Map<String, dynamic>;
    final host = credentials['host'] as String;
    if (!_servers.contains(host)) {
      throw const LibraryException('Reconnect your pCloud account.');
    }
    final account = '$host:${credentials['user']}';
    final token = credentials['token'] as String;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      Future<Map<String, dynamic>> api(
        String method,
        Map<String, String> parameters,
      ) async {
        final body = await _get(
          http,
          Uri.https(host, '/$method', parameters),
          token: token,
        );
        final data = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
        if (data['result'] != 0) {
          throw LibraryException(
            'pCloud could not $method (error ${data['result']}). Check the folder and account.',
          );
        }
        return data;
      }

      final root = await api('listfolder', {'path': path, 'recursive': '1'});
      final candidates = <String, Map<String, dynamic>>{};
      void collect(Map<String, dynamic> folder, String prefix) {
        for (final item in (folder['contents'] as List? ?? const [])) {
          final file = item as Map<String, dynamic>;
          final name = file['name'] as String;
          if (name.startsWith('.')) continue;
          final id = '$prefix$name';
          if (file['isfolder'] == true) {
            collect(file, '$id/');
          } else if (isSong(id) || isSetlist(id)) {
            candidates[id] = file;
          }
        }
      }

      collect(root['metadata'] as Map<String, dynamic>, '');
      final queue = candidates.entries.iterator;
      final files = <String, SourceFile>{};
      final cache =
          previous.kind == 'cloud' &&
              previous.account == account &&
              previous.path == path
          ? previous.files
          : const <String, SourceFile>{};
      var done = 0;
      onProgress(0, candidates.length);
      Future<void> worker() async {
        while (queue.moveNext()) {
          final entry = queue.current;
          final meta = entry.value;
          final revision =
              '${meta['fileid']}:${meta['hash']}:${meta['modified']}:${meta['size']}';
          final cached = cache[entry.key];
          if (cached?.revision == revision) {
            files[entry.key] = cached!;
          } else {
            final link = await api('getfilelink', {
              'fileid': '${meta['fileid']}',
            });
            final downloadHost = (link['hosts'] as List).first as String;
            final downloadPath = link['path'] as String;
            if (!RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(downloadHost) ||
                !downloadPath.startsWith('/')) {
              throw const LibraryException(
                'pCloud returned an invalid download link.',
              );
            }
            final url = Uri.parse('https://$downloadHost$downloadPath');
            files[entry.key] = SourceFile(
              decodeSong(await _get(http, url)),
              revision,
            );
          }
          onProgress(++done, candidates.length);
        }
      }

      await Future.wait(List.generate(6, (_) => worker()), eagerError: true);
      return SongSource('cloud', path, files, account: account);
    } finally {
      http.close(force: true);
    }
  }

  Future<List<int>> _get(HttpClient client, Uri uri, {String? token}) async {
    const timeout = Duration(seconds: 30);
    final request = await client.getUrl(uri).timeout(timeout);
    if (token != null) {
      request.followRedirects = false;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    final response = await request.close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok) {
      throw LibraryException('pCloud returned HTTP ${response.statusCode}.');
    }
    return response.timeout(timeout).expand((bytes) => bytes).toList();
  }
}

const _demo = SongSource('demo', '', {
  'Morning Light.pro': SourceFile('''{title: Morning Light}
{artist: chordprosetlists demo}
{key: G}
{comment: Intro}
[G]   [D/F#]   [Em7]   [Cadd9]

[G]Meet me where the [D/F#]river bends
[Em7]Take the long way [Cadd9]home
[G]There's a light be[D/F#]yond the trees
[Em7]Calling us to [Cadd9]roam

{start_of_chorus}
[C]Morning light, [G]lead us on
[Em7]Sing it till the [D]night is gone
[C]Every road has a [G]song to play
[Am7]Carry it into the [D]day
{end_of_chorus}

{comment: Outro}
[G]   [D/F#]   [Em7]   [Cadd9]   [G]
'''),
  'Slow Current.pro': SourceFile('''{title: Slow Current}
{artist: chordprosetlists demo}
{key: Am}
[Am]Slow current, [F]take your time
[C]Follow the shore[G]line
[Am]Night falls on the [F]water
[C]We keep drifting [G]on
'''),
});
