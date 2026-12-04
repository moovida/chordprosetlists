import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'chordpro.dart';
import 'library.dart';
import 'performance.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChordProSetlistsApp());
}

class ChordProSetlistsApp extends StatelessWidget {
  const ChordProSetlistsApp({super.key, this.library});
  final Library? library;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'chordprosetlists',
    debugShowCheckedModeBanner: false,
    theme: chordProSetlistsTheme(),
    home: _Workspace(library: library),
  );
}

enum _View { songs, sets }

enum _SetAction { rename, duplicate, delete }

class _Workspace extends StatefulWidget {
  const _Workspace({this.library});
  final Library? library;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  late final _library = widget.library ?? Library();
  final _search = TextEditingController();
  _View _view = _View.songs;
  Setlist? _selected;
  String _query = '';
  String _sort = 'Title';

  @override
  void initState() {
    super.initState();
    if (widget.library == null) _library.initialize();
  }

  @override
  void dispose() {
    _search.dispose();
    if (widget.library == null) _library.dispose();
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
        return Scaffold(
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
                        source: _library.source.label,
                        busy: _library.busy,
                        onSource: _showSources,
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
                  height: 66,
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
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.all(Radius.circular(11)),
                      border: Border.fromBorderSide(BorderSide(color: line)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Icon(Icons.sort, size: 22, color: muted),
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
                      musicalKey: song.keyLabel(_library.shiftFor(song.id)),
                      onOpen: () => _playSong(song),
                      trailing: IconButton(
                        tooltip: 'Add to setlist',
                        icon: const Icon(Icons.playlist_add),
                        onPressed: () => _addToSet(song),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _setsView(bool wide) {
    final padding = _padding(wide);
    return CustomScrollView(
      key: const PageStorageKey('setlists'),
      slivers: [
        SliverPadding(
          padding: padding.copyWith(bottom: 16),
          sliver: SliverToBoxAdapter(
            child: _Hero(
              title: 'Setlists',
              description:
                  '${_library.sets.length} saved ${_library.sets.length == 1 ? 'setlist' : 'setlists'}',
              icon: Icons.queue_music,
              action: FilledButton.icon(
                onPressed: _newSet,
                icon: const Icon(Icons.add, size: 19),
                label: const Text('New setlist'),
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
          sliver: _library.sets.isEmpty
              ? const SliverToBoxAdapter(
                  child: _Empty(
                    icon: Icons.queue_music,
                    title: 'No setlists yet',
                    detail:
                        'Create a setlist to put your songs in playing order.',
                  ),
                )
              : SliverList.builder(
                  itemCount: _library.sets.length,
                  itemBuilder: (context, index) {
                    final set = _library.sets[index];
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
    return ReorderableListView.builder(
      key: ValueKey(set.id),
      padding: padding,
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
      onReorderItem: (from, to) {
        final entries = [...set.entries];
        entries.insert(to, entries.removeAt(from));
        _library.edit(set, entries);
      },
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
                  if (entry.writtenKey case final key?) 'Setlist key $key',
                ].join('  ·  '),
          number: index + 1,
          musicalKey: song?.keyLabel(entry.shift),
          onOpen: () => _playSet(set, index),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PopupMenuButton<String>(
                tooltip: 'Song options',
                onSelected: (action) {
                  if (action == 'remove') {
                    _library.edit(set, [...set.entries]..removeAt(index));
                  } else {
                    _replaceSong(set, index);
                  }
                },
                itemBuilder: (_) => [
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
                child: const Tooltip(
                  message: 'Drag to reorder',
                  child: SizedBox(
                    width: 38,
                    height: 48,
                    child: Icon(Icons.drag_handle, color: muted, size: 20),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _setMenu(Setlist set) => PopupMenuButton<_SetAction>(
    tooltip: 'Setlist options',
    onSelected: (action) => _setAction(set, action),
    itemBuilder: (_) => const [
      PopupMenuItem(value: _SetAction.rename, child: Text('Rename')),
      PopupMenuItem(value: _SetAction.duplicate, child: Text('Duplicate')),
      PopupMenuItem(value: _SetAction.delete, child: Text('Delete')),
    ],
  );

  Future<void> _setAction(Setlist set, _SetAction action) async {
    switch (action) {
      case _SetAction.rename:
        final name = await _askName('Rename setlist', set.name);
        if (name != null && mounted) _library.rename(set, name);
      case _SetAction.duplicate:
        final copy = _library.duplicate(set);
        _navigate(_View.sets, copy);
      case _SetAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Delete setlist?'),
            content: Text('Remove “${set.name}” from your setlists?'),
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
          if (_selected == set) _navigate(_View.sets);
          _library.delete(set);
        }
    }
  }

  Future<String?> _askName(String heading, [String initial = '']) =>
      showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(heading, initial),
      );

  Future<void> _newSet() async {
    final name = await _askName('New setlist');
    if (name != null && mounted) _navigate(_View.sets, _library.create(name));
  }

  Future<void> _pickSongs(Setlist set) async {
    final songs = await showDialog<List<Song>>(
      context: context,
      builder: (_) => _SongPicker(songs: _library.songs),
    );
    if (songs != null && mounted) _library.addSongs(set, songs);
  }

  Future<void> _replaceSong(Setlist set, int index) async {
    final result = await showDialog<List<Song>>(
      context: context,
      builder: (_) => _SongPicker(songs: _library.songs, single: true),
    );
    if (result == null || !mounted) return;
    final song = result.single;
    final entries = [...set.entries];
    entries[index] = SetSong(song.id, song.title, shift: entries[index].shift);
    _library.edit(set, entries);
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
          for (final set in _library.sets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, set),
              child: Text(set.name),
            ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    Setlist? set;
    if (picked is Setlist) {
      set = picked;
    } else {
      final name = await _askName('New setlist');
      if (name != null && mounted) set = _library.create(name);
    }
    if (set == null || !mounted) return;
    _library.addSongs(set, [song]);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added ${song.title} to ${set.name}'),
        action: SnackBarAction(
          label: 'Open setlist',
          onPressed: () => _navigate(_View.sets, set),
        ),
      ),
    );
  }

  void _playSong(Song song) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Performance(
        title: 'Song library',
        items: [PerformanceItem(song, song.title, _library.shiftFor(song.id))],
        start: 0,
        onTranspose: (_, shift) => _library.changeSongKey(song.id, shift),
      ),
    ),
  );

  void _playSet(Setlist set, int start) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Performance(
        title: set.name,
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
        onTranspose: (index, shift) {
          final entries = [...set.entries];
          entries[index] = entries[index].transpose(shift);
          _library.edit(set, entries);
        },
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
      if (folder != null && mounted) await _library.useFolder(folder);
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
              _library.source.kind == 'demo'
                  ? 'Demo library'
                  : _library.source.path,
              style: const TextStyle(color: muted),
            ),
          ),
          if (_library.source.kind != 'demo')
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'refresh'),
              child: Text(
                _library.source.kind == 'cloud' ? 'Sync now' : 'Refresh folder',
              ),
            ),
          if (Library.desktop)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'folder'),
              child: const Text('Choose a local folder…'),
            )
          else ...[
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
    switch (choice) {
      case 'refresh':
        await _library.refresh();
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
      case 'disconnect':
        try {
          await _library.cloud.disconnect();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'pCloud disconnected. Downloaded songs are available offline.',
                ),
              ),
            );
          }
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not disconnect pCloud. Try again.'),
              ),
            );
          }
        }
    }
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
  });

  final bool wide;
  final String title;
  final VoidCallback? onBack;
  final String source;
  final bool busy;
  final VoidCallback onSource;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 65),
    padding: EdgeInsets.symmetric(horizontal: wide ? 26 : 15, vertical: 6),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: line)),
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
          child: Text(
            wide
                ? title
                : onBack == null
                ? 'chordprosetlists'
                : title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
        if (wide)
          TextButton.icon(
            onPressed: busy ? null : onSource,
            icon: Icon(
              Library.desktop ? Icons.folder_outlined : Icons.cloud_outlined,
              size: 18,
            ),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(source, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          )
        else
          IconButton(
            tooltip: 'Library sources',
            onPressed: busy ? null : onSource,
            icon: Icon(
              Library.desktop
                  ? Icons.folder_open_outlined
                  : Icons.cloud_outlined,
            ),
          ),
      ],
    ),
  );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({this.size = 37});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: lime,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(Icons.graphic_eq_rounded, color: ink, size: size * .63),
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
  Widget build(BuildContext context) => Container(
    width: 238,
    padding: const EdgeInsets.fromLTRB(14, 17, 14, 12),
    decoration: const BoxDecoration(
      color: panel,
      border: Border(right: BorderSide(color: line)),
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
          Icons.library_music_outlined,
          'Song library',
          view == _View.songs,
          () => navigate(_View.songs),
        ),
        const SizedBox(height: 5),
        _nav(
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
              const Expanded(
                child: Text(
                  'Saved setlists',
                  style: TextStyle(
                    fontSize: 12,
                    color: muted,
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
            itemCount: library.sets.length,
            itemBuilder: (context, index) {
              final set = library.sets[index];
              return _nav(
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
          Icons.settings_outlined,
          'Library sources',
          false,
          library.busy ? null : onSource,
        ),
      ],
    ),
  );

  Widget _nav(
    IconData icon,
    String label,
    bool active,
    VoidCallback? pressed,
  ) => ListTile(
    dense: true,
    minTileHeight: 44,
    minLeadingWidth: 20,
    contentPadding: const EdgeInsets.symmetric(horizontal: 11),
    visualDensity: VisualDensity.compact,
    selected: active,
    selectedColor: lime,
    selectedTileColor: const Color(0xFF2C3B32),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    leading: Icon(icon, size: 19, color: active ? lime : muted),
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
      gradient: const LinearGradient(
        colors: [Color(0xFF273A38), Color(0xFF202B38), Color(0xFF1E2431)],
      ),
      borderRadius: BorderRadius.circular(19),
      border: Border.all(color: const Color(0xFF394852)),
    ),
    child: Stack(
      children: [
        const Positioned.fill(child: CustomPaint(painter: _StaffLines())),
        Padding(
          padding: const EdgeInsets.all(21),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final wide = bounds.maxWidth >= 530;
              final heading = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 35,
                    height: 35,
                    decoration: BoxDecoration(
                      color: const Color(0xFF394E41),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, color: lime, size: 21),
                  ),
                  const SizedBox(height: 11),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: wide ? 41 : 31,
                      height: 1.06,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.15,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    style: const TextStyle(color: muted, fontSize: 14),
                  ),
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
                children: [heading, const SizedBox(height: 15), action],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _StaffLines extends CustomPainter {
  const _StaffLines();

  @override
  void paint(Canvas canvas, Size size) {
    final color = Paint()
      ..color = const Color(0x285A9F93)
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
      canvas.drawPath(path, color);
    }
    final note = Paint()..color = const Color(0x3373BF9F);
    canvas.drawCircle(Offset(size.width * .80, size.height * .43), 5, note);
    canvas.drawCircle(Offset(size.width * .88, size.height * .29), 3.5, note);
  }

  @override
  bool shouldRepaint(_StaffLines oldDelegate) => false;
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
      prefixIcon: const Icon(Icons.search, color: muted, size: 21),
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
    this.icon = Icons.music_note_rounded,
  });

  final String title;
  final String artist;
  final String? musicalKey;
  final int? number;
  final IconData icon;
  final VoidCallback onOpen;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: const BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: 62,
        minLeadingWidth: 35,
        contentPadding: const EdgeInsets.only(left: 12, right: 3),
        leading: Container(
          width: 35,
          height: 35,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: raised,
            borderRadius: BorderRadius.circular(8),
          ),
          child: number == null
              ? Icon(icon, color: sky, size: 19)
              : Text(
                  '$number',
                  style: const TextStyle(
                    color: sky,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        subtitle: artist.isEmpty
            ? null
            : Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: muted, fontSize: 13),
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
                  style: const TextStyle(
                    color: lime,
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
        Icon(icon, size: 31, color: muted),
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
              style: const TextStyle(color: muted),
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
    leading: Icon(icon, color: sky),
    title: Text(message),
    tileColor: panel,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.heading, this.initial);
  final String heading;
  final String initial;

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
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 100,
      decoration: const InputDecoration(labelText: 'Setlist name'),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty ? null : _submit,
        child: const Text('Save'),
      ),
    ],
  );
}

