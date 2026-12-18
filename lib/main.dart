import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chordpro.dart';
import 'dropbox.dart';
import 'editor.dart';
import 'import_song.dart';
import 'library.dart';
import 'performance.dart';
import 'section_styles_dialog.dart';
import 'setlist_export.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChordProSetlistsApp());
}

class ChordProSetlistsApp extends StatefulWidget {
  const ChordProSetlistsApp({super.key, this.library});
  final Library? library;

  @override
  State<ChordProSetlistsApp> createState() => _ChordProSetlistsAppState();
}

class _ChordProSetlistsAppState extends State<ChordProSetlistsApp> {
  late final _library = widget.library ?? Library();
  late final _lightTheme = chordProSetlistsTheme(Brightness.light);
  late final _darkTheme = chordProSetlistsTheme(Brightness.dark);

  @override
  void initState() {
    super.initState();
    if (widget.library == null) _library.initialize();
  }

  @override
  void dispose() {
    if (widget.library == null) _library.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: _library.appearance,
    builder: (context, mode, _) => MaterialApp(
      title: 'chordprosetlists',
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: mode,
      builder: (context, child) => ValueListenableBuilder<SectionStyles>(
        valueListenable: _library.sectionStyles,
        builder: (context, styles, _) =>
            SectionStylesScope(styles: styles, child: child!),
      ),
      home: _Workspace(library: _library),
    ),
  );
}

enum _View { songs, sets }

enum _AppearanceAction { sectionStyles }

enum _SetAction { rename, duplicate, exportZip, exportPdf, delete }

