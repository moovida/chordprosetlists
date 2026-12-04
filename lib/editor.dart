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

class _SongEditorState extends State<SongEditor> {
  late final _original = _editorText(widget.source);
  late final _controller = ChordProEditingController(text: _original);
  final _focus = FocusNode();
  bool _preview = false;
  bool _saving = false;
  String? _error;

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
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(
        start,
        end,
        '$open${value.text.substring(start, end)}$close',
      ),
      selection: TextSelection.collapsed(offset: end + open.length),
    );
    _focus.requestFocus();
    setState(() {});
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
                                    child: _sourcePane(compact: compact),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(child: _previewPane()),
                                ],
                              )
                            : _preview
                            ? _previewPane()
                            : _sourcePane(compact: compact),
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

  Widget _sourcePane({required bool compact}) => Column(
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
      Expanded(
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          readOnly: _saving,
          onChanged: (_) => setState(() {}),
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
