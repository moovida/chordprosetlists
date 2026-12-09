import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'chordpro.dart';
import 'theme.dart';

const _chorusPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 6);

class ChordSheet extends StatelessWidget {
  const ChordSheet({
    super.key,
    required this.song,
    required this.shift,
    required this.showChords,
    required this.fit,
    required this.zoom,
    this.notation = ChordNotation.original,
  });

  final Song song;
  final int shift;
  final bool showChords;
  final bool fit;
  final double zoom;
  final ChordNotation notation;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final direction = Directionality.of(context);
      final palette = context.palette;
      final width = constraints.maxWidth;
      final height = constraints.maxHeight;
      if (width <= 0 || height <= 0) return const SizedBox.shrink();
      final preferred = MediaQuery.textScalerOf(context).scale(23) / 23;
      final geometry = _Geometry(
        song,
        shift,
        showChords,
        direction,
        palette,
        notation,
        wrapWidth: !fit && (context.compactScreen || width < 560)
            ? width / (zoom * preferred)
            : null,
      );
      if (geometry.rows.isEmpty) {
        return const Center(child: Text('This song has no sheet content.'));
      }
      final size = Size(width, height);
      final arrangement = fit ? geometry.bestFit(size) : geometry.single;
      final scale = fit
          ? math.min(2.5 * preferred, arrangement.scaleFor(size))
          : math.min(zoom * preferred, width / math.max(1, arrangement.width));
      final contentWidth = arrangement.width * scale;
      final contentHeight = arrangement.height * scale;
      final canvas = SizedBox(
        width: contentWidth,
        height: contentHeight,
        child: CustomPaint(
          painter: _SheetPainter(
            arrangement,
            scale,
            direction,
            palette.chorusFrame,
            palette.muted.withValues(alpha: .55),
          ),
        ),
      );

      if (fit) {
        return ClipRect(
          child: Align(alignment: Alignment.topCenter, child: canvas),
        );
      }
      return SingleChildScrollView(
        child: Align(alignment: Alignment.topCenter, child: canvas),
      );
    },
  );
}

class _Glyph {
  _Glyph(String value, TextStyle style, TextDirection direction, this.x, this.y)
    : painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: direction,
        textScaler: TextScaler.noScaling,
      )..layout();

  final TextPainter painter;
  final double x;
  final double y;

  double get right => x + painter.width;
}

class _Row {
  _Row(this.blocks, this.height, this.line);

  final List<_Glyph> blocks;
  final double height;
  final SheetLine line;

  bool get framed => line.chorus || line.isChorusComment;

  late final double width =
      blocks.fold<double>(0, (max, glyph) => math.max(max, glyph.right)) +
      (framed ? _chorusPadding.horizontal : 0);
}

class _Geometry {
  _Geometry(
    Song song,
    int shift,
    bool showChords,
    TextDirection direction,
    AppPalette palette,
    ChordNotation notation, {
    double? wrapWidth,
  }) : rows = [
         for (final line in song.lines)
           if (line.kind != LineKind.inline &&
               (showChords ||
                   line.kind != LineKind.lyrics ||
                   line.text.replaceAll(chordMarker, '').trim().isNotEmpty))
             ..._wrapLine(
               line,
               (chord) => song.formatChord(chord, shift, notation: notation),
               showChords,
               direction,
               palette,
               wrapWidth,
             ),
       ];

  final List<_Row> rows;

  static const _lyrics = TextStyle(fontSize: 23, height: 1.24);
  static const _chorus = TextStyle(
    fontSize: 23,
    height: 1.24,
    fontWeight: FontWeight.w600,
  );
  static const _chord = TextStyle(
    fontSize: 21,
    height: 1.12,
    fontWeight: FontWeight.w800,
  );
  static const _comment = TextStyle(
    fontSize: 19,
    height: 1.25,
    fontStyle: FontStyle.italic,
  );
  static const _chorusComment = TextStyle(
    fontSize: 25,
    height: 1.24,
    fontWeight: FontWeight.w800,
  );
  static const _section = TextStyle(
    fontSize: 19,
    height: 1.25,
    fontWeight: FontWeight.w800,
  );
  static const _fixed = TextStyle(
    fontSize: 20,
    height: 1.22,
    fontFamily: 'monospace',
  );

