import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'chordpro.dart';
import 'library.dart' show LibraryException;
import 'sheet.dart';
import 'theme.dart';

class PerformanceItem {
  PerformanceItem(this.song, this.label, this.shift, {this.writtenKey});
  Song? song;
  final String label;
  final String? writtenKey;
  int shift;
}

class Performance extends StatefulWidget {
  const Performance({
    super.key,
    required this.items,
    required this.start,
    required this.onSaveKey,
    required this.onEdit,
    this.notation = ChordNotation.original,
  });

  final List<PerformanceItem> items;
  final int start;
  final Future<Song> Function(String songId, int shift) onSaveKey;
  final Future<Song?> Function(Song song) onEdit;
  final ChordNotation notation;

  @override
  State<Performance> createState() => _PerformanceState();
}

class _PerformanceState extends State<Performance> {
  late final PageController _pages;
  late final _items = widget.items;
  late int _index;
  bool? _fitOverride;
  bool get _fit => _fitOverride ?? !context.compactScreen;
  bool _chords = true;
  final _songsShowingTabs = <String>{};
  bool _controlsVisible = false;
  double _zoom = 1;

  double get _desktopHeaderHeight =>
      (MediaQuery.textScalerOf(context).scale(34) + 6).clamp(
        kMinInteractiveDimension,
        double.infinity,
      );

  Future<void> _awake(bool value) async {
    try {
      await WakelockPlus.toggle(enable: value);
    } on PlatformException {
      // The sheet remains available if the system declines the wake lock.
    } on MissingPluginException {
      // Some test and desktop environments have no wake lock provider.
    }
  }

  static const _window = MethodChannel('eu.gantdev.chordprosetlists/window');