class _SongPicker extends StatefulWidget {
  const _SongPicker({required this.songs, this.single = false});
  final List<Song> songs;
  final bool single;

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
    return AlertDialog(
      title: Text(widget.single ? 'Find a song' : 'Add songs'),
      content: SizedBox(
        width: 440,
        height: 390,
        child: Column(
          children: [
            _Search(
              controller: _search,
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: visible.isEmpty
                  ? const Center(
                      child: Text(
                        'No matching songs',
                        style: TextStyle(color: muted),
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
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 5,
                          ),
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
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (!widget.single)
          FilledButton(
            onPressed: _picked.isEmpty
                ? null
                : () => Navigator.pop(context, _picked.toList()),
            child: Text(
              _picked.isEmpty ? 'Add songs' : 'Add ${_picked.length}',
            ),
          ),
      ],
    );
  }
}

class _CloudDialog extends StatefulWidget {
  const _CloudDialog({required this.path, required this.connected});
  final String path;
  final bool connected;

  @override
  State<_CloudDialog> createState() => _CloudDialogState();
}

class _CloudDialogState extends State<_CloudDialog> {
  late final _path = TextEditingController(text: widget.path);
  final _client = TextEditingController(text: PCloud.defaultClientId);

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
    title: const Text('pCloud library'),
    content: SizedBox(
      width: 410,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Download a pCloud folder for offline playing.'),
          const SizedBox(height: 14),
          TextField(
            controller: _path,
            decoration: const InputDecoration(
              labelText: 'pCloud folder path',
              hintText: '/SongBook',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _client,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'pCloud app client ID',
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Add the redirect URI in pCloud My Apps.',
            style: TextStyle(color: muted),
          ),
          const SelectableText(PCloud.callback, style: TextStyle(color: sky)),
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