  static final _wrapTokens = RegExp(r'\[[^\[\]]+\]|\s+');

  static List<_Row> _wrapLine(
    SheetLine line,
    String Function(String) formatChord,
    bool chords,
    TextDirection direction,
    AppPalette palette,
    double? wrapWidth,
  ) {
    final whole = _layout(line, formatChord, chords, direction, palette);
    if (wrapWidth == null ||
        whole.width <= wrapWidth ||
        line.kind == LineKind.fixed ||
        line.isGap) {
      return [whole];
    }

    // Only chord runs can break between adjacent chord markers. Lyrics break
    // at whitespace so bracketed chords and mid-word chord changes stay intact.
    final chordRun = line.text.replaceAll(chordMarker, '').trim().isEmpty;
    final breaks = [
      for (final token in _wrapTokens.allMatches(line.text))
        if (token.end < line.text.length &&
            (chordRun || !token[0]!.startsWith('[')))
          token.end,
      line.text.length,
    ];
    if (breaks.length == 1) return [whole];

    _Row measure(int start, int end) => _layout(
      SheetLine(
        line.text.substring(start, end).trim(),
        line.kind,
        chorus: line.chorus,
      ),
      formatChord,
      chords,
      direction,
      palette,
    );

    void disposeRow(_Row? row) {
      for (final glyph in row?.blocks ?? const <_Glyph>[]) {
        glyph.painter.dispose();
      }
    }

    final wrapped = <_Row>[];
    var start = 0;
    var lastEnd = 0;
    _Row? pending;
    for (final end in breaks) {
      if (line.text.substring(start, end).trim().isEmpty) continue;
      var candidate = measure(start, end);
      if (candidate.width > wrapWidth && pending != null) {
        wrapped.add(pending);
        start = lastEnd;
        disposeRow(candidate);
        candidate = measure(start, end);
      } else {
        disposeRow(pending);
      }
      pending = candidate;
      lastEnd = end;
    }
    if (pending == null) return [whole];
    disposeRow(whole);
    wrapped.add(pending);
    return wrapped;
  }

  static _Row _layout(
    SheetLine line,
    String Function(String) formatChord,
    bool chords,
    TextDirection direction,
    AppPalette palette,
  ) {
    final blocks = <_Glyph>[];
    void add(String value, TextStyle style, double x, double y) {
      if (value.isNotEmpty) blocks.add(_Glyph(value, style, direction, x, y));
    }

    switch (line.kind) {
      case LineKind.space:
        return _Row(blocks, 13, line);
      case LineKind.divider:
        return _Row(blocks, 22, line);
      case LineKind.section:
        add(line.text, _section.copyWith(color: palette.info), 0, 3);
        return _Row(blocks, 32, line);
      case LineKind.fixed:
        add(line.text, _fixed.copyWith(color: palette.foreground), 0, 0);
        return _Row(blocks, 26, line);
      case LineKind.inline:
        return _Row(blocks, 0, line);
      case LineKind.comment:
      case LineKind.chorusComment:
      case LineKind.lyrics:
        final chorusComment = line.isChorusComment;
        final comment = line.kind == LineKind.comment || chorusComment;
        final lyricStyle =
            (chorusComment
                    ? _chorusComment
                    : comment
                    ? _comment
                    : line.chorus
                    ? _chorus
                    : _lyrics)
                .copyWith(color: comment ? palette.info : palette.foreground);
        final chordStyle = _chord.copyWith(color: palette.accent);
        final matches = chordMarker.allMatches(line.text).toList();
        if (!chords || matches.isEmpty) {
          add(
            chords ? line.text : line.text.replaceAll(chordMarker, ''),
            lyricStyle,
            0,
            0,
          );
          return _Row(
            blocks,
            chorusComment
                ? 34
                : comment
                ? 27
                : 30,
            line,
          );
        }
        final runs = chordedLyrics(line.text);
        final hasLyrics = runs.any((run) => run.text.trim().isNotEmpty);
        final inline =
            comment &&
            runs.every((run) => run.chords.every((chord) => chord.offset == 0));
        final lyricsY = inline || !hasLyrics ? 0.0 : 23.0;
        var x = 0.0;
        var chordEdge = 0.0;
        for (final run in runs) {
          if (run.chords.isNotEmpty) x = math.max(x, chordEdge);
          final lyric = inline || run.text.isEmpty
              ? null
              : _Glyph(run.text, lyricStyle, direction, x, lyricsY);
          for (final chord in run.chords) {
            final offset = chord.offset == 0
                ? 0.0
                : lyric!.painter
                      .getOffsetForCaret(
                        TextPosition(offset: chord.offset),
                        Rect.zero,
                      )
                      .dx;
            final glyph = _Glyph(
              formatChord(chord.name),
              chordStyle,
              direction,
              math.max(x + offset, chordEdge),
              0,
            );
            blocks.add(glyph);
            chordEdge = glyph.right + 8;
          }
          if (inline) {
            if (run.chords.isNotEmpty) x = chordEdge;
            add(run.text, lyricStyle, x, lyricsY);
            if (run.text.isNotEmpty) x = blocks.last.right;
          } else if (lyric != null) {
            blocks.add(lyric);
            x = lyric.right;
          }
        }
        final height = hasLyrics ? (chorusComment ? 34 : 30) : 26;
        return _Row(blocks, lyricsY + height, line);
    }
  }