class _Workspace extends StatefulWidget {
  const _Workspace({required this.library});
  final Library library;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  Library get _library => widget.library;
  final _search = TextEditingController();
  _View _view = _View.songs;
  Setlist? _selected;
  String _query = '';
  String _sort = 'Title';
  bool _exporting = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _navigate(_View view, [Setlist? set]) {
    setState(() {
      _view = view;
      _selected = set;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _library,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850;
        final selected = _selected;
        return Scaffold(
          floatingActionButton: selected == null
              ? null
              : FloatingActionButton(
                  tooltip: 'Add songs',
                  onPressed: _library.busy ? null : () => _pickSongs(selected),
                  child: const Icon(Icons.add),
                ),
          body: SafeArea(
            bottom: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  _Sidebar(
                    view: _view,
                    library: _library,
                    selected: _selected,
                    navigate: _navigate,
                    onSource: _showSources,
                    onCreate: _newSet,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TopBar(
                        wide: wide,
                        title: _view == _View.songs
                            ? 'Song library'
                            : _selected?.name ?? 'Setlists',
                        onBack: _selected == null
                            ? null
                            : () => _navigate(_View.sets),
                        source: _library.source.locationLabel,
                        busy: _library.busy,
                        onSource: _showSources,
                        onReload:
                            Library.desktop && _library.source.kind == 'local'
                            ? _library.refresh
                            : null,
                        appearance: _library.appearance.value,
                        onAppearance: _library.setThemeMode,
                        notation: _library.chordNotation,
                        onNotation: _library.setChordNotation,
                        onSectionStyles: () => showSectionStylesDialog(
                          context,
                          _library.sectionStyles.value,
                          _library.setSectionStyles,
                        ),
                      ),
                      if (_library.busy)
                        const LinearProgressIndicator(minHeight: 2),
                      if (_library.issue case final issue?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                          child: _Notice(issue, icon: Icons.error_outline),
                        ),
                      if (_library.busy && _library.progress != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                          child: _Notice(_library.progress!, icon: Icons.sync),
                        ),
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1220),
                            child: switch (_view) {
                              _View.songs => _songsView(wide),
                              _View.sets =>
                                _selected == null
                                    ? _setsView(wide)
                                    : _setView(_selected!, wide),
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  height: constraints.maxHeight < 420 ? 54 : 66,
                  selectedIndex: _view.index,
                  onDestinationSelected: (index) =>
                      _navigate(_View.values[index]),
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.library_music_outlined),
                      selectedIcon: Icon(Icons.library_music),
                      label: 'Library',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.queue_music),
                      selectedIcon: Icon(Icons.playlist_play),
                      label: 'Setlists',
                    ),
                  ],
                ),
        );
      },
    ),
  );

  EdgeInsets _padding(bool wide) =>
      EdgeInsets.fromLTRB(wide ? 33 : 16, 20, wide ? 33 : 16, 24);

  Widget _songsView(bool wide) {
    final terms = _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty);
    final songs = _library.songs
        .where((song) => terms.every(song.searchText.contains))
        .toList();
    if (_sort == 'Artist') {
      songs.sort((a, b) {
        final artist = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        return artist == 0 ? a.title.compareTo(b.title) : artist;
      });
    }
    final content = _padding(wide);
    return CustomScrollView(
      key: const PageStorageKey('library'),
      slivers: [
        SliverPadding(
          padding: content.copyWith(bottom: 0),
          sliver: SliverToBoxAdapter(
            child: _Hero(
              title: 'Song library',
              description:
                  '${_library.songs.length} ${_library.songs.length == 1 ? 'song' : 'songs'} available offline',
              icon: Icons.library_music_outlined,
              action: FilledButton.icon(
                onPressed: _library.busy
                    ? null
                    : Library.desktop
                    ? _chooseFolder
                    : _showSources,
                icon: Icon(
                  Library.desktop
                      ? Icons.folder_open_outlined
                      : Icons.cloud_outlined,
                  size: 19,
                ),
                label: Text(
                  Library.desktop ? 'Choose folder' : 'Library sources',
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(content.left, 22, content.right, 10),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: _Search(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Import song',
                  onPressed: _library.busy ? null : _importSong,
                  icon: const Icon(Icons.file_download_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Sort songs',
                  initialValue: _sort,
                  onSelected: (sort) => setState(() => _sort = sort),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'Title', child: Text('Sort by title')),
                    PopupMenuItem(
                      value: 'Artist',
                      child: Text('Sort by artist'),
                    ),
                  ],
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.palette.surface,
                      borderRadius: BorderRadius.all(Radius.circular(11)),
                      border: Border.fromBorderSide(
                        BorderSide(color: context.palette.border),
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Icon(
                        Icons.sort,
                        size: 22,
                        color: context.palette.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            content.left,
            0,
            content.right,
            content.bottom,
          ),
          sliver: songs.isEmpty
              ? SliverToBoxAdapter(
                  child: _Empty(
                    icon: Icons.music_note_outlined,
                    title: _query.isEmpty
                        ? (_library.busy
                              ? 'Loading songs…'
                              : 'No songs in this folder')
                        : 'No matching songs',
                    detail: _query.isEmpty
                        ? null
                        : 'Try a different title, artist, or tag.',
                  ),
                )
              : SliverList.builder(
                  itemCount: songs.length,
                  itemBuilder: (context, index) {
                    final song = songs[index];
                    return _SongTile(
                      key: ValueKey(song.id),
                      title: song.title,
                      artist: song.artist,
                      musicalKey: song.keyLabel(
                        _library.shiftFor(song.id),
                        notation: _library.chordNotation,
                      ),
                      onOpen: () => _playLibrary(songs, index),
                      trailing: _librarySongActions(song),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _librarySongActions(Song song) {
    if (MediaQuery.sizeOf(context).width < 400) {
      return PopupMenuButton<String>(
        tooltip: 'Song options',
        onSelected: (action) {
          if (action == 'edit') {
            _editSong(song);
          } else {
            _addToSet(song);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'add', child: Text('Add to setlist')),
          PopupMenuItem(
            value: 'edit',
            enabled: !_library.busy,
            child: const Text('Edit song'),
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Edit song',
          icon: const Icon(Icons.edit_outlined),
          onPressed: _library.busy ? null : () => _editSong(song),
        ),
        IconButton(
          tooltip: 'Add to setlist',
          icon: const Icon(Icons.playlist_add),
          onPressed: () => _addToSet(song),
        ),
      ],
    );
  }

  Widget _setsView(bool wide) {
    final padding = _padding(wide);
    final setlists = _library.orderedSetlists;
    final newestFirst = _library.newestSetlistsFirst;
    return CustomScrollView(
      key: const PageStorageKey('setlists'),
      slivers: [
        SliverPadding(
          padding: padding.copyWith(bottom: 16),
          sliver: SliverToBoxAdapter(
            child: _Hero(
              title: 'Setlists',
              description:
                  '${setlists.length} saved ${setlists.length == 1 ? 'setlist' : 'setlists'}',
              icon: Icons.queue_music,
              action: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _newSet,
                    icon: const Icon(Icons.add, size: 19),
                    label: const Text('New setlist'),
                  ),
                  Tooltip(
                    message: 'Reverse date order',
                    child: OutlinedButton.icon(
                      onPressed: _library.reverseSetlistOrder,
                      icon: Icon(
                        newestFirst ? Icons.arrow_downward : Icons.arrow_upward,
                        size: 18,
                      ),
                      label: Text(
                        newestFirst ? 'Newest first' : 'Oldest first',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            padding.left,
            0,
            padding.right,
            padding.bottom,
          ),
          sliver: setlists.isEmpty
              ? const SliverToBoxAdapter(
                  child: _Empty(
                    icon: Icons.queue_music,
                    title: 'No setlists yet',
                    detail:
                        'Create a setlist to put your songs in playing order.',
                  ),
                )
              : SliverList.builder(
                  itemCount: setlists.length,
                  itemBuilder: (context, index) {
                    final set = setlists[index];
                    return _SongTile(
                      key: ValueKey(set.id),
                      title: set.name,
                      artist:
                          '${set.entries.length} ${set.entries.length == 1 ? 'song' : 'songs'}',
                      icon: Icons.queue_music,
                      onOpen: () => _navigate(_View.sets, set),
                      trailing: _setMenu(set),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _setView(Setlist set, bool wide) {
    final padding = _padding(wide);
    return AbsorbPointer(
      absorbing: _library.busy,
      child: ReorderableListView.builder(
        key: ValueKey(set.id),
        padding: set.entries.isEmpty ? padding : padding.copyWith(bottom: 88),
        buildDefaultDragHandles: false,
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Hero(
              title: set.name,
              description:
                  '${set.entries.length} ${set.entries.length == 1 ? 'song' : 'songs'}',
              icon: Icons.queue_music,
              action: FilledButton.icon(
                onPressed: set.entries.isEmpty ? null : () => _playSet(set, 0),
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: const Text('Play set'),
              ),
            ),
            const SizedBox(height: 15),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Playing order',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickSongs(set),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add songs'),
                ),
                _setMenu(set),
              ],
            ),
            const SizedBox(height: 9),
            if (set.entries.isEmpty)
              const _Empty(
                icon: Icons.playlist_add,
                title: 'This setlist is empty',
                detail: 'Add songs from your library.',
              ),
          ],
        ),
        itemCount: set.entries.length,
        onReorderItem: (from, to) => _moveSetSong(set, set.entries[from], to),
        itemBuilder: (context, index) {
          final entry = set.entries[index];
          final song = _library.resolve(entry);
          return _SongTile(
            key: ObjectKey(entry),
            title: song?.title ?? entry.label,
            artist: song == null
                ? 'Song file unavailable'
                : [
                    if (song.artist.isNotEmpty) song.artist,
                    if (entry.writtenKey case final key?)
                      'Setlist key ${song.formatChord(key, 0, notation: _library.chordNotation)}',
                  ].join('  ·  '),
            number: index + 1,
            onNumberDoubleTap: () => _askPosition(set, entry),
            musicalKey: song?.keyLabel(
              entry.shift,
              notation: _library.chordNotation,
            ),
            onOpen: () => _playSet(set, index),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PopupMenuButton<String>(
                  tooltip: 'Song options',
                  onSelected: (action) {
                    if (action == 'move') {
                      _askPosition(set, entry);
                    } else if (action == 'remove') {
                      _saveSetChange(
                        () => _library.edit(
                          set,
                          [...set.entries]..removeAt(index),
                        ),
                      );
                    } else if (action == 'edit' && song != null) {
                      _editSong(song);
                    } else if (action == 'key' && song != null) {
                      _setSongKey(song);
                    } else {
                      _replaceSong(set, index);
                    }
                  },
                  itemBuilder: (_) => [
                    if (set.entries.length > 1)
                      const PopupMenuItem(
                        value: 'move',
                        child: Text('Move to position…'),
                      ),
                    if (song != null)
                      PopupMenuItem(
                        value: 'edit',
                        enabled: !_library.busy,
                        child: const Text('Edit song'),
                      ),
                    if (song != null)
                      const PopupMenuItem(value: 'key', child: Text('Set key')),
                    if (song == null)
                      const PopupMenuItem(
                        value: 'replace',
                        child: Text('Find song'),
                      ),
                    const PopupMenuItem(
                      value: 'remove',
                      child: Text('Remove from setlist'),
                    ),
                  ],
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: 'Drag to reorder',
                    child: SizedBox(
                      width: 38,
                      height: 48,
                      child: Icon(
                        Icons.drag_handle,
                        color: context.palette.muted,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _moveSetSong(Setlist set, SetSong entry, int index) =>
      _saveSetChange(() => _library.moveSong(set, entry, index));

  Future<void> _saveSetChange(Future<void> Function() change) async {
    try {
      await change();
    } catch (error) {
      if (!mounted) return;
      final message = error is LibraryException
          ? error.message
          : 'Could not save the setlist change.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _askPosition(Setlist set, SetSong entry) async {
    if (set.entries.length < 2) return;
    final position = await showDialog<int>(
      context: context,
      builder: (_) => _SongPositionDialog(
        position: set.entries.indexOf(entry) + 1,
        count: set.entries.length,
        title: _library.resolve(entry)?.title ?? entry.label,
      ),
    );
    if (position != null && mounted) {
      await _moveSetSong(set, entry, position - 1);
    }
  }

  Widget _setMenu(Setlist set) => PopupMenuButton<_SetAction>(
    tooltip: 'Setlist options',
    onSelected: (action) => _setAction(set, action),
    itemBuilder: (_) => [
      const PopupMenuItem(value: _SetAction.rename, child: Text('Rename')),
      const PopupMenuItem(
        value: _SetAction.duplicate,
        child: Text('Duplicate'),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: _SetAction.exportZip,
        enabled: !_exporting && !_library.busy,
        child: const Text('Export ChordPro ZIP…'),
      ),
      PopupMenuItem(
        value: _SetAction.exportPdf,
        enabled: !_exporting && !_library.busy && set.entries.isNotEmpty,
        child: const Text('Export A4 PDF…'),
      ),
      const PopupMenuDivider(),
      const PopupMenuItem(value: _SetAction.delete, child: Text('Delete')),
    ],
  );

  Future<void> _setAction(Setlist set, _SetAction action) async {
    switch (action) {
      case _SetAction.rename:
        final name = await _askName('Rename setlist', set.name);
        if (name != null && mounted) {
          await _saveSetChange(() => _library.rename(set, name));
        }
      case _SetAction.duplicate:
        await _saveSetChange(() async {
          final copy = await _library.duplicate(set);
          if (mounted) _navigate(_View.sets, copy);
        });
      case _SetAction.exportZip:
        await _exportSetlist(set, pdf: false);
      case _SetAction.exportPdf:
        await _exportSetlist(set, pdf: true);
      case _SetAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete setlist?'),
            content: Text(
              _library.isDropboxSet(set)
                  ? 'Delete “${set.name}” from Dropbox and synced devices?'
                  : 'Remove “${set.name}” from your setlists?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (confirmed == true && mounted) {
          await _saveSetChange(() async {
            await _library.delete(set);
            if (mounted && _selected == set) _navigate(_View.sets);
          });
        }
    }
  }

  Future<void> _exportSetlist(Setlist set, {required bool pdf}) async {
    if (_exporting || _library.busy) return;
    setState(() => _exporting = true);
    final extension = pdf ? 'pdf' : 'zip';
    final type = pdf ? 'PDF' : 'ZIP';
    try {
      final export = SetlistExport(_library, set);
      final filename = '${export.filenameBase}.$extension';
      final bytes = pdf
          ? await export.pdf(
              await rootBundle.load('assets/fonts/DejaVuSansMono.ttf'),
            )
          : await export.zip();
      if (!mounted) return;
      if (Library.desktop) {
        final location = await getSaveLocation(
          suggestedName: filename,
          acceptedTypeGroups: [
            XTypeGroup(label: type, extensions: [extension]),
          ],
        );
        if (location == null) return;
        await XFile.fromData(bytes, name: filename).saveTo(location.path);
      } else {
        final location = await FilePicker.saveFile(
          dialogTitle: 'Save $type',
          fileName: filename,
          bytes: bytes,
        );
        if (location == null) return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$type export saved.')));
      }
    } catch (error) {
      if (mounted) {
        final message = error is LibraryException
            ? error.message
            : 'Could not export the setlist as $type.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<String?> _askName(String heading, [String initial = '']) =>
      showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(heading, initial),
      );

  Future<void> _newSet() async {
    final name = await _askName('New setlist');
    if (name != null && mounted) {
      await _saveSetChange(() async {
        final set = await _library.create(name);
        if (mounted) _navigate(_View.sets, set);
      });
    }
  }

  Future<List<Song>?> _chooseSongs({bool single = false}) {
    if (context.compactScreen) {
      return Navigator.push<List<Song>>(
        context,
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => _SongPicker(
            songs: _library.songs,
            single: single,
            fullscreen: true,
          ),
        ),
      );
    }
    return showDialog<List<Song>>(
      context: context,
      builder: (_) => _SongPicker(songs: _library.songs, single: single),
    );
  }

  Future<void> _pickSongs(Setlist set) async {
    final songs = await _chooseSongs();
    if (songs != null && songs.isNotEmpty && mounted) {
      await _saveSetChange(() => _library.addSongs(set, songs));
    }
  }

  Future<void> _replaceSong(Setlist set, int index) async {
    final entry = set.entries[index];
    final result = await _chooseSongs(single: true);
    if (result == null || !mounted || !set.entries.contains(entry)) return;
    final song = result.single;
    final entries = [...set.entries];
    entries[entries.indexOf(entry)] = SetSong(
      song.id,
      song.title,
      shift: entry.shift,
    );
    await _saveSetChange(() => _library.edit(set, entries));
  }

  Future<void> _addToSet(Song song) async {
    final picked = await showDialog<Object>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add to setlist'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('+ New setlist'),
          ),
          for (final set in _library.orderedSetlists)
            SimpleDialogOption(
              onPressed: _library.busy
                  ? null
                  : () => Navigator.pop(context, set),
              child: Text(set.name),
            ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    final name = picked is Setlist ? null : await _askName('New setlist');
    if (!mounted || picked is! Setlist && name == null) return;
    await _saveSetChange(() async {
      final Setlist set;
      if (picked is Setlist) {
        set = picked;
        await _library.addSongs(set, [song]);
      } else {
        set = await _library.create(name!, initial: [_library.setSong(song)]);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added ${song.title} to ${set.name}'),
          action: SnackBarAction(
            label: 'Open setlist',
            onPressed: () => _navigate(_View.sets, set),
          ),
        ),
      );
    });
  }

  Future<void> _importSong() async {
    if (!_library.canImportSongs) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choose a local or Dropbox library to import songs.'),
        ),
      );
      await _showSources();
      return;
    }
    final source = _library.source;
    final draft = await showDialog<String>(
      context: context,
      builder: (_) => ImportSongDialog(initialTitle: _query),
    );
    if (draft == null || !mounted) return;
    final song = await Navigator.push<Song>(
      context,
      MaterialPageRoute(
        builder: (_) => SongEditor(
          song: Song.parse('Imported song.pro', draft),
          source: draft,
          isImport: true,
          notation: _library.chordNotation,
          destination: source.isDropbox
              ? 'New file in Dropbox'
              : 'New file in ${source.label}',
          save: (text) =>
              _library.importSong(sourceIdentity: source.identity, text: text),
        ),
      ),
    );
    if (song == null || !mounted) return;
    _search.clear();
    setState(() => _query = '');
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Imported ${song.title}')));
  }

  Future<Song?> _editSong(Song song) async {
    final raw = _library.songText(song.id);
    if (raw == null || _library.busy) return null;
    final source = _library.source;
    return Navigator.push<Song>(
      context,
      MaterialPageRoute(
        builder: (_) => SongEditor(
          song: song,
          notation: _library.chordNotation,
          source: raw,
          destination: switch (source.kind) {
            'local' => song.id,
            'dropbox' => '${song.id} · Saves to Dropbox',
            _ => '${song.filename} · Saved on this device',
          },
          downloaded: source.kind == 'cloud'
              ? source.files[song.id]?.text
              : null,
          save: (updated) => _library.saveSong(
            id: song.id,
            sourceIdentity: source.identity,
            expected: raw,
            updated: updated,
          ),
        ),
      ),
    );
  }

  Future<void> _setSongKey(Song song) async {
    final raw = _library.songText(song.id);
    if (raw == null || _library.busy) return;
    final sourceIdentity = _library.source.identity;
    final suggestion = song.suggestKey(raw);
    final form = GlobalKey<FormState>();
    var key = suggestion ?? song.key ?? '';
    Future<void> submit(BuildContext dialogContext) async {
      if (!form.currentState!.validate()) return;
      Navigator.pop(dialogContext);
      final updated = setSourceKey(raw, key);
      if (updated == raw) return;
      try {
        await _library.saveSong(
          id: song.id,
          sourceIdentity: sourceIdentity,
          expected: raw,
          updated: updated,
        );
      } catch (error) {
        if (!mounted) return;
        final message = error is LibraryException
            ? error.message
            : 'Could not save the song key.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Set key'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(song.title),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: key,
                decoration: InputDecoration(
                  labelText: 'Song key',
                  helperText: suggestion == null
                      ? 'Enter a key such as C, Bb or F#m'
                      : 'Suggested key: $suggestion',
                ),
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                validator: (_) => isKeyName(key)
                    ? null
                    : 'Enter a major or minor key, such as C or F#m.',
                onChanged: (value) => key = value.trim(),
                onFieldSubmitted: (_) => submit(context),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => submit(context),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _playLibrary(List<Song> songs, int start) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Performance(
        items: [
          for (final song in songs)
            PerformanceItem(
              _library.byId[song.id] ?? song,
              song.title,
              _library.shiftFor(song.id),
            ),
        ],
        start: start,
        notation: _library.chordNotation,
        onEdit: _editSong,
        onSaveKey: _library.saveTransposedSong,
      ),
    ),
  );

  void _playSet(Setlist set, int start) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Performance(
        items: [
          for (final entry in set.entries)
            PerformanceItem(
              _library.resolve(entry),
              entry.label,
              entry.shift,
              writtenKey: entry.writtenKey,
            ),
        ],
        start: start,
        notation: _library.chordNotation,
        onEdit: _editSong,
        onSaveKey: _library.saveTransposedSong,
      ),
    ),
  );

  Future<void> _chooseFolder() async {
    try {
      final folder = await getDirectoryPath(
        initialDirectory: _library.source.kind == 'local'
            ? _library.source.path
            : null,
        confirmButtonText: 'Use this folder',
      );
      if (folder == null || !mounted) return;
      await _library.useFolder(folder);
      if (mounted &&
          _selected != null &&
          !_library.orderedSetlists.contains(_selected)) {
        _navigate(_View.sets);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the folder chooser.')),
        );
      }
    }
  }

  Future<void> _showSources() async {
    if (_library.busy) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Library sources'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
            child: Text(
              _library.source.locationLabel,
              style: TextStyle(color: context.palette.muted),
            ),
          ),
          if (_library.source.kind != 'demo')
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'refresh'),
              child: Text(
                _library.source.kind == 'local' ? 'Refresh folder' : 'Sync now',
              ),
            ),
          if (_library.latestSync != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'syncLog'),
              child: const Text('Latest sync log'),
            ),
          if (Library.desktop)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'folder'),
              child: const Text('Choose a local folder…'),
            )
          else ...[
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'dropbox'),
              child: const Text('Set up Dropbox…'),
            ),
            if (_library.source.isDropbox)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, 'disconnectDropbox'),
                child: const Text('Disconnect Dropbox account'),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'cloud'),
              child: const Text('Set up pCloud…'),
            ),
            if (_library.source.kind == 'cloud')
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, 'disconnect'),
                child: const Text('Disconnect pCloud account'),
              ),
          ],
        ],
      ),
    );
    if (!mounted) return;
    final previousLog = _library.latestSync;
    switch (choice) {
      case 'refresh':
        await _library.refresh();
      case 'syncLog':
        if (previousLog != null) await _showSyncLog(previousLog);
      case 'folder':
        await _chooseFolder();
      case 'cloud':
        final settings = await showDialog<(String, String?)>(
          context: context,
          builder: (_) => _CloudDialog(
            path: _library.source.kind == 'cloud'
                ? _library.source.path
                : '/SongBook',
            connected: _library.source.kind == 'cloud',
          ),
        );
        if (settings != null && mounted) {
          await _library.syncCloud(settings.$1, clientId: settings.$2);
        }
      case 'dropbox':
        final settings = await showDialog<(String, String?)>(
          context: context,
          builder: (_) => _CloudDialog(
            path: _library.source.isDropbox ? _library.source.path : '/',
            connected: _library.source.isDropbox,
            dropbox: true,
          ),
        );
        if (settings != null && mounted) {
          await _library.syncDropbox(
            settings.$1,
            appKey: settings.$2,
            readCode: _readDropboxCode,
          );
        }
      case 'disconnectDropbox':
        await _disconnectCloud('Dropbox', _library.dropbox.disconnect);
      case 'disconnect':
        await _disconnectCloud('pCloud', _library.cloud.disconnect);
    }
    if (mounted &&
        _selected != null &&
        !_library.orderedSetlists.contains(_selected)) {
      _navigate(_View.sets);
    }
    final log = _library.latestSync;
    if (mounted && log != null && log != previousLog) {
      await _showSyncLog(log);
    }
  }

  Future<void> _showSyncLog(SyncLog log) => showDialog<void>(
    context: context,
    builder: (context) => _SyncLogDialog(log: log),
  );

  Future<String?> _readDropboxCode() async {
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(
        'Finish Dropbox sign-in',
        '',
        description: 'Approve access in your browser, copy the authorization code, then return here and paste it.',
        label: 'Dropbox authorization code',
        action: 'Connect and sync',
      ),
    );
  }

  Future<void> _disconnectCloud(
    String provider,
    Future<void> Function() disconnect,
  ) async {
    final String message;
    try {
      await disconnect();
      message =
          '$provider disconnected. Downloaded songs are available offline.';
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not disconnect $provider. Try again.')),
        );
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

class _SyncLogDialog extends StatelessWidget {
  const _SyncLogDialog({required this.log});

  final SyncLog log;

  @override
  Widget build(BuildContext context) {
    final time = log.time.toLocal();
    final formats = MaterialLocalizations.of(context);
    final date = formats.formatShortDate(time);
    final clock = formats.formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final groups = [
      ('New files', log.added),
      ('Removed files', log.removed),
      ('Modified files', log.modified),
    ];
    return AlertDialog(
      title: const Text('Latest sync log'),
      content: SizedBox(
        width: 480,
        height: log.hasChanges ? 320 : null,
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(child: Text('$date · $clock')),
            if (!log.hasChanges)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('No file changes.'),
                ),
              ),
            for (final (label, paths) in groups)
              if (paths.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 4),
                    child: Text(
                      '$label (${paths.length})',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: paths.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(paths[index]),
                  ),
                ),
              ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.wide,
    required this.title,
    required this.onBack,
    required this.source,
    required this.busy,
    required this.onSource,
    this.onReload,
    required this.appearance,
    required this.onAppearance,
    required this.notation,
    required this.onNotation,
    required this.onSectionStyles,
  });

  final bool wide;
  final String title;
  final VoidCallback? onBack;
  final String source;
  final bool busy;
  final VoidCallback onSource;
  final VoidCallback? onReload;
  final ThemeMode appearance;
  final ValueChanged<ThemeMode> onAppearance;
  final ChordNotation notation;
  final ValueChanged<ChordNotation> onNotation;
  final VoidCallback onSectionStyles;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 65),
    padding: EdgeInsets.symmetric(horizontal: wide ? 26 : 15, vertical: 6),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.border)),
    ),
    child: Row(
      children: [
        if (onBack != null)
          IconButton(
            tooltip: 'Back to setlists',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
          )
        else if (!wide) ...[
          const _BrandMark(size: 32),
          const SizedBox(width: 9),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                wide || onBack != null ? title : 'chordprosetlists',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              Tooltip(
                message: source,
                excludeFromSemantics: true,
                child: Text(
                  source,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: context.palette.muted),
                ),
              ),
            ],
          ),
        ),
        if (onReload != null)
          IconButton(
            tooltip: 'Reload songs from disk',
            onPressed: busy ? null : onReload,
            icon: const Icon(Icons.refresh),
          ),
        IconButton(
          tooltip: 'Library sources',
          onPressed: busy ? null : onSource,
          icon: Icon(
            Library.desktop ? Icons.folder_open_outlined : Icons.cloud_outlined,
          ),
        ),
        PopupMenuButton<Object>(
          tooltip: 'Appearance',
          enabled: !busy,
          icon: Icon(switch (appearance) {
            ThemeMode.light => Icons.light_mode_outlined,
            ThemeMode.dark => Icons.dark_mode_outlined,
            ThemeMode.system => Icons.brightness_auto_outlined,
          }),
          onSelected: (choice) {
            switch (choice) {
              case ThemeMode mode:
                onAppearance(mode);
              case ChordNotation notation:
                onNotation(notation);
              case _AppearanceAction.sectionStyles:
                onSectionStyles();
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: ThemeMode.light,
              checked: appearance == ThemeMode.light,
              child: const Text('Light'),
            ),
            CheckedPopupMenuItem(
              value: ThemeMode.dark,
              checked: appearance == ThemeMode.dark,
              child: const Text('Dark'),
            ),
            CheckedPopupMenuItem(
              value: ThemeMode.system,
              checked: appearance == ThemeMode.system,
              child: const Text('System'),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem(enabled: false, child: Text('Chord notation')),
            CheckedPopupMenuItem(
              value: ChordNotation.original,
              checked: notation == ChordNotation.original,
              child: const Text('As written'),
            ),
            CheckedPopupMenuItem(
              value: ChordNotation.german,
              checked: notation == ChordNotation.german,
              child: const Text('B/H (German)'),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: _AppearanceAction.sectionStyles,
              child: Text('Chorus & bridge style…'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({this.size = 37});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/app_icon.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.view,
    required this.library,
    required this.selected,
    required this.navigate,
    required this.onSource,
    required this.onCreate,
  });

  final _View view;
  final Library library;
  final Setlist? selected;
  final void Function(_View, [Setlist?]) navigate;
  final VoidCallback onSource;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final setlists = library.orderedSetlists;
    return Container(
      width: 238,
      padding: const EdgeInsets.fromLTRB(14, 17, 14, 12),
      decoration: BoxDecoration(
        color: context.palette.surface,
        border: Border(right: BorderSide(color: context.palette.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                _BrandMark(),
                SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'chordprosetlists',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.55,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 29),
          _nav(
            context,
            Icons.library_music_outlined,
            'Song library',
            view == _View.songs,
            () => navigate(_View.songs),
          ),
          const SizedBox(height: 5),
          _nav(
            context,
            Icons.queue_music,
            'Setlists',
            view == _View.sets && selected == null,
            () => navigate(_View.sets),
          ),
          const SizedBox(height: 22),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Saved setlists',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.palette.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'New setlist',
                  onPressed: onCreate,
                  icon: const Icon(Icons.add, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: setlists.length,
              itemBuilder: (context, index) {
                final set = setlists[index];
                return _nav(
                  context,
                  Icons.notes_rounded,
                  set.name,
                  selected == set,
                  () => navigate(_View.sets, set),
                );
              },
            ),
          ),
          const Divider(height: 12),
          _nav(
            context,
            Icons.settings_outlined,
            'Library sources',
            false,
            library.busy ? null : onSource,
          ),
        ],
      ),
    );
  }

  Widget _nav(
    BuildContext context,
    IconData icon,
    String label,
    bool active,
    VoidCallback? pressed,
  ) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      dense: true,
      minTileHeight: 44,
      minLeadingWidth: 20,
      contentPadding: const EdgeInsets.symmetric(horizontal: 11),
      visualDensity: VisualDensity.compact,
      selected: active,
      selectedColor: context.palette.accent,
      selectedTileColor: context.palette.selection,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      leading: Icon(
        icon,
        size: 19,
        color: active ? context.palette.accent : context.palette.muted,
      ),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      onTap: pressed,
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.title,
    required this.description,
    required this.icon,
    required this.action,
  });
  final String title;
  final String description;
  final IconData icon;
  final Widget action;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: Theme.of(context).brightness == Brightness.dark
            ? const [Color(0xFF273A38), Color(0xFF202B38), Color(0xFF1E2431)]
            : const [Color(0xFFDDEDD7), Color(0xFFE7F0F6), Color(0xFFF3F6FB)],
      ),
      borderRadius: BorderRadius.circular(19),
      border: Border.all(color: context.palette.border),
    ),
    child: Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _StaffLines(context.palette.info)),
        ),
        Padding(
          padding: EdgeInsets.all(context.compactScreen ? 14 : 21),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final wide = bounds.maxWidth >= 530;
              final compact = context.compactScreen;
              final badge = Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  color: context.palette.selection,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: context.palette.accent, size: 21),
              );
              final headingText = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact
                          ? 25
                          : wide
                          ? 41
                          : 31,
                      height: 1.06,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.15,
                    ),
                  ),
                  SizedBox(height: compact ? 4 : 8),
                  Text(
                    description,
                    style: TextStyle(
                      color: context.palette.muted,
                      fontSize: 14,
                    ),
                  ),
                ],
              );
              final heading = compact
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        badge,
                        const SizedBox(width: 10),
                        Expanded(child: headingText),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        badge,
                        const SizedBox(height: 11),
                        headingText,
                      ],
                    );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 18),
                    action,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  SizedBox(height: compact ? 10 : 15),
                  action,
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _StaffLines extends CustomPainter {
  const _StaffLines(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color.withValues(alpha: .18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35;
    for (var index = 0; index < 5; index++) {
      final offset = index * 12.0;
      final path = Path()
        ..moveTo(size.width * .42, size.height + 38 + offset)
        ..cubicTo(
          size.width * .70,
          size.height * .72 + offset,
          size.width * .66,
          size.height * .03 + offset,
          size.width + 12,
          -38 + offset,
        );
      canvas.drawPath(path, stroke);
    }
    final note = Paint()..color = color.withValues(alpha: .22);
    canvas.drawCircle(Offset(size.width * .80, size.height * .43), 5, note);
    canvas.drawCircle(Offset(size.width * .88, size.height * .29), 3.5, note);
  }

  @override
  bool shouldRepaint(_StaffLines oldDelegate) => oldDelegate.color != color;
}

class _Search extends StatelessWidget {
  const _Search({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: 'Search songs, artists, or tags',
      prefixIcon: Icon(Icons.search, color: context.palette.muted, size: 21),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close, size: 19),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
      contentPadding: const EdgeInsets.symmetric(vertical: 13),
      isDense: true,
    ),
  );
}

