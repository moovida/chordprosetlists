import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'chart_import.dart';

class ImportSongDialog extends StatefulWidget {
  const ImportSongDialog({super.key, required this.initialTitle});

  final String initialTitle;

  @override
  State<ImportSongDialog> createState() => _ImportSongDialogState();
}

class _ImportSongDialogState extends State<ImportSongDialog> {
  late final _title = TextEditingController(text: widget.initialTitle.trim());
  final _artist = TextEditingController();
  final _chart = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _chart.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final title = _title.text.trim();
    final artist = _artist.text.trim();
    final url = chordChartSearch(title, artist);
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      final result = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => _ChartBrowser(url: url, title: title, artist: artist),
        ),
      );
      if (result != null && mounted) Navigator.pop(context, result);
      return;
    }
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The chart can still be pasted into the form.
    }
    if (!mounted) return;
    setState(() => _error = 'Could not open the browser.');
  }

  void _review() {
    try {
      final result = convertChordChart(
        title: _title.text,
        artist: _artist.text,
        text: _chart.text,
      );
      Navigator.pop(context, result);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Import song'),
    scrollable: true,
    content: SizedBox(
      width: 540,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Song title'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _artist,
            decoration: const InputDecoration(labelText: 'Artist'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _title.text.trim().isEmpty ? null : _search,
            icon: const Icon(Icons.search),
            label: const Text('Search Google for chords'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _chart,
            minLines: 5,
            maxLines: 9,
            autocorrect: false,
            enableSuggestions: false,
            style: const TextStyle(fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: 'Paste a chart',
              hintText: 'ChordPro or chords above lyrics',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setState(() => _error = null),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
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
      FilledButton(
        onPressed: _chart.text.trim().isEmpty ? null : _review,
        child: const Text('Review chart'),
      ),
    ],
  );
}

class _ChartBrowser extends StatefulWidget {
  const _ChartBrowser({
    required this.url,
    required this.title,
    required this.artist,
  });

  final Uri url;
  final String title;
  final String artist;

  @override
  State<_ChartBrowser> createState() => _ChartBrowserState();
}

class _ChartBrowserState extends State<_ChartBrowser> {
  late final WebViewController _browser;
  Uri? _page;
  String? _error;
  bool _extracting = false;
  static final _googleHost = RegExp(r'(^|\.)google\.[a-z.]+$');

  bool _canRead(Uri? page) =>
      page != null &&
      page.scheme == 'https' &&
      !_googleHost.hasMatch(page.host);

  @override
  void initState() {
    super.initState();
    _browser = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              Uri.tryParse(request.url)?.scheme == 'https'
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageStarted: (_) {
            if (mounted) setState(() => _page = null);
          },
          onPageFinished: (url) {
            if (mounted) setState(() => _page = Uri.tryParse(url));
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() => _error = 'Could not load this page.');
            }
          },
        ),
      )
      ..loadRequest(widget.url);
  }

  Future<void> _readChart() async {
    setState(() {
      _extracting = true;
      _error = null;
    });
    try {
      final url = Uri.tryParse(await _browser.currentUrl() ?? '');
      if (!_canRead(url)) return;
      final data = await _browser.runJavaScriptReturningResult(r'''
        (() => {
          const texts = (selector) => [...document.querySelectorAll(selector)]
            .slice(0, 20)
            .filter(element => element.getClientRects().length > 0)
            .map(element => (element.innerText || '').slice(0, 60000))
            .filter(text => text.trim());
          return JSON.stringify([
            texts('pre, [class*="chordsheet" i], [data-content="chords"]'),
            texts('main, article, [role="main"]')
          ]);
        })()
      ''');
      final decoded = jsonDecode(data.toString());
      final groups =
          (decoded is String ? jsonDecode(decoded) : decoded) as List;
      for (final group in groups) {
        final chart = bestChordChart(
          (group as List).cast<String>(),
          title: widget.title,
          artist: widget.artist,
        );
        if (chart != null) {
          if (mounted) Navigator.pop(context, chart);
          return;
        }
      }
      if (mounted) {
        setState(
          () => _error =
              'No chart detected. Try another result or paste the chart.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not read the chart on this page.');
      }
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_canRead(_page) ? _page!.host : 'Find chords'),
      actions: [
        IconButton(
          tooltip: 'Back to search results',
          onPressed: () {
            setState(() => _error = null);
            _browser.loadRequest(widget.url);
          },
          icon: const Icon(Icons.search),
        ),
      ],
    ),
    body: Column(
      children: [
        Expanded(child: WebViewWidget(controller: _browser)),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error case final error?) Text(error),
                if (!_canRead(_page))
                  const Text('Open a chord chart from the search results.'),
                FilledButton(
                  onPressed: _canRead(_page) && !_extracting
                      ? _readChart
                      : null,
                  child: Text(_extracting ? 'Reading…' : 'Review chart'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