  _Column _column(int start, int end) {
    while (start < end && rows[start].line.isGap) {
      start++;
    }
    while (end > start && rows[end - 1].line.isGap) {
      end--;
    }
    return _Column(rows.getRange(start, end));
  }

  _Arrangement get single => _Arrangement([_column(0, rows.length)]);

  _Arrangement bestFit(Size size) {
    var best = single;
    var bestScore = best.scaleFor(size);
    final maxColumns = size.width < 430
        ? 1
        : size.width < 820
        ? 2
        : 3;
    // Trim blank rows at column boundaries. A split after a section heading
    // would separate it from the music it describes.
    final slices = <(int, int), _Column>{};
    _Column column(int start, int end) =>
        slices.putIfAbsent((start, end), () => _column(start, end));

    int breakPenalty(int index) {
      final before = rows[index - 1];
      final crossesChorus = before.framed && rows[index].framed;
      return (before.line.isGap ? 0 : 1) + (crossesChorus ? 1 : 0);
    }

    final splits = [
      for (var index = 2; index < rows.length - 1; index++)
        if (!rows[index].line.isGap &&
            rows[index - 1].line.kind != LineKind.section &&
            !rows[index - 1].line.isChorusComment)
          index,
    ];
    // Evaluate every split for normal songs and sample dense, unusually long charts.
    final step = math.max(1, (splits.length / 85).ceil());
    final boundaries = [
      for (var index = 0; index < splits.length; index += step) splits[index],
    ];
    void consider(List<_Column> columns, int midVerseBreaks) {
      final option = _Arrangement(columns);
      final shortest = columns.fold(
        option.height,
        (height, column) => math.min(height, column.height),
      );
      final balance = shortest / option.height;
      // Keep short fragments with the music around them, and favor balanced
      // columns when the available text sizes are similar.
      if (balance < .60) return;
      final breaks = midVerseBreaks + columns.length - 1;
      final score =
          option.scaleFor(size) * math.pow(.97, breaks) * (.9 + .1 * balance);
      if (score > bestScore * 1.001) {
        best = option;
        bestScore = score;
      }
    }

    if (maxColumns >= 2 && rows.length >= 8) {
      for (final first in boundaries) {
        final firstPenalty = breakPenalty(first);
        consider([column(0, first), column(first, rows.length)], firstPenalty);
        if (maxColumns < 3 || rows.length < 14) continue;
        for (final second in boundaries) {
          if (second - first < 3 || rows.length - second < 3) continue;
          consider([
            column(0, first),
            column(first, second),
            column(second, rows.length),
          ], firstPenalty + breakPenalty(second));
        }
      }
    }
    return best;
  }
}

class _Column {
  _Column(this.rows) {
    var inChorus = false;
    for (final row in rows) {
      width = math.max(width, row.width);
      height += row.height;
      if (row.framed && !inChorus) height += _chorusPadding.vertical;
      inChorus = row.framed;
    }
  }

  final Iterable<_Row> rows;
  double width = 0;
  double height = 0;

  // Position only the selected columns. Candidate layouts need just the size.
  late final positions = _positionRows();

