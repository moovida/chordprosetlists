import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'chordpro.dart';
import 'library.dart';

class Dropbox {
  // Public client ID (PKCE flow, no app secret). Override at build time with
  // --dart-define=DROPBOX_APP_KEY=<key>.
  static const defaultAppKey = String.fromEnvironment(
    'DROPBOX_APP_KEY',
    defaultValue: 'p67k17kltk6vqqp',
  );
  static const _mobile = MethodChannel('eu.gantdev.chordprosetlists/dropbox');
  static const _timeout = Duration(seconds: 30);

  Future<SongSource> download(
    String path,
    SongSource previous,
    void Function(int, int) onProgress, {
    String? appKey,
    Future<String?> Function()? readCode,
  }) async {
    return _withClient((client) async {
      final String account;
      final String token;
      String? credentials;
      if (appKey != null && readCode != null) {
        final random = Random.secure();
        final verifier = base64UrlEncode(
          List.generate(32, (_) => random.nextInt(256)),
        ).replaceAll('=', '');
        final challenge = base64UrlEncode(
          sha256.convert(ascii.encode(verifier)).bytes,
        ).replaceAll('=', '');
        final url = Uri.https('www.dropbox.com', '/oauth2/authorize', {
          'client_id': appKey,
          'response_type': 'code',
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'token_access_type': 'offline',
          'scope': 'account_info.read files.metadata.read files.content.read files.content.write',
        });
        try {
          await _mobile.invokeMethod<void>('open', url.toString());
        } on PlatformException {
          throw const LibraryException('Could not open Dropbox sign-in.');
        }
        final code = await readCode();
        if (code == null) {
          throw const LibraryException('Dropbox sign-in was cancelled.');
        }
        final authorization = await _token(client, {
          'client_id': appKey,
          'grant_type': 'authorization_code',
          'code': code,
          'code_verifier': verifier,
        });
        token = authorization['access_token'] as String;
        final user = await _rpc(
          client,
          token,
          'users/get_current_account',
          null,
        );
        account = '${user['account_id']}:$appKey';
        credentials = jsonEncode({
          'appKey': appKey,
          'account': account,
          'refreshToken': authorization['refresh_token'] as String,
        });
      } else {
        final stored = await _credentials();
        account = stored['account'] as String;
        token = await _refresh(client, stored);
      }

      final next = await _download(
        client,
        token,
        account,
        path,
        previous,
        onProgress,
      );
      if (credentials != null) {
        await _mobile.invokeMethod<void>('save', credentials);
      }
      return next;
    });
  }

  Future<void> disconnect() => _mobile.invokeMethod<void>('disconnect');

  Future<SourceFile> upload(SongSource source, String id, String updated) =>
      _withClient((client) async {
        final token = await _writeToken(client, source);
        final revision = source.files[id]?.revision;
        final result = await _request(
          client,
          'content.dropboxapi.com',
          '/2/files/upload',
          token: token,
          arguments: {
            'path': '${_folder(source.path)}/$id',
            'mode': revision == null
                ? 'add'
                : {'.tag': 'update', 'update': revision},
            'strict_conflict': true,
          },
          type: ContentType.binary,
          body: utf8.encode(updated),
          writing: true,
        );
        return SourceFile(updated, _json(result)['rev'] as String);
      });

  Future<void> delete(SongSource source, String id) => _withClient((
    client,
  ) async {
    final revision = source.files[id]?.revision;
    if (revision == null) {
      throw const LibraryException('Sync Dropbox before deleting this file.');
    }
    final token = await _writeToken(client, source);
    await _rpc(client, token, 'files/delete_v2', {
      'path': '${_folder(source.path)}/$id',
      'parent_rev': revision,
    }, writing: true);
  });

  Future<String> _writeToken(HttpClient client, SongSource source) async {
    final stored = await _credentials();
    if (stored['account'] != source.account) {
      throw const LibraryException(
        'Sync the connected Dropbox folder before saving.',
      );
    }
    return _refresh(client, stored);
  }

  Future<Map<String, dynamic>> _credentials() async {
    final stored = await _mobile.invokeMethod<String>('read');
    if (stored == null) {
      throw const LibraryException(
        'Connect your Dropbox account in Library sources.',
      );
    }
    return jsonDecode(stored) as Map<String, dynamic>;
  }

  Future<String> _refresh(
    HttpClient client,
    Map<String, dynamic> stored,
  ) async {
    final data = await _token(client, {
      'client_id': stored['appKey'] as String,
      'grant_type': 'refresh_token',
      'refresh_token': stored['refreshToken'] as String,
    });
    return data['access_token'] as String;
  }