class _SongTile extends StatelessWidget {
  const _SongTile({
    super.key,
    required this.title,
    required this.artist,
    required this.onOpen,
    required this.trailing,
    this.musicalKey,
    this.number,
    this.onNumberDoubleTap,
    this.icon = Icons.music_note_rounded,
  });

  final String title;
  final String artist;
  final String? musicalKey;
  final int? number;
  final VoidCallback? onNumberDoubleTap;
  final IconData icon;
  final VoidCallback onOpen;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: context.palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: context.palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: 62,
        minLeadingWidth: 35,
        contentPadding: const EdgeInsets.only(left: 12, right: 3),
        leading: _leading(context),
        title: Text(
          title,
          maxLines: MediaQuery.sizeOf(context).width < 500 ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        subtitle: artist.isEmpty
            ? null
            : Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.palette.muted, fontSize: 13),
              ),
        onTap: onOpen,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (musicalKey case final value?)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 65, minWidth: 27),
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.palette.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            trailing,
          ],
        ),
      ),
    ),
  );

  Widget _leading(BuildContext context) {
    final badge = Container(
      width: 35,
      height: 35,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.palette.raised,
        borderRadius: BorderRadius.circular(8),
      ),
      child: number == null
          ? Icon(icon, color: context.palette.info, size: 19)
          : Text(
              '$number',
              style: TextStyle(
                color: context.palette.info,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
    if (onNumberDoubleTap == null) return badge;
    return Tooltip(
      message: 'Double-tap to move song',
      child: InkWell(
        onDoubleTap: onNumberDoubleTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(width: 44, height: 48, child: Center(child: badge)),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, this.detail});
  final IconData icon;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 17),
    child: Column(
      children: [
        Icon(icon, size: 31, color: context.palette.muted),
        const SizedBox(height: 11),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        if (detail case final body?)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.palette.muted),
            ),
          ),
      ],
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {required this.icon});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: Icon(icon, color: context.palette.info),
    title: Text(message),
    tileColor: context.palette.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(
    this.heading,
    this.initial, {
    this.description,
    this.label = 'Setlist name',
    this.action = 'Save',
  });
  final String heading;
  final String initial;
  final String? description;
  final String label;
  final String action;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_name.text.trim().isNotEmpty) Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.heading),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.description case final description?) ...[
          Text(description),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: widget.description == null ? 100 : null,
          autocorrect: widget.description == null,
          decoration: InputDecoration(labelText: widget.label),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty ? null : _submit,
        child: Text(widget.action),
      ),
    ],
  );
}

