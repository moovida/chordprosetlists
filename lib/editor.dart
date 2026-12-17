import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chordpro.dart';
import 'library.dart';
import 'sheet.dart';
import 'theme.dart';

class SongEditor extends StatefulWidget {
  const SongEditor({
    super.key,
    required this.song,
    required this.source,
    required this.save,
    required this.destination,
    this.downloaded,
    this.notation = ChordNotation.original,
    this.isImport = false,
  });

  final Song song;
  final String source;
  final Future<Song> Function(String) save;
  final String destination;
  final String? downloaded;
  final ChordNotation notation;
  final bool isImport;

  @override
  State<SongEditor> createState() => _SongEditorState();
}

String _editorText(String raw) =>
    raw.replaceFirst(RegExp(r'^\uFEFF'), '').replaceAll(RegExp(r'\r\n?'), '\n');

enum _ChordAction { custom, delete }

class _SongEditorState extends State<SongEditor> {
  late final _original = _editorText(widget.source);
  late final _controller = ChordProEditingController(text: _original);
  final _focus = FocusNode();
  bool _preview = false;
  bool _saving = false;
  String? _error;
  Offset? _sourceTap;

  bool get _dirty => widget.isImport || _controller.text != _original;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _preserveFormat(String value) {
    final original = widget.source;
    final newline = original.contains('\r\n')
        ? '\r\n'
        : original.contains('\r') && !original.contains('\n')
        ? '\r'
        : '\n';
    final bom = original.startsWith('\uFEFF') ? '\uFEFF' : '';
    return '$bom${value.replaceAll('\n', newline)}';
  }