  ({List<({_Row row, double top})> rows, List<Rect> frames}) _positionRows() {
    final positions = <({_Row row, double top})>[];
    final frames = <Rect>[];
    var top = 0.0;
    double? frameTop;
    void closeFrame() {
      if (frameTop case final start?) {
        top += _chorusPadding.bottom;
        frames.add(Rect.fromLTRB(0, start, width, top));
        frameTop = null;
      }
    }

    for (final row in rows) {
      if (row.framed) {
        if (frameTop == null) {
          frameTop = top;
          top += _chorusPadding.top;
        }
      } else {
        closeFrame();
      }
      positions.add((row: row, top: top));
      top += row.height;
    }
    closeFrame();
    return (rows: positions, frames: frames);
  }
}

class _Arrangement {
  _Arrangement(this.columns);

  static const gap = 38.0;
  final List<_Column> columns;

  double get width =>
      columns.fold(0.0, (sum, col) => sum + col.width) +
      gap * (columns.length - 1);
  double get height =>
      columns.fold(0.0, (max, col) => math.max(max, col.height));

  double scaleFor(Size size) => math.min(
    size.width / math.max(1, width),
    size.height / math.max(1, height),
  );
}

class _SheetPainter extends CustomPainter {
  _SheetPainter(
    this.arrangement,
    this.scale,
    this.direction,
    this.chorusFrame,
    this.dividerColor,
  );

  final _Arrangement arrangement;
  final double scale;
  final TextDirection direction;
  final Color chorusFrame;
  final Color dividerColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(scale);
    final fill = Paint()..color = chorusFrame.withValues(alpha: .10);
    final outline = Paint()
      ..color = chorusFrame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final divider = Paint()
      ..color = dividerColor
      ..strokeWidth = 1.2;
    var left = 0.0;
    final columns = arrangement.columns;
    for (var index = 0; index < columns.length; index++) {
      final column = columns[index];
      if (index + 1 < columns.length) {
        final x = left + column.width + _Arrangement.gap / 2;
        canvas.drawLine(
          Offset(x, 0),
          Offset(x, math.min(column.height, columns[index + 1].height)),
          divider,
        );
      }
      for (final frame in column.positions.frames) {
        final box = RRect.fromRectAndRadius(
          frame.shift(Offset(left, 0)).deflate(outline.strokeWidth / 2),
          const Radius.circular(7),
        );
        canvas
          ..drawRRect(box, fill)
          ..drawRRect(box, outline);
      }
      for (final (:row, :top) in column.positions.rows) {
        final indent = row.framed ? _chorusPadding.left : 0.0;
        if (row.line.kind == LineKind.divider) {
          final y = top + row.height / 2;
          canvas.drawLine(
            Offset(left + indent, y),
            Offset(left + column.width - indent, y),
            divider,
          );
        }
        for (final glyph in row.blocks) {
          glyph.painter.paint(
            canvas,
            Offset(left + indent + glyph.x, top + glyph.y),
          );
        }
      }
      left += column.width + _Arrangement.gap;
    }
    canvas.restore();
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    var left = 0.0;
    return [
      for (final column in arrangement.columns)
        ...(() {
          final result = <CustomPainterSemantics>[];
          for (final (:row, :top) in column.positions.rows) {
            if (row.blocks.isNotEmpty) {
              result.add(
                CustomPainterSemantics(
                  rect: Rect.fromLTWH(
                    left * scale,
                    top * scale,
                    column.width * scale,
                    row.height * scale,
                  ),
                  properties: SemanticsProperties(
                    label: row.blocks
                        .map((glyph) => glyph.painter.text!.toPlainText())
                        .join(' '),
                    textDirection: direction,
                  ),
                ),
              );
            }
          }
          left += column.width + _Arrangement.gap;
          return result;
        })(),
    ];
  };

  @override
  bool shouldRepaint(_SheetPainter oldDelegate) =>
      oldDelegate.arrangement != arrangement ||
      oldDelegate.scale != scale ||
      oldDelegate.chorusFrame != chorusFrame ||
      oldDelegate.dividerColor != dividerColor;

  @override
  bool shouldRebuildSemantics(_SheetPainter oldDelegate) =>
      shouldRepaint(oldDelegate) || oldDelegate.direction != direction;
}