class _SongPositionDialog extends StatefulWidget {
  const _SongPositionDialog({
    required this.position,
    required this.count,
    required this.title,
  });

  final int position;
  final int count;
  final String title;

  @override
  State<_SongPositionDialog> createState() => _SongPositionDialogState();
}

class _SongPositionDialogState extends State<_SongPositionDialog> {
  late final _initial = widget.position.toString();
  late final _number = TextEditingController.fromValue(
    TextEditingValue(
      text: _initial,
      selection: TextSelection(baseOffset: 0, extentOffset: _initial.length),
    ),
  );
  bool _invalid = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _move() {
    final position = int.tryParse(_number.text);
    if (position == null || position < 1 || position > widget.count) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.pop(context, position);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Move song'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title),
        const SizedBox(height: 12),
        TextField(
          controller: _number,
          autofocus: true,
          textInputAction: TextInputAction.done,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: 'New position',
            helperText: '1–${widget.count}',
            errorText: _invalid
                ? 'Enter a number from 1 to ${widget.count}.'
                : null,
          ),
          onChanged: (_) {
            if (_invalid) setState(() => _invalid = false);
          },
          onSubmitted: (_) => _move(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _move, child: const Text('Move')),
    ],
  );
}

class _SongPicker extends StatefulWidget {
  const _SongPicker({
    required this.songs,
    this.single = false,
    this.fullscreen = false,
  });
  final List<Song> songs;
  final bool single;
  final bool fullscreen;

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  final _search = TextEditingController();
  final _picked = <Song>{};
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.songs
        .where((song) => song.searchText.contains(_query.toLowerCase().trim()))
        .toList();
    final title = Text(widget.single ? 'Find a song' : 'Add songs');
    final content = Column(
      children: [
        _Search(
          controller: _search,
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    'No matching songs',
                    style: TextStyle(color: context.palette.muted),
                  ),
                )
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final song = visible[index];
                    final title = Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    );
                    final subtitle = song.artist.isEmpty
                        ? null
                        : Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          );
                    if (widget.single) {
                      return ListTile(
                        title: title,
                        subtitle: subtitle,
                        onTap: () => Navigator.pop(context, [song]),
                      );
                    }
                    return CheckboxListTile(
                      dense: true,
                      value: _picked.contains(song),
                      title: title,
                      subtitle: subtitle,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 5),
                      onChanged: (checked) => setState(() {
                        if (checked == true) {
                          _picked.add(song);
                        } else {
                          _picked.remove(song);
                        }
                      }),
                    );
                  },
                ),
        ),
      ],
    );
    final addButton = FilledButton(
      onPressed: _picked.isEmpty
          ? null
          : () => Navigator.pop(context, _picked.toList()),
      child: Text(
        _picked.isEmpty
            ? (widget.fullscreen ? 'Add' : 'Add songs')
            : 'Add ${_picked.length}',
      ),
    );
    if (widget.fullscreen) {
      return Scaffold(
        appBar: AppBar(
          title: title,
          actions: [
            if (!widget.single)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: addButton,
              ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: content,
          ),
        ),
      );
    }
    return AlertDialog(
      title: title,
      content: SizedBox(width: 440, height: 390, child: content),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (!widget.single) addButton,
      ],
    );
  }
}