  Future<void> _save() async {
    if (_saving || !_dirty) return;
    final value = _controller.text;
    // Restoring a downloaded chart also restores its original byte format.
    final downloaded = widget.downloaded;
    final updated = downloaded != null && value == _editorText(downloaded)
        ? downloaded
        : _preserveFormat(value);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final song = await widget.save(updated);
      if (mounted) Navigator.pop(context, song);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is LibraryException
            ? error.message
            : 'Could not save this chart. Your edits are still open.';
      });
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (!_dirty) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard unsaved edits?'),
        content: const Text('Your changes to this chart will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  void _insert(String open, String close) {
    final value = _controller.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : start;
    _replaceRange(
      start,
      end,
      '$open${value.text.substring(start, end)}$close',
      caret: end + open.length,
    );
  }

  /// Wraps the lines touched by the selection (or the caret's line) in a
  /// `{start_of_<section>}` / `{end_of_<section>}` block.
  void _wrapSection(String section) {
    final value = _controller.value;
    final text = value.text;
    final selection = value.selection;
    var start = selection.isValid ? selection.start : text.length;
    var end = selection.isValid ? selection.end : start;
    // A selection ending at the start of a line does not include that line.
    if (end > start && text[end - 1] == '\n') end--;
    start = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
    final lineEnd = text.indexOf('\n', end);
    end = lineEnd == -1 ? text.length : lineEnd;
    final body = text.substring(start, end);
    final open = '{start_of_$section}\n';
    final block = '$open$body\n{end_of_$section}';
    setState(() {
      _controller.value = TextEditingValue(
        text: text.replaceRange(start, end, block),
        selection: body.trim().isEmpty
            ? TextSelection.collapsed(offset: start + open.length)
            : TextSelection(
                baseOffset: start,
                extentOffset: start + block.length,
              ),
      );
    });
    _focus.requestFocus();
  }

  List<SourceChord> _sourceChords() =>
      sourceChords(_controller.text).toList()
        ..sort((a, b) => a.start.compareTo(b.start));

  Set<String> _chordNames(Iterable<SourceChord> chords) => {
    for (final chord in chords) chord.name,
  };

  void _replaceRange(int start, int end, String replacement, {int? caret}) {
    setState(() {
      _controller.value = TextEditingValue(
        text: _controller.text.replaceRange(start, end, replacement),
        selection: TextSelection.collapsed(
          offset: caret ?? start + replacement.length,
        ),
      );
    });
    _focus.requestFocus();
  }

  void _insertChord(String name) {
    final selection = _controller.selection;
    final offset = selection.isValid
        ? selection.start
        : _controller.text.length;
    _replaceRange(offset, offset, '[$name]');
  }

  Future<void> _editTappedChord() async {
    final point = _sourceTap;
    _sourceTap = null;
    if (_saving || point == null) return;
    final editable = _focus.context
        ?.findAncestorStateOfType<EditableTextState>();
    final render = editable?.renderEditable;
    if (render == null) return;
    final offset = render.getPositionForPoint(point).offset;
    final local = render.globalToLocal(point);
    final source = _controller.text;
    final chords = _sourceChords();
    final target = chords.where((chord) {
      if (offset < chord.start || offset > chord.end) return false;
      final boxes = render.getBoxesForSelection(
        TextSelection(baseOffset: chord.start, extentOffset: chord.end),
      );
      return boxes.any((box) => box.toRect().contains(local));
    }).firstOrNull;
    if (target == null) return;

    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final anchor = overlay.globalToLocal(point);
    final action = await showMenu<Object>(
      context: context,
      position: RelativeRect.fromSize(
        Rect.fromLTWH(anchor.dx, anchor.dy, 0, 0),
        overlay.size,
      ),
      items: [
        PopupMenuItem(enabled: false, child: Text('Edit ${target.name}')),
        for (final name in _chordNames(chords))
          if (name != target.name)
            PopupMenuItem(value: name, child: Text(name)),
        const PopupMenuItem(
          value: _ChordAction.custom,
          child: Text('Custom chord…'),
        ),
        const PopupMenuItem(
          value: _ChordAction.delete,
          child: Text('Delete chord'),
        ),
      ],
    );
    if (!mounted || action == null) return;
    final name = switch (action) {
      _ChordAction.custom => await _customChord(target.name),
      _ChordAction.delete => '',
      String name => name,
      _ => null,
    };
    if (!mounted || _saving || name == null || _controller.text != source) {
      return;
    }
    final replacement = name.isEmpty
        ? ''
        : target.bracketed || !isChordSymbol(name)
        ? '[$name]'
        : name;
    _replaceRange(target.start, target.end, replacement);
  }

  Future<String?> _customChord(String current) {
    final form = GlobalKey<FormState>();
    var name = current;
    void submit(BuildContext context) {
      if (form.currentState!.validate()) Navigator.pop(context, name);
    }

    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Custom chord'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: current,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Chord symbol'),
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (value) => name = value.trim(),
            onFieldSubmitted: (_) => submit(context),
            validator: (value) =>
                name.isEmpty || name.contains(RegExp(r'[\[\]\r\n]'))
                ? 'Enter a chord symbol without brackets.'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => submit(context),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<Song>(
    canPop: !_dirty && !_saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: _saving ? null : _leave),
            title: Text(
              '${widget.isImport ? 'Import' : 'Edit'} ${widget.song.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _dirty && !_saving ? _save : null,
                  child: Text(_saving ? 'Saving…' : 'Save'),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final split = constraints.maxWidth >= 860;
                final compact = constraints.maxHeight < 250;
                final keyboardIsTight =
                    MediaQuery.viewInsetsOf(context).bottom > 0 &&
                    constraints.maxHeight < 120;
                return Column(
                  children: [
                    if (!compact)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 5, 16, 10),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            widget.destination,
                            style: TextStyle(color: context.palette.muted),
                          ),
                        ),
                      ),
                    if (!keyboardIsTight && _error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (!split && !keyboardIsTight)
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Source')),
                          ButtonSegment(value: true, label: Text('Preview')),
                        ],
                        selected: {_preview},
                        showSelectedIcon: false,
                        onSelectionChanged: (selected) {
                          _focus.unfocus();
                          setState(() => _preview = selected.single);
                        },
                      ),
                    Expanded(
                      child: Padding(
                        padding: keyboardIsTight
                            ? const EdgeInsets.symmetric(horizontal: 12)
                            : const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: split
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: _sourcePane(
                                      compact,
                                      showChords: constraints.maxHeight >= 72,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(child: _previewPane()),
                                ],
                              )
                            : _preview
                            ? _previewPane()
                            : _sourcePane(
                                compact,
                                showChords: constraints.maxHeight >= 72,
                              ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _chordTray() {
    final names = _chordNames(_sourceChords());
    if (names.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final name in names)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Tooltip(
                message: 'Insert $name',
                child: ActionChip(
                  onPressed: _saving ? null : () => _insertChord(name),
                  label: Text(name),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sourcePane(bool compact, {required bool showChords}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!compact)
        Wrap(
          spacing: 6,
          children: [
            TextButton(
              onPressed: _saving ? null : () => _insert('[', ']'),
              child: const Text('Insert chord'),
            ),
            TextButton(
              onPressed: _saving ? null : () => _insert('{', '}'),
              child: const Text('Insert directive'),
            ),
            Tooltip(
              message: 'Mark the selected lines as chorus',
              child: TextButton(
                onPressed: _saving ? null : () => _wrapSection('chorus'),
                child: const Text('Chorus'),
              ),
            ),
            Tooltip(
              message: 'Mark the selected lines as bridge',
              child: TextButton(
                onPressed: _saving ? null : () => _wrapSection('bridge'),
                child: const Text('Bridge'),
              ),
            ),
            if (widget.downloaded case final downloaded?)
              TextButton(
                onPressed:
                    _saving || _controller.text == _editorText(downloaded)
                    ? null
                    : () async {
                        if (_dirty) {
                          final restore = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Replace the editor text?'),
                              content: const Text(
                                'This will replace your unsaved edits with the downloaded chart.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Restore'),
                                ),
                              ],
                            ),
                          );
                          if (restore != true || !mounted) return;
                        }
                        setState(
                          () => _controller.text = _editorText(downloaded),
                        );
                      },
                child: const Text('Restore download'),
              ),
          ],
        ),
      if (showChords) _chordTray(),
      Expanded(
        child: Listener(
          onPointerDown: (event) => _sourceTap = event.position,
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            readOnly: _saving,
            onChanged: (_) => setState(() {}),
            onTapAlwaysCalled: true,
            onTap: _editTappedChord,
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            enableSuggestions: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 15,
              height: 1.5,
            ),
            decoration: const InputDecoration(
              hintText: '{title: Song title}\n[C]Lyrics',
              contentPadding: EdgeInsets.all(14),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _previewPane() {
    final song = Song.parse(widget.song.id, _controller.text);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.palette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              song.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            if (song.artist.isNotEmpty)
              Text(
                song.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.palette.muted),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: ChordSheet(
                song: song,
                notation: widget.notation,
                shift: 0,
                showChords: true,
                showTabs: true,
                fit: false,
                zoom: .9,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChordProEditingController extends TextEditingController {
  ChordProEditingController({super.text});

  static final _tokens = RegExp(
    r'^[\t ]*#[^\n]*|\{[^{}\n]*\}|\[[^\[\]\n]+\]',
    multiLine: true,
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final palette = context.palette;
    final source = value.text;
    final spans = <TextSpan>[];
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;

    void add(int start, int end, [Color? color]) {
      if (start >= end) return;
      void span(int from, int to, {bool underlined = false}) {
        if (from >= to) return;
        spans.add(
          TextSpan(
            text: source.substring(from, to),
            style: TextStyle(
              color: color,
              decoration: underlined ? TextDecoration.underline : null,
            ),
          ),
        );
      }

      if (composing.isCollapsed ||
          composing.start >= end ||
          composing.end <= start) {
        span(start, end);
      } else {
        final from = composing.start.clamp(start, end);
        final to = composing.end.clamp(start, end);
        span(start, from);
        span(from, to, underlined: true);
        span(to, end);
      }
    }

    var start = 0;
    for (final token in _tokens.allMatches(source)) {
      add(start, token.start);
      final content = token[0]!;
      if (content.startsWith('{')) {
        var offset = token.start;
        for (final chord in chordMarker.allMatches(content)) {
          add(offset, token.start + chord.start, palette.directive);
          add(
            token.start + chord.start,
            token.start + chord.end,
            palette.accent,
          );
          offset = token.start + chord.end;
        }
        add(offset, token.end, palette.directive);
      } else {
        add(
          token.start,
          token.end,
          content.startsWith('[') ? palette.accent : palette.comment,
        );
      }
      start = token.end;
    }
    add(start, source.length);
    return TextSpan(style: style, children: spans);
  }
}
