import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'chordpro.dart';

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

class Setlist {
  Setlist(this.id, this.name, this.entries);

  factory Setlist.fromJson(Map<String, dynamic> json) => Setlist(
    json['id'] as String,
    json['name'] as String,
    (json['entries'] as List)
        .map((entry) => SetSong.fromJson(entry as Map<String, dynamic>))
        .toList(),
  );

  final String id;
  String name;
  List<SetSong> entries;

  Map<String, Object> toJson() => {'id': id, 'name': name, 'entries': entries};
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

  String get identity => '$kind:$account:$path';
  String get label => switch (kind) {
    'local' =>
      path
              .split(Platform.pathSeparator)
              .where((part) => part.isNotEmpty)
              .lastOrNull ??
          path,
    'cloud' => path == '/' ? 'pCloud' : 'pCloud · ${path.split('/').last}',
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

class Library extends ChangeNotifier {
  Library({SetlistStorage? storage}) : storage = storage ?? SetlistStorage();

  final SetlistStorage storage;
  final PCloud cloud = PCloud();
  SongSource source = _demo;
  List<Song> songs = [];
  Map<String, Song> byId = {};
  final sets = <Setlist>[];
  final _imports = <String>{};
  final songShifts = <String, int>{};
  bool busy = true;
  String? issue;
  String? progress;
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
        songShifts.addAll((prefs['shifts'] as Map? ?? {}).cast<String, int>());
      }
      final previous = await storage.read('source');
      if (previous != null) source = SongSource.fromJson(previous);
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
        await _replace(await _readLocal(local, source));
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

  Future<void> useFolder(String path) => _load(() => _readLocal(path, source));

  Future<void> refresh() async {
    if (source.kind == 'local') {
      await useFolder(source.path);
    } else if (source.kind == 'cloud') {
      await syncCloud(source.path);
    }
  }

  Future<void> syncCloud(String path, {String? clientId}) => _load(() async {
    if (clientId != null) await cloud.connect(clientId);
    return cloud.download(path, source, (done, total) {
      progress = 'Downloading $done of $total';
      notifyListeners();
    });
  });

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

  Future<void> _replace(SongSource next) async {
    await storage.write('source', next.toJson());
    source = next;
    _index();
    _importLists();
  }

  void _index() {
    songs =
        [
          for (final entry in source.files.entries)
            if (isSong(entry.key)) Song.parse(entry.key, entry.value.text),
        ]..sort((a, b) {
          final result = a.title.trim().toLowerCase().compareTo(
            b.title.trim().toLowerCase(),
          );
          if (result != 0) return result;
          return a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        });
    byId = {for (final song in songs) song.id: song};
  }

  Song? resolve(SetSong entry) => byId[entry.songId];

  String _shiftId(String songId) => '${source.identity}:$songId';
  int shiftFor(String songId) => songShifts[_shiftId(songId)] ?? 0;

  void changeSongKey(String songId, int shift) {
    final key = _shiftId(songId);
    if (shift == 0) {
      songShifts.remove(key);
    } else {
      songShifts[key] = shift;
    }
    _save();
  }

  Setlist create(String name) {
    final set = Setlist(_id(), name, []);
    sets.insert(0, set);
    _save();
    return set;
  }

  Setlist duplicate(Setlist original) {
    var name = '${original.name} copy';
    var counter = 2;
    while (sets.any((set) => set.name == name)) {
      name = '${original.name} copy ${counter++}';
    }
    final copy = Setlist(_id(), name, [...original.entries]);
    sets.insert(sets.indexOf(original) + 1, copy);
    _save();
    return copy;
  }

  void rename(Setlist set, String name) {
    set.name = name;
    _save();
  }

  void delete(Setlist set) {
    sets.remove(set);
    _save();
  }

  void edit(Setlist set, List<SetSong> entries) {
    set.entries = entries;
    _save();
  }

  void addSongs(Setlist set, Iterable<Song> songs) => edit(set, [
    ...set.entries,
    for (final song in songs)
      SetSong(song.id, song.title, shift: shiftFor(song.id)),
  ]);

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

    var changed = false;
    for (final item in source.files.entries) {
      if (!isSetlist(item.key)) continue;
      final importId = '${source.identity}/${item.key}';
      if (_imports.contains(importId)) continue;
      final lines = const LineSplitter()
          .convert(item.value.text.replaceFirst('\uFEFF', ''))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty && !line.startsWith('#'))
          .toList();
      if (lines.isEmpty) continue;
      final entries = <SetSong>[];
      for (final label in lines.skip(1)) {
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
      sets.add(Setlist(_id(), lines.first, entries));
      _imports.add(importId);
      changed = true;
    }
    if (changed) _save();
  }

  void _save() {
    final snapshot = jsonEncode({
      'sets': sets,
      'imports': _imports.toList(),
      'shifts': songShifts,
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