class _CloudDialog extends StatefulWidget {
  const _CloudDialog({
    required this.path,
    required this.connected,
    this.dropbox = false,
  });
  final String path;
  final bool connected;
  final bool dropbox;

  @override
  State<_CloudDialog> createState() => _CloudDialogState();
}

class _CloudDialogState extends State<_CloudDialog> {
  late final _path = TextEditingController(text: widget.path);
  late final _client = TextEditingController(
    text: widget.dropbox ? Dropbox.defaultAppKey : PCloud.defaultClientId,
  );

  String get _provider => widget.dropbox ? 'Dropbox' : 'pCloud';

  @override
  void dispose() {
    _path.dispose();
    _client.dispose();
    super.dispose();
  }

  String get _folder {
    final path = _path.text
        .trim()
        .split('/')
        .where((part) => part.isNotEmpty)
        .join('/');
    return '/$path';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('$_provider library'),
    content: SizedBox(
      width: 410,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.dropbox
                ? 'Sync songs and setlists for offline playing. Saving uploads changes to Dropbox.'
                : 'Download a pCloud folder for offline playing.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _path,
            decoration: InputDecoration(
              labelText: '$_provider folder path',
              hintText: '/SongBook',
              helperText: widget.dropbox
                  ? 'Use / for the root of your app folder.'
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _client,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: widget.dropbox
                  ? 'Dropbox app key'
                  : 'pCloud app client ID',
            ),
          ),
          if (!widget.dropbox) ...[
            const SizedBox(height: 12),
            Text(
              'Add the redirect URI in pCloud My Apps.',
              style: TextStyle(color: context.palette.muted),
            ),
            SelectableText(
              PCloud.callback,
              style: TextStyle(color: context.palette.info),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      if (widget.connected)
        TextButton(
          onPressed: () => Navigator.pop(context, (_folder, null)),
          child: const Text('Sync folder'),
        ),
      FilledButton(
        onPressed: _client.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, (_folder, _client.text.trim())),
        child: const Text('Connect and sync'),
      ),
    ],
  );
}
