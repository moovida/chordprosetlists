import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'chordpro.dart';
import 'sheet.dart';
import 'theme.dart';

class PerformanceItem {
  PerformanceItem(this.song, this.label, this.shift, {this.writtenKey});
  final Song? song;
  final String label;
  final String? writtenKey;
  int shift;
}

class Performance extends StatefulWidget {
  const Performance({
    super.key,
    required this.title,
    required this.items,
    required this.start,
    required this.onTranspose,
  });

  final String title;
  final List<PerformanceItem> items;
  final int start;
  final void Function(int index, int shift) onTranspose;

  @override
  State<Performance> createState() => _PerformanceState();
}

class _PerformanceState extends State<Performance> {
  late final PageController _pages;
  late int _index;
  bool _fit = true;
  bool _chords = true;
  double _zoom = 1;

  Future<void> _awake(bool value) async {
    try {
      await WakelockPlus.toggle(enable: value);
    } on PlatformException {
      // The sheet remains available if the system declines the wake lock.
    } on MissingPluginException {
      // Some test and desktop environments have no wake lock provider.
    }
  }

  @override
  void initState() {
    super.initState();
    _index = widget.start;
    _pages = PageController(initialPage: _index);
    _awake(true);
  }

  @override
  void dispose() {
    _awake(false);
    _pages.dispose();
    super.dispose();
  }

  void _go(int index, {bool jump = false}) {
    if (index < 0 || index >= widget.items.length || !_pages.hasClients) return;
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

  @override
  Widget build(BuildContext context) {
    final item = widget.items[_index];
    final song = item.song;
    final total = widget.items.length;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _go(_index + 1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            titleTextStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
            actions: [
              IconButton(
                tooltip: _chords ? 'Hide chords' : 'Show chords',
                isSelected: _chords,
                selectedIcon: const Icon(Icons.piano_outlined, color: lime),
                icon: const Icon(Icons.piano_off_outlined),
                onPressed: () => setState(() => _chords = !_chords),
              ),
              IconButton(
                tooltip: _fit ? 'Switch to scroll mode' : 'Fit whole song',
                isSelected: _fit,
                selectedIcon: const Icon(Icons.fit_screen, color: lime),
                icon: const Icon(Icons.fit_screen_outlined),
                onPressed: () => setState(() => _fit = !_fit),
              ),
              if (song != null)
                TextButton.icon(
                  onPressed: () => _transpose(item),
                  icon: const Icon(Icons.tune, size: 19),
                  label: Text(song.keyLabel(item.shift) ?? 'Key'),
                ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: Column(
              children: [
                if (!_fit)
                  SizedBox(
                    height: 46,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Smaller text',
                          onPressed: _zoom <= .6
                              ? null
                              : () => setState(
                                  () => _zoom = (_zoom - .15).clamp(.6, 2.5),
                                ),
                          icon: const Icon(Icons.remove),
                        ),
                        Text(
                          '${(_zoom * 100).round()}%',
                          style: const TextStyle(color: muted),
                        ),
                        IconButton(
                          tooltip: 'Larger text',
                          onPressed: _zoom >= 2.5
                              ? null
                              : () => setState(
                                  () => _zoom = (_zoom + .15).clamp(.6, 2.5),
                                ),
                          icon: const Icon(Icons.add),
                        ),
                      ],
                    ),
                  ),
                Expanded(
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
                    itemCount: total,
                    onPageChanged: (index) => setState(() => _index = index),
                    itemBuilder: (context, index) {
                      final page = widget.items[index];
                      final song = page.song;
                      if (song == null) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.music_off,
                                  color: muted,
                                  size: 38,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  page.label,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 24),
                                ),
                                const Text(
                                  'Song file unavailable in this library.',
                                  style: TextStyle(color: muted),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(19, 3, 19, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              song.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 27,
                                height: 1.15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (song.artist.isNotEmpty ||
                                song.capo != null ||
                                page.writtenKey != null)
                              Text(
                                [
                                  if (song.artist.isNotEmpty) song.artist,
                                  if (song.capo != null) 'Capo ${song.capo}',
                                  if (page.writtenKey case final key?)
                                    'Setlist key $key',
                                ].join('  ·  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                ),
                              ),
                            const SizedBox(height: 10),
                            Expanded(
                              child: ChordSheet(
                                key: ValueKey(song.id),
                                song: song,
                                shift: page.shift,
                                showChords: _chords,
                                fit: _fit,
                                zoom: _zoom,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: total <= 1
              ? null
              : DecoratedBox(
                  decoration: const BoxDecoration(
                    color: panel,
                    border: Border(top: BorderSide(color: line)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous song',
                          onPressed: _index == 0 ? null : () => _go(_index - 1),
                          icon: const Icon(Icons.chevron_left, size: 27),
                        ),
                        Flexible(
                          child: TextButton.icon(
                            onPressed: _jumpMenu,
                            icon: const Icon(Icons.queue_music, size: 19),
                            label: Text('Song ${_index + 1} of $total'),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next song',
                          onPressed: _index == total - 1
                              ? null
                              : () => _go(_index + 1),
                          icon: const Icon(Icons.chevron_right, size: 27),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Future<void> _jumpMenu() async {
    final to = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView.builder(
          itemCount: widget.items.length,
          itemBuilder: (context, index) {
            final item = widget.items[index];
            return ListTile(
              selected: index == _index,
              leading: Text(
                '${index + 1}',
                style: const TextStyle(color: muted),
              ),
              title: Text(item.song?.title ?? item.label),
              subtitle: item.song?.artist.isNotEmpty ?? false
                  ? Text(item.song!.artist)
                  : null,
              onTap: () => Navigator.pop(context, index),
            );
          },
        ),
      ),
    );
    if (to != null && mounted) _go(to, jump: true);
  }

  Future<void> _transpose(PerformanceItem item) async {
    final index = _index;
    final shift = await showDialog<int>(
      context: context,
      builder: (_) => _KeyDialog(
        song: item.song!,
        original: item.shift,
        writtenKey: item.writtenKey,
      ),
    );
    if (shift == null || !mounted) return;
    setState(() => item.shift = shift);
    widget.onTranspose(index, shift);
  }
}

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({
    required this.song,
    required this.original,
    this.writtenKey,
  });
  final Song song;
  final int original;
  final String? writtenKey;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  late int _shift = widget.original;

  @override
  Widget build(BuildContext context) {
    final key = widget.song.key;
    final reference = key ?? widget.song.firstChord;
    final known = pitchOf(reference, german: widget.song.germanNotes);
    final formatted = _shift >= 0 ? '+$_shift' : _shift.toString();
    final current = reference == null
        ? '$formatted semitones'
        : widget.song.formatChord(reference, _shift);
    return AlertDialog(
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
                onPressed: _shift > -12 ? () => setState(() => _shift--) : null,
                icon: const Icon(Icons.remove),
              ),
              Flexible(
                child: Text(
                  current,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: lime,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton.outlined(
                tooltip: 'Up one semitone',
                onPressed: _shift < 12 ? () => setState(() => _shift++) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (reference != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '${key == null ? 'First chord' : 'Original key'} $reference  ·  $formatted semitones',
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted),
              ),
            ),
          if (widget.writtenKey case final written?)
            Text(
              'Setlist key $written',
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted),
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
                          german: widget.song.germanNotes,
                        ),
                      ),
                      selected: (known + _shift) % 12 == pitch,
                      onSelected: (_) {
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
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _shift = 0),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _shift),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