  Future<SongSource> _download(
    HttpClient client,
    String token,
    String account,
    String path,
    SongSource previous,
    void Function(int, int) onProgress,
  ) async {
    final folder = _folder(path);
    var page = await _rpc(client, token, 'files/list_folder', {
      'path': folder,
      'recursive': true,
      'include_non_downloadable_files': false,
    });
    final revisions = <String, String>{};
    while (true) {
      for (final item in page['entries'] as List) {
        if (item['.tag'] != 'file') continue;
        final fullPath = item['path_display'] as String;
        final id = fullPath.substring(folder.length + 1);
        if (id.split('/').any((part) => part.startsWith('.'))) continue;
        if (isSong(id) || isSetlist(id)) revisions[id] = item['rev'] as String;
      }
      if (page['has_more'] != true) break;
      page = await _rpc(client, token, 'files/list_folder/continue', {
        'cursor': page['cursor'],
      });
    }

    final cached =
        previous.kind == 'dropbox' &&
            previous.account == account &&
            previous.path.toLowerCase() == path.toLowerCase()
        ? previous.files
        : const <String, SourceFile>{};
    final entries = revisions.entries.iterator;
    final files = <String, SourceFile>{};
    var done = 0;
    onProgress(0, revisions.length);
    Future<void> worker() async {
      while (entries.moveNext()) {
        final MapEntry(key: id, value: revision) = entries.current;
        final file = cached[id];
        if (file != null && file.revision == revision) {
          files[id] = file;
        } else {
          final bytes = await _request(
            client,
            'content.dropboxapi.com',
            '/2/files/download',
            token: token,
            arguments: {'path': 'rev:$revision'},
          );
          files[id] = SourceFile(decodeSong(bytes), revision);
        }
        onProgress(++done, revisions.length);
      }
    }

    await Future.wait(List.generate(6, (_) => worker()));
    return SongSource('dropbox', path, files, account: account);
  }

  static String _folder(String path) => path == '/' ? '' : path;

  Future<T> _withClient<T>(Future<T> Function(HttpClient) action) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      return await action(client);
    } on SocketException {
      throw const LibraryException(
        'Dropbox is unavailable. Check your connection and try again.',
      );
    } on TimeoutException {
      throw const LibraryException(
        'Dropbox did not respond. Try again when your connection is stable.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _rpc(
    HttpClient client,
    String token,
    String route,
    Map<String, Object?>? arguments, {
    bool writing = false,
  }) async => _json(
    await _request(
      client,
      'api.dropboxapi.com',
      '/2/$route',
      token: token,
      type: ContentType.json,
      body: utf8.encode(jsonEncode(arguments)),
      writing: writing,
    ),
  );

  Future<Map<String, dynamic>> _token(
    HttpClient client,
    Map<String, String> parameters,
  ) async => _json(
    await _request(
      client,
      'api.dropboxapi.com',
      '/oauth2/token',
      type: ContentType('application', 'x-www-form-urlencoded'),
      body: ascii.encode(Uri(queryParameters: parameters).query),
    ),
  );

  Future<List<int>> _request(
    HttpClient client,
    String host,
    String path, {
    String? token,
    Map<String, Object>? arguments,
    ContentType? type,
    List<int>? body,
    bool writing = false,
  }) async {
    final request = await client
        .postUrl(Uri.https(host, path))
        .timeout(_timeout);
    request.followRedirects = false;
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    if (type != null) request.headers.contentType = type;
    if (arguments != null) {
      // Dropbox API arguments in HTTP headers must use ASCII JSON.
      final json = jsonEncode(arguments);
      final asciiJson = json.codeUnits.map((unit) {
        if (unit < 127) return String.fromCharCode(unit);
        return '\\u${unit.toRadixString(16).padLeft(4, '0')}';
      }).join();
      request.headers.set('Dropbox-API-Arg', asciiJson);
    }
    request.contentLength = body?.length ?? 0;
    if (body != null) request.add(body);
    final response = await request.close().timeout(_timeout);
    final bytes = await response
        .timeout(_timeout)
        .expand((chunk) => chunk)
        .toList();
    switch (response.statusCode) {
      case 200:
        return bytes;
      case 400 when path == '/oauth2/token':
        throw const LibraryException(
          'Dropbox sign-in expired or the code was rejected. Start a new sign-in.',
        );
      case 401:
        throw const LibraryException('Reconnect Dropbox and try again.');
      case 403:
        throw const LibraryException(
          'Dropbox denied access. Check the app permissions and reconnect.',
        );
      case 409 when writing:
        throw const LibraryException(
          'Dropbox could not save this change. The file may have changed. Sync now before retrying.',
        );
      case 409 when path == '/2/files/list_folder':
        throw const LibraryException(
          'Dropbox could not open this folder. Check the path relative to the app folder.',
        );
      default:
        throw LibraryException(
          'Dropbox returned HTTP ${response.statusCode}. Try again.',
        );
    }
  }

  Map<String, dynamic> _json(List<int> bytes) =>
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}