  Future<void> _fullscreen(bool enabled) async {
    try {
      if (Platform.isAndroid) {
        await _window.invokeMethod<void>('setFullscreen', enabled);
      } else if (Platform.isIOS) {
        await SystemChrome.setEnabledSystemUIMode(
          enabled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      }
    } on PlatformException {
      // The song still fills the available app window.
    } on MissingPluginException {
      // The widget can run without a native window, including in tests.
    }
  }

  @override
  void initState() {
    super.initState();
    _index = widget.start;
    _pages = PageController(initialPage: _index);
    _awake(true);
    _fullscreen(true);
  }

  @override
  void dispose() {
    _awake(false);
    _fullscreen(false);
    _pages.dispose();
    super.dispose();
  }

  void _go(int index, {bool jump = false}) {
    if (index < 0 || index >= _items.length || !_pages.hasClients) return;
    if (jump) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
  }

  @override
  Widget build(BuildContext context) {
    final item = _items[_index];
    final desktop = switch (Theme.of(context).platform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      _ => false,
    };
    final compactWindow = MediaQuery.sizeOf(context).width < 790;
    final showFooter = _controlsVisible && (!desktop || compactWindow);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _go(_index + 1),
        const SingleActivator(LogicalKeyboardKey.space): _toggleControls,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: desktop ? _desktopHeaderHeight : 0,
                  ),
                  child: Semantics(
                    hint: desktop && !compactWindow
                        ? null
                        : _controlsVisible
                        ? 'Hide song controls'
                        : 'Show song controls',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: desktop && !compactWindow ? null : _toggleControls,
                      child: PageView.builder(
                        controller: _pages,
                        scrollBehavior: const MaterialScrollBehavior().copyWith(
                          dragDevices: {
                            PointerDeviceKind.touch,
                            PointerDeviceKind.mouse,
                            PointerDeviceKind.stylus,
                            PointerDeviceKind.trackpad,
                          },
                        ),
                        itemCount: _items.length,
                        onPageChanged: (index) =>
                            setState(() => _index = index),
                        itemBuilder: (context, index) =>
                            _songPage(_items[index]),
                      ),
                    ),
                  ),
                ),
              ),
              if (desktop)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _desktopHeader(item, compact: compactWindow),
                )
              else if (_controlsVisible)
                Positioned(top: 0, left: 0, right: 0, child: _toolbar(item)),
              if (showFooter && (!_fit || _items.length > 1))
                Positioned(bottom: 0, left: 0, right: 0, child: _footer()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _songPage(PerformanceItem item) {
    final song = item.song;
    if (song == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.music_off, color: context.palette.muted, size: 38),
              const SizedBox(height: 12),
              Text(
                item.label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24),
              ),
              Text(
                'Song file unavailable in this library.',
                style: TextStyle(color: context.palette.muted),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.compactScreen ? 12 : 19,
        vertical: 8,
      ),
      child: ChordSheet(
        key: ValueKey(song.id),
        song: song,
        notation: widget.notation,
        shift: item.shift,
        showChords: _chords,
        showTabs: _songsShowingTabs.contains(song.id),
        fit: _fit,
        zoom: _zoom,
      ),
    );
  }

  Widget _songTitle(PerformanceItem item, {bool centered = false}) {
    final song = item.song;
    final details = [
      if (song != null && song.artist.isNotEmpty) song.artist,
      if (song?.capo case final capo?) 'Capo $capo',
      if (item.writtenKey case final key?)
        'Setlist key ${song?.formatChord(key, 0, notation: widget.notation) ?? key}',
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          song?.title ?? item.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        if (details.isNotEmpty)
          Text(
            details.join('  ·  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: context.palette.muted),
          ),
      ],
    );
  }

  List<Widget> _chartActions(PerformanceItem item) {
    final song = item.song;
    final tabsVisible = _songsShowingTabs.contains(song?.id);
    return [
      IconButton(
        tooltip: _chords ? 'Hide chords' : 'Show chords',
        isSelected: _chords,
        selectedIcon: Icon(Icons.piano_outlined, color: context.palette.accent),
        icon: const Icon(Icons.piano_off_outlined),
        onPressed: () => setState(() => _chords = !_chords),
      ),
      if (song != null && song.hasTabs)
        IconButton(
          tooltip: tabsVisible ? 'Hide tabs' : 'Show tabs',
          isSelected: tabsVisible,
          icon: Text(
            'TAB',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: tabsVisible ? context.palette.accent : null,
            ),
          ),
          onPressed: () => setState(() {
            if (tabsVisible) {
              _songsShowingTabs.remove(song.id);
            } else {
              _songsShowingTabs.add(song.id);
            }
          }),
        ),
      IconButton(
        tooltip: _fit ? 'Switch to scroll mode' : 'Fit whole song',
        isSelected: _fit,
        selectedIcon: Icon(Icons.fit_screen, color: context.palette.accent),
        icon: const Icon(Icons.fit_screen_outlined),
        onPressed: () => setState(() => _fitOverride = !_fit),
      ),
      if (song != null) ...[
        TextButton(
          onPressed: () => _transpose(item),
          child: Text(
            song.keyLabel(item.shift, notation: widget.notation) ?? 'Key',
          ),
        ),
        IconButton(
          tooltip: 'Edit song',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => _edit(song),
        ),
      ],
    ];
  }

  List<Widget> _navigationActions() {
    final total = _items.length;
    return [
      if (total > 1) ...[
        IconButton(
          tooltip: 'Previous song',
          onPressed: _index == 0 ? null : () => _go(_index - 1),
          icon: const Icon(Icons.chevron_left, size: 27),
        ),
        TextButton(
          onPressed: _jumpMenu,
          child: Text('Song ${_index + 1} of $total'),
        ),
        IconButton(
          tooltip: 'Next song',
          onPressed: _index == total - 1 ? null : () => _go(_index + 1),
          icon: const Icon(Icons.chevron_right, size: 27),
        ),
      ],
    ];
  }

  List<Widget> _zoomActions() => [
    if (!_fit) ...[
      IconButton(
        tooltip: 'Smaller text',
        onPressed: _zoom <= .6
            ? null
            : () => setState(() => _zoom = (_zoom - .15).clamp(.6, 2.5)),
        icon: const Icon(Icons.remove),
      ),
      Text(
        '${(_zoom * 100).round()}%',
        style: TextStyle(color: context.palette.muted),
      ),
      IconButton(
        tooltip: 'Larger text',
        onPressed: _zoom >= 2.5
            ? null
            : () => setState(() => _zoom = (_zoom + .15).clamp(.6, 2.5)),
        icon: const Icon(Icons.add),
      ),
    ],
  ];

  Widget _desktopHeader(
    PerformanceItem item, {
    required bool compact,
  }) => SafeArea(
    bottom: false,
    child: SizedBox(
      height: _desktopHeaderHeight,
      child: NavigationToolbar(
        middleSpacing: 4,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [const BackButton(), if (!compact) ..._navigationActions()],
        ),
        middle: _songTitle(item, centered: true),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [if (!compact) ..._zoomActions(), ..._chartActions(item)],
        ),
      ),
    ),
  );

  Widget _toolbar(PerformanceItem item) => SizedBox(
    height: kToolbarHeight + MediaQuery.paddingOf(context).top,
    child: AppBar(
      leading: const BackButton(),
      titleSpacing: 4,
      backgroundColor: context.palette.surface,
      elevation: 3,
      title: _songTitle(item),
      actions: _chartActions(item),
    ),
  );

  Widget _footer() => Material(
    color: context.palette.surface,
    elevation: 3,
    child: SafeArea(
      top: false,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [..._navigationActions(), ..._zoomActions()],
      ),
    ),
  );

  Future<void> _edit(Song song) async {
    await _fullscreen(false);
    if (!mounted) return;
    try {
      final edited = await widget.onEdit(song);
      if (edited == null || !mounted) return;
      setState(() {
        for (final item in _items) {
          if (item.song?.id == edited.id) item.song = edited;
        }
      });
    } finally {
      if (mounted) await _fullscreen(true);
    }
  }

  Future<void> _jumpMenu() async {
    final currentIndex = _index;
    final currentSong = GlobalKey();
    final selection = showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox.expand(
          child: SingleChildScrollView(
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final (index, item) in _items.indexed)
                    ListTile(
                      key: index == currentIndex ? currentSong : null,
                      selected: index == currentIndex,
                      selectedTileColor: context.palette.selection,
                      leading: Text(
                        '${index + 1}',
                        style: TextStyle(color: context.palette.muted),
                      ),
                      title: Text(item.song?.title ?? item.label),
                      subtitle: item.song?.artist.isNotEmpty ?? false
                          ? Text(item.song!.artist)
                          : null,
                      onTap: () => Navigator.pop(context, index),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Center the row using its laid-out height, including any artist text.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (currentSong.currentContext case final rowContext?) {
        Scrollable.ensureVisible(rowContext, alignment: .5);
      }
    });
    final to = await selection;
    if (to != null && mounted) _go(to, jump: true);
  }

  Future<void> _transpose(PerformanceItem item) async {
    final song = item.song!;
    final result = await showDialog<({int shift, Song? saved})>(
      context: context,
      builder: (_) => _KeyDialog(
        song: song,
        original: item.shift,
        notation: widget.notation,
        writtenKey: item.writtenKey,
        onSave: (shift) => widget.onSaveKey(song.id, shift),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.saved case final updated?) {
        for (final entry in _items) {
          if (entry.song?.id == updated.id) {
            entry.song = updated;
            entry.shift = 0;
          }
        }
      } else {
        item.shift = result.shift;
      }
    });
  }
}

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({
    required this.song,
    required this.original,
    required this.onSave,
    required this.notation,
    this.writtenKey,
  });
  final Song song;
  final int original;
  final String? writtenKey;
  final Future<Song> Function(int shift) onSave;
  final ChordNotation notation;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  late int _shift = widget.original;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.onSave(_shift);
      if (mounted) {
        Navigator.pop<({int shift, Song? saved})>(context, (
          shift: 0,
          saved: saved,
        ));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is LibraryException
            ? error.message
            : 'Could not write the chart file.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.song.key;
    final reference = key ?? widget.song.firstChord;
    final known = pitchOf(reference, german: widget.song.germanNotes);
    final formatted = _shift >= 0 ? '+$_shift' : _shift.toString();
    final current = reference == null
        ? '$formatted semitones'
        : widget.song.formatChord(reference, _shift, notation: widget.notation);
    return PopScope<({int shift, Song? saved})>(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Change key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton.outlined(
                  tooltip: 'Down one semitone',
                  onPressed: !_saving && _shift > -12
                      ? () => setState(() => _shift--)
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                Flexible(
                  child: Text(
                    current,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.palette.accent,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Up one semitone',
                  onPressed: !_saving && _shift < 12
                      ? () => setState(() => _shift++)
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (reference != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  '${key == null ? 'First chord' : 'Original key'} '
                  '${widget.song.formatChord(reference, 0, notation: widget.notation)}  ·  $formatted semitones',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.palette.muted),
                ),
              ),
            if (widget.writtenKey case final written?)
              Text(
                'Setlist key ${widget.song.formatChord(written, 0, notation: widget.notation)}',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.palette.muted),
              ),
            if (known != null)
              SizedBox(
                width: 290,
                child: Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    for (var pitch = 0; pitch < 12; pitch++)
                      ChoiceChip(
                        label: Text(
                          noteName(
                            pitch,
                            flats: {1, 3, 6, 8, 10}.contains(pitch),
                            german:
                                widget.song.germanNotes ||
                                widget.notation == ChordNotation.german,
                          ),
                        ),
                        selected: (known + _shift) % 12 == pitch,
                        onSelected: _saving
                            ? null
                            : (_) {
                                final difference = (pitch - known) % 12;
                                setState(
                                  () => _shift = difference > 6
                                      ? difference - 12
                                      : difference,
                                );
                              },
                      ),
                  ],
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _saving || _shift == 0
                    ? null
                    : () => setState(() => _shift = 0),
                child: const Text('Reset'),
              ),
            ),
            Text(
              'Apply for this session. Save writes the key and chords into the chart file.',
              style: TextStyle(color: context.palette.muted),
            ),
            if (_error case final message?)
              Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: _saving
                ? null
                : () => Navigator.pop<({int shift, Song? saved})>(context, (
                    shift: _shift,
                    saved: null,
                  )),
            child: const Text('Apply'),
          ),
          FilledButton(
            onPressed: _saving || known == null ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ],
      ),
    );
  }
}
