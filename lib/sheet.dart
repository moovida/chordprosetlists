import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'chordpro.dart';
import 'theme.dart';

class ChordSheet extends StatelessWidget {
  const ChordSheet({
    super.key,
    required this.song,
    required this.shift,
    required this.showChords,
    required this.fit,
    required this.zoom,
  });

  final Song song;
  final int shift;
  final bool showChords;
  final bool fit;
  final double zoom;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final direction = Directionality.of(context);
      final geometry = _Geometry(song, shift, showChords, direction);
      final width = constraints.maxWidth;
      final height = constraints.maxHeight;
      if (width <= 0 || height <= 0) return const SizedBox.shrink();
      if (geometry.rows.isEmpty) {
        return const Center(child: Text('This song has no sheet content.'));
      }
      final size = Size(width, height);
      final arrangement = fit ? geometry.bestFit(size) : geometry.single;
      final preferred = MediaQuery.textScalerOf(context).scale(23) / 23;
      final scale = fit
          ? math.min(2.5 * preferred, arrangement.scaleFor(size))
          : math.min(zoom * preferred, width / math.max(1, arrangement.width));
      final contentWidth = arrangement.width * scale;
      final contentHeight = arrangement.height * scale;
      final canvas = SizedBox(
        width: contentWidth,
        height: contentHeight,
        child: CustomPaint(
          painter: _SheetPainter(arrangement, scale, direction),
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
  const _Row(this.blocks, this.height, this.line);

  final List<_Glyph> blocks;
  final double height;
  final SheetLine line;

  double get width =>
      blocks.fold(0, (max, glyph) => math.max(max, glyph.right));
  bool get space => line.kind == LineKind.space;
}

class _Geometry {
  _Geometry(Song song, int shift, bool showChords, TextDirection direction)
    : rows = [
        for (final line in song.lines)
          if (showChords ||
              line.kind != LineKind.inline &&
                  (line.kind != LineKind.lyrics ||
                      line.text.replaceAll(chordMarker, '').trim().isNotEmpty))
            _layout(
              line,
              (chord) => song.formatChord(chord, shift),
              showChords,
              direction,
            ),
      ];

  final List<_Row> rows;

  static const _lyrics = TextStyle(color: text, fontSize: 23, height: 1.24);
  static const _chorus = TextStyle(
    color: text,
    fontSize: 23,
    height: 1.24,
    fontWeight: FontWeight.w600,
  );
  static const _chord = TextStyle(
    color: lime,
    fontSize: 21,
    height: 1.12,
    fontWeight: FontWeight.w800,
  );
  static const _comment = TextStyle(
    color: sky,
    fontSize: 19,
    height: 1.25,
    fontStyle: FontStyle.italic,
  );
  static const _section = TextStyle(
    color: sky,
    fontSize: 19,
    height: 1.25,
    fontWeight: FontWeight.w800,
  );
  static const _fixed = TextStyle(
    color: text,
    fontSize: 20,
    height: 1.22,
    fontFamily: 'monospace',
  );

  static _Row _layout(
    SheetLine line,
    String Function(String) formatChord,
    bool chords,
    TextDirection direction,
  ) {
    final blocks = <_Glyph>[];
    void add(String value, TextStyle style, double x, double y) {
      if (value.isNotEmpty) blocks.add(_Glyph(value, style, direction, x, y));
    }

    switch (line.kind) {
      case LineKind.space:
        return _Row(blocks, 13, line);
      case LineKind.section:
        add(line.text, _section, 0, 3);
        return _Row(blocks, 32, line);
      case LineKind.fixed:
        add(line.text, _fixed, 0, 0);
        return _Row(blocks, 26, line);
      case LineKind.comment:
      case LineKind.lyrics:
      case LineKind.inline:
        final comment = line.kind == LineKind.comment;
        final inline = line.kind == LineKind.inline || comment;
        final lyricStyle = comment
            ? _comment
            : line.chorus
            ? _chorus
            : _lyrics;
        final matches = chordMarker.allMatches(line.text).toList();
        if (!chords || matches.isEmpty) {
          add(
            chords ? line.text : line.text.replaceAll(chordMarker, ''),
            lyricStyle,
            0,
            0,
          );
          return _Row(blocks, comment ? 27 : 30, line);
        }
        final hasLyrics = line.text
            .replaceAll(chordMarker, '')
            .trim()
            .isNotEmpty;
        final lyricsY = inline || !hasLyrics ? 0.0 : 23.0;
        var x = 0.0;
        var chordEdge = 0.0;
        var start = 0;
        for (final match in matches) {
          if (match.start > start) {
            add(
              line.text.substring(start, match.start),
              lyricStyle,
              x,
              lyricsY,
            );
            x = blocks.last.right;
          }
          final chordX = math.max(x, chordEdge);
          add(formatChord(match[1]!), _chord, chordX, 0);
          chordEdge = blocks.last.right + 8;
          x = inline ? chordEdge : chordX;
          start = match.end;
        }
        add(line.text.substring(start), lyricStyle, x, lyricsY);
        return _Row(blocks, lyricsY + (hasLyrics ? 30 : 26), line);
    }
  }

  _Arrangement get single => _Arrangement([_Column(rows)]);

  _Arrangement bestFit(Size size) {
    var best = single;
    var bestScale = best.scaleFor(size);
    final maxColumns = size.width < 430
        ? 1
        : size.width < 820
        ? 2
        : 3;
    final heights = <double>[0];
    final widths = <double>[for (final row in rows) row.width];
    for (final row in rows) {
      heights.add(heights.last + row.height);
    }
    // Trim blank rows at column boundaries. A split after a section heading
    // would separate it from the music it describes.
    final slices = <(int, int), _Column>{};
    _Column column(int start, int end) => slices.putIfAbsent((start, end), () {
      while (start < end && rows[start].space) {
        start++;
      }
      while (end > start && rows[end - 1].space) {
        end--;
      }
      var width = 0.0;
      for (var index = start; index < end; index++) {
        width = math.max(width, widths[index]);
      }
      return _Column(
        rows.getRange(start, end),
        width: width,
        height: heights[end] - heights[start],
      );
    });
    final splits = [
      for (var index = 2; index < rows.length - 1; index++)
        if (!rows[index].space && rows[index - 1].line.kind != LineKind.section)
          index,
    ];
    // Evaluate every split for normal songs and sample dense, unusually long charts.
    final step = math.max(1, (splits.length / 85).ceil());
    final boundaries = [
      for (var index = 0; index < splits.length; index += step) splits[index],
    ];
    void consider(List<_Column> columns, int midVerseBreaks) {
      final option = _Arrangement(columns);
      final scale = option.scaleFor(size) * math.pow(.97, midVerseBreaks);
      if (scale > bestScale * 1.001) {
        best = option;
        bestScale = scale;
      }
    }

    if (maxColumns >= 2 && rows.length >= 8) {
      for (final first in boundaries) {
        final firstPenalty = rows[first - 1].space ? 0 : 1;
        consider([column(0, first), column(first, rows.length)], firstPenalty);
        if (maxColumns < 3 || rows.length < 14) continue;
        for (final second in boundaries) {
          if (second - first < 3 || rows.length - second < 3) continue;
          consider([
            column(0, first),
            column(first, second),
            column(second, rows.length),
          ], firstPenalty + (rows[second - 1].space ? 0 : 1));
        }
      }
    }
    return best;
  }
}

class _Column {
  _Column(this.rows, {double? width, double? height})
    : width = width ?? rows.fold(0, (max, row) => math.max(max, row.width)),
      height = height ?? rows.fold(0, (sum, row) => sum + row.height);

  final Iterable<_Row> rows;
  final double width;
  final double height;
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
  _SheetPainter(this.arrangement, this.scale, this.direction);

  final _Arrangement arrangement;
  final double scale;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(scale);
    var left = 0.0;
    for (final column in arrangement.columns) {
      var top = 0.0;
      for (final row in column.rows) {
        for (final glyph in row.blocks) {
          glyph.painter.paint(canvas, Offset(left + glyph.x, top + glyph.y));
        }
        top += row.height;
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
          var top = 0.0;
          final result = <CustomPainterSemantics>[];
          for (final row in column.rows) {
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
            top += row.height;
          }
          left += column.width + _Arrangement.gap;
          return result;
        })(),
    ];
  };

  @override
  bool shouldRepaint(_SheetPainter oldDelegate) =>
      oldDelegate.arrangement != arrangement || oldDelegate.scale != scale;

  @override
  bool shouldRebuildSemantics(_SheetPainter oldDelegate) =>
      shouldRepaint(oldDelegate) || oldDelegate.direction != direction;
}
