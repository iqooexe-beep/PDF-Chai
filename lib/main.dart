import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const PdfChaiApp());

class PdfChaiApp extends StatefulWidget {
  const PdfChaiApp({super.key});
  @override
  State<PdfChaiApp> createState() => _PdfChaiAppState();
}

class _PdfChaiAppState extends State<PdfChaiApp> {
  ThemeMode _mode = ThemeMode.system;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getString('themeMode') ?? 'system';
      if (mounted) setState(() => _mode = v == 'dark' ? ThemeMode.dark : v == 'light' ? ThemeMode.light : ThemeMode.system);
    });
  }
  Future<void> _setMode(ThemeMode mode) async {
    setState(() => _mode = mode);
    final p = await SharedPreferences.getInstance();
    await p.setString('themeMode', mode.name);
  }
  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFB9683D),
      brightness: brightness,
      surface: dark ? const Color(0xFF151719) : const Color(0xFFFFFBF7),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark ? const Color(0xFF101214) : const Color(0xFFF7F3EF),
      textTheme: GoogleFonts.manropeTextTheme(ThemeData(brightness: brightness).textTheme),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? const Color(0xFF101214) : const Color(0xFFF7F3EF),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF1B1F22) : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: dark ? Colors.white10 : const Color(0xFFEDE5DE))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF202528) : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: dark ? Colors.white10 : const Color(0xFFEDE5DE))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: scheme.primary, width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
      ),
    );
  }
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PDF Chai?',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    themeMode: _mode,
    home: LibraryHome(themeMode: _mode, onThemeChanged: _setMode),
  );
}


class PdfItem {
  final String id, title, creator, year, source, sourceUrl;
  final int downloads;
  final String? pdfUrl;
  const PdfItem({required this.id, required this.title, required this.creator, required this.year,
    required this.downloads, required this.source, required this.sourceUrl, this.pdfUrl});
}

class MultiSourceSearch {
  static Future<Map<String, dynamic>> _json(Uri uri) async {
    final r = await http.get(uri, headers: {'User-Agent': 'PDFChai/1.1 (document discovery app)'})
        .timeout(const Duration(seconds: 22));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  static String _s(dynamic v, [String fallback = '']) =>
      v == null ? fallback : v is List ? v.join(', ') : '$v';
  static PdfItem _item(String id, String title, String creator, String year, String source,
      String sourceUrl, {String? pdfUrl, int downloads = 0}) => PdfItem(
    id: '$source:$id', title: title.isEmpty ? 'Untitled document' : title,
    creator: creator.isEmpty ? 'Unknown author' : creator, year: year,
    downloads: downloads, source: source, sourceUrl: sourceUrl, pdfUrl: pdfUrl,
  );

  static Future<List<PdfItem>> search(String query) async {
    // Each catalogue is isolated: one provider outage never blocks the other results.
    final jobs = <Future<List<PdfItem>>>[
      _internetArchive(query), _openLibrary(query), _googleBooks(query),
      _arxiv(query), _europePmc(query), _crossref(query), _zenodo(query),
      _doaj(query), _semanticScholar(query),
    ];
    final batches = await Future.wait(jobs.map((j) async {
      try { return await j; } catch (_) { return <PdfItem>[]; }
    }));
    final all = batches.expand((x) => x).toList();
    final seen = <String>{};
    return all.where((e) => seen.add('${e.title.toLowerCase()}|${e.creator.toLowerCase()}')).take(80).toList();
  }

  static Future<List<PdfItem>> _internetArchive(String q) async {
    final u = Uri.https('archive.org', '/advancedsearch.php', {
      'q': '(${q.replaceAll('"', '')}) AND mediatype:texts AND format:PDF',
      'fl[]': ['identifier','title','creator','year','date','downloads'],
      'rows':'20','page':'1','output':'json','sort[]':'downloads desc',
    });
    final j = await _json(u);
    final docs = (j['response']?['docs'] as List? ?? []);
    return docs.whereType<Map>().map((d) {
      final id = _s(d['identifier']);
      return _item(id, _s(d['title']), _s(d['creator']), _s(d['year'] ?? d['date']).split('-').first,
        'Internet Archive', 'https://archive.org/details/${Uri.encodeComponent(id)}',
        downloads: int.tryParse(_s(d['downloads'])) ?? 0);
    }).toList();
  }

  static Future<List<PdfItem>> _openLibrary(String q) async {
    final j = await _json(Uri.https('openlibrary.org','/search.json',{'q':q,'limit':'12','fields':'key,title,author_name,first_publish_year'}));
    return (j['docs'] as List? ?? []).whereType<Map>().map((d) {
      final key = _s(d['key']);
      return _item(key, _s(d['title']), _s(d['author_name']), _s(d['first_publish_year']),
        'Open Library', 'https://openlibrary.org$key');
    }).toList();
  }

  static Future<List<PdfItem>> _googleBooks(String q) async {
    final j = await _json(Uri.https('www.googleapis.com','/books/v1/volumes',{'q':q,'maxResults':'12'}));
    return (j['items'] as List? ?? []).whereType<Map>().map((d) {
      final v = (d['volumeInfo'] as Map?) ?? {};
      final a = (d['accessInfo'] as Map?) ?? {};
      final pdf = (a['pdf'] as Map?) ?? {};
      final id = _s(d['id']);
      return _item(id, _s(v['title']), _s(v['authors']), _s(v['publishedDate']).split('-').first,
        'Google Books', _s(v['infoLink'], 'https://books.google.com/books?id=$id'),
        pdfUrl: _s(pdf['downloadLink']).isEmpty ? null : _s(pdf['downloadLink']));
    }).toList();
  }

  static Future<List<PdfItem>> _arxiv(String q) async {
    final r = await http.get(Uri.https('export.arxiv.org','/api/query',{'search_query':'all:${q}', 'start':'0','max_results':'12'}))
        .timeout(const Duration(seconds: 22));
    if (r.statusCode != 200) throw Exception('arXiv unavailable');
    final xml = r.body;
    final entries = RegExp(r'<entry>([\s\S]*?)</entry>').allMatches(xml);
    String tag(String s, String t) => RegExp('<$t[^>]*>([\\s\\S]*?)</$t>').firstMatch(s)?.group(1)?.replaceAll(RegExp(r'<[^>]+>'),'').trim() ?? '';
    return entries.map((m) {
      final e = m.group(1)!;
      final id = tag(e,'id');
      final title = tag(e,'title').replaceAll(RegExp(r'\s+'),' ');
      final authorMatches = RegExp(r'<name>([\s\S]*?)</name>').allMatches(e);
      final authors = authorMatches.map((x)=>x.group(1)!.trim()).take(3).join(', ');
      final date = tag(e,'published');
      final pdf = RegExp(r'<link[^>]*title="pdf"[^>]*href="([^"]+)"').firstMatch(e)?.group(1);
      return _item(id, title, authors, date.split('-').first, 'arXiv', id,
        pdfUrl: pdf ?? (id.isEmpty ? null : '$id.pdf'));
    }).where((x)=>x.title.isNotEmpty).toList();
  }

  static Future<List<PdfItem>> _europePmc(String q) async {
    final j = await _json(Uri.https('www.ebi.ac.uk','/europepmc/webservices/rest/search',{'query':q,'format':'json','pageSize':'12'}));
    return ((j['resultList'] as Map?)?['result'] as List? ?? []).whereType<Map>().map((d) {
      final id = _s(d['id']);
      final urls = ((d['fullTextUrlList'] as Map?)?['fullTextUrl'] as List? ?? []).whereType<Map>();
      String? pdf;
      for (final u in urls) { if (_s(u['documentStyle']).toLowerCase().contains('pdf') || _s(u['url']).toLowerCase().endsWith('.pdf')) { pdf = _s(u['url']); break; } }
      final source = _s(d['source'],'MED');
      return _item('$source:$id',_s(d['title']),_s(d['authorString']),_s(d['firstPublicationDate']).split('-').first,
        'Europe PMC','https://europepmc.org/article/$source/$id',pdfUrl:pdf);
    }).toList();
  }

  static Future<List<PdfItem>> _crossref(String q) async {
    final j = await _json(Uri.https('api.crossref.org','/works',{'query':q,'rows':'12'}));
    return (((j['message'] as Map?)?['items']) as List? ?? []).whereType<Map>().map((d) {
      final title = _s((d['title'] as List?)?.first);
      final authors = (d['author'] as List? ?? []).whereType<Map>().take(3)
          .map((a)=>'${_s(a['given'])} ${_s(a['family'])}'.trim()).join(', ');
      final dateParts = ((d['published'] as Map?)?['date-parts'] as List? ?? []);
      final year = dateParts.isNotEmpty && (dateParts.first as List).isNotEmpty ? _s((dateParts.first as List).first) : '';
      final doi = _s(d['DOI']);
      final link = 'https://doi.org/$doi';
      final links = (d['link'] as List? ?? []).whereType<Map>();
      final pdf = links.map((x)=>_s(x['URL'])).firstWhere((x)=>x.toLowerCase().contains('pdf'),orElse:()=> '');
      return _item(doi,title,authors,year,'Crossref',link,pdfUrl:pdf.isEmpty?null:pdf);
    }).where((x)=>x.title.isNotEmpty).toList();
  }

  static Future<List<PdfItem>> _zenodo(String q) async {
    final j = await _json(Uri.https('zenodo.org','/api/records',{'q':q,'size':'12'}));
    return (j['hits']?['hits'] as List? ?? []).whereType<Map>().map((d) {
      final meta = (d['metadata'] as Map?) ?? {};
      final id = _s(d['id']);
      final files = (d['files'] as List? ?? []).whereType<Map>();
      final pdfFile = files.cast<Map?>().firstWhere((f)=>_s(f?['key']).toLowerCase().endsWith('.pdf'),orElse:()=>null);
      final pdf = pdfFile == null ? null : _s((pdfFile['links'] as Map?)?['self']);
      return _item(id,_s(meta['title']),_s(meta['creators'] is List ? (meta['creators'] as List).map((x)=>(x as Map)['name']).join(', ') : ''),_s(meta['publication_date']).split('-').first,
        'Zenodo',_s((d['links'] as Map?)?['html'],'https://zenodo.org/records/$id'),pdfUrl:pdf);
    }).toList();
  }


  static Future<List<PdfItem>> _doaj(String q) async {
    final encoded = Uri.encodeComponent(q);
    final j = await _json(Uri.https('doaj.org','/api/search/articles/$encoded',{'page':'1','pageSize':'10'}));
    return (j['results'] as List? ?? []).whereType<Map>().map((d) {
      final b = (d['bibjson'] as Map?) ?? {};
      final id = _s(d['id']);
      final links = (b['link'] as List? ?? []).whereType<Map>();
      String? pdf;
      for (final l in links) {
        final url = _s(l['url']);
        if (_s(l['type']).toLowerCase().contains('fulltext') || url.toLowerCase().endsWith('.pdf')) {
          if (url.isNotEmpty) { pdf = url; break; }
        }
      }
      final authors = (b['author'] as List? ?? []).whereType<Map>().take(3).map((a)=>_s(a['name'])).join(', ');
      final link = links.map((l)=>_s(l['url'])).firstWhere((u)=>u.isNotEmpty,orElse:()=> 'https://doaj.org');
      return _item(id,_s(b['title']),authors,_s(b['year']),'DOAJ',link,pdfUrl:pdf);
    }).where((x)=>x.title.isNotEmpty).toList();
  }

  static Future<List<PdfItem>> _semanticScholar(String q) async {
    final j = await _json(Uri.https('api.semanticscholar.org','/graph/v1/paper/search',{'query':q,'limit':'12','fields':'title,authors,year,openAccessPdf,url'}));
    return (j['data'] as List? ?? []).whereType<Map>().map((d) {
      final id = _s(d['paperId']);
      final authors = (d['authors'] as List? ?? []).whereType<Map>().take(3).map((a)=>_s(a['name'])).join(', ');
      final oa = (d['openAccessPdf'] as Map?) ?? {};
      final pdf = _s(oa['url']);
      return _item(id,_s(d['title']),authors,_s(d['year']),'Semantic Scholar',
        _s(d['url'],'https://www.semanticscholar.org/paper/$id'),pdfUrl:pdf.isEmpty?null:pdf);
    }).toList();
  }
}

class PdfPreviewPage extends StatelessWidget {
  final String title, filePath, sourceUrl;
  const PdfPreviewPage({super.key, required this.title, required this.filePath, required this.sourceUrl});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      actions: [IconButton(tooltip: 'Open original PDF', onPressed: () => launchUrl(Uri.parse(sourceUrl), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new_rounded))],
    ),
    body: PDFView(
      filePath: filePath,
      enableSwipe: true,
      swipeHorizontal: false,
      autoSpacing: true,
      pageFling: true,
      onError: (error) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('PDF preview error: $error'))),
    ),
  );
}

class LibraryHome extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  const LibraryHome({super.key, required this.themeMode, required this.onThemeChanged});
  @override
  State<LibraryHome> createState() => _LibraryHomeState();
}

class _LibraryHomeState extends State<LibraryHome> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<PdfItem> _results = [];
  bool _loading = false, _searched = false;
  String? _error;
  int _tab = 0;
  final Set<String> _favorites = {};
  @override
  void initState() { super.initState(); _loadFavorites(); }
  Future<void> _loadFavorites() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() => _favorites.addAll(p.getStringList('favorites') ?? []));
  }
  Future<void> _toggleFavorite(PdfItem item) async {
    setState(() => _favorites.contains(item.id) ? _favorites.remove(item.id) : _favorites.add(item.id));
    final p = await SharedPreferences.getInstance();
    await p.setStringList('favorites', _favorites.toList());
  }
  Future<void> _search([String? term]) async {
    final q = (term ?? _controller.text).trim();
    if (q.isEmpty) { _focus.requestFocus(); return; }
    _controller.text = q;
    FocusScope.of(context).unfocus();
    setState(() { _loading = true; _searched = true; _error = null; _results = []; _tab = 0; });
    try {
      final found = await MultiSourceSearch.search(q);
      if (mounted) setState(() => _results = found);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not reach the library. Check your connection and try again.');
    } finally { if (mounted) setState(() => _loading = false); }
  }
  Future<String?> _findArchivePdf(PdfItem item) async {
    final rawId = item.id.startsWith('Internet Archive:') ? item.id.substring('Internet Archive:'.length) : item.id;
    final uri = Uri.https('archive.org', '/metadata/${Uri.encodeComponent(rawId)}');
    final response = await http.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final files = data['files'] as List? ?? [];
    final candidates = files.whereType<Map>().where((f) {
      final name = '${f['name'] ?? ''}'.toLowerCase();
      return name.endsWith('.pdf') && f['private'] != 'true';
    }).toList();
    if (candidates.isEmpty) return null;
    candidates.sort((a,b) => ('${a['name']}'.toLowerCase().endsWith('_text.pdf') ? -1 : 0)
      .compareTo('${b['name']}'.toLowerCase().endsWith('_text.pdf') ? -1 : 0));
    final name = '${candidates.first['name']}';
    return 'https://archive.org/download/${Uri.encodeComponent(rawId)}/${Uri.encodeComponent(name)}';
  }

  Future<void> _open(PdfItem item, {required bool download}) async {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Finding an available PDF file…')));
    try {
      final url = item.pdfUrl ?? (item.source == 'Internet Archive' ? await _findArchivePdf(item) : null);
      if (url == null || url.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No direct PDF is listed by ${item.source}. Opening its source record instead.')));
        await launchUrl(Uri.parse(item.sourceUrl), mode: LaunchMode.externalApplication);
        return;
      }
      final uri = Uri.parse(url);
      if (download) {
        final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open this PDF link.')));
      } else {
        final response = await http.get(uri).timeout(const Duration(seconds: 60));
        if (response.statusCode != 200) throw Exception('PDF download failed');
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/pdf_chai_${item.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf');
        await file.writeAsBytes(response.bodyBytes, flush: true);
        if (mounted) await Navigator.push(context, MaterialPageRoute(builder: (_) => PdfPreviewPage(title: item.title, filePath: file.path, sourceUrl: url)));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Unable to retrieve the PDF. Please try again.')));
    }
  }
  Future<void> _source(PdfItem item) async {
    await launchUrl(Uri.parse(item.sourceUrl), mode: LaunchMode.externalApplication);
  }
  @override
  void dispose() { _controller.dispose(); _focus.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final visible = _tab == 1 ? _results.where((e) => _favorites.contains(e.id)).toList() : _results;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.local_cafe_rounded, color: Colors.white, size: 22)),
          const SizedBox(width: 10),
          Text('PDF Chai?', style: GoogleFonts.manrope(fontWeight: FontWeight.w800, letterSpacing: -0.7, fontSize: 21)),
        ]),
        actions: [
          IconButton(tooltip: 'Appearance', onPressed: _showTheme, icon: const Icon(Icons.palette_outlined)),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(child: Column(children: [
        Expanded(child: _tab == 2 ? _about() : CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_tab == 0 && !_searched) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(22, 25, 22, 24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: dark ? [const Color(0xFF563421), const Color(0xFF30231E)] : [const Color(0xFFB9683D), const Color(0xFF8D492F)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(27),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(30)), child: const Text('YOUR POCKET-SIZED LIBRARY', style: TextStyle(color: Colors.white, fontSize: 10, letterSpacing: 1.1, fontWeight: FontWeight.w800))),
                      const SizedBox(height: 18),
                      Text('A whole library.\nJust one search away.', style: GoogleFonts.manrope(color: Colors.white, fontSize: 27, height: 1.16, fontWeight: FontWeight.w800, letterSpacing: -1)),
                      const SizedBox(height: 10),
                      Text('Search books, journals and research papers across nine public catalogues.', style: TextStyle(color: Colors.white.withValues(alpha: .85), height: 1.45, fontSize: 13)),
                      const SizedBox(height: 18),
                      const Row(children: [
                        Icon(Icons.public_rounded, color: Colors.white, size: 16),
                        SizedBox(width: 7),
                        Text('Searching 9 open catalogues', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 25),
                  Text('What are you looking for?', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.5)),
                  const SizedBox(height: 5),
                  Text('Search by title, author or topic', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ] else ...[
                  Text(_tab == 1 ? 'Your saved shelf' : 'Search results', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.7)),
                  const SizedBox(height: 5),
                  Text(_tab == 1 ? 'Your bookmarked documents' : 'Documents matching your search', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _controller, focusNode: _focus, textInputAction: TextInputAction.search, onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    hintText: 'e.g. The Alchemist, physics notes…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: IconButton(onPressed: () => _search(), icon: Icon(Icons.arrow_forward_rounded, color: theme.colorScheme.primary)),
                  ),
                ),
                const SizedBox(height: 13),
                if (!_searched && _tab == 0) Wrap(spacing: 8, runSpacing: 8, children: [
                  _suggestion('Computer science', Icons.computer_rounded),
                  _suggestion('Mathematics', Icons.functions_rounded),
                  _suggestion('Literature', Icons.auto_stories_rounded),
                ]),
                if (_searched && !_loading && _error == null) Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    Icon(Icons.auto_awesome_rounded, size: 15, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Text('${visible.length} results${_tab == 1 ? ' saved' : ''}', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ]),
                ),
              ]),
            )),
            if (_loading) const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator())),
            if (_error != null) SliverFillRemaining(hasScrollBody: false, child: _empty(Icons.wifi_off_rounded, 'Connection hiccup', _error!, action: 'Try again', onAction: _search)),
            if (!_loading && _error == null && _searched && visible.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: _empty(Icons.menu_book_rounded, _tab == 1 ? 'Nothing saved yet' : 'No PDFs found', _tab == 1 ? 'Save documents you want to find later.' : 'Try a shorter title, another spelling or a broader keyword.')),
            if (!_loading && visible.isNotEmpty)
              SliverPadding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, i) => _resultCard(visible[i]),
              )),
            if (!_searched && _tab == 0) SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .55), borderRadius: BorderRadius.circular(18)), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.info_outline_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 11),
                Expanded(child: Text('PDF Chai? finds publicly indexed PDF files. Availability and download rights depend on each original source. Always respect copyright and access terms.', style: theme.textTheme.bodySmall?.copyWith(height: 1.45, color: theme.colorScheme.onSurfaceVariant))),
              ])),
            )),
          ],
        )),
        NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (v) { setState(() { _tab = v; if (v == 1) _searched = true; }); },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore_rounded), label: 'Explore'),
            NavigationDestination(icon: Icon(Icons.bookmark_border_rounded), selectedIcon: Icon(Icons.bookmark_rounded), label: 'Saved'),
            NavigationDestination(icon: Icon(Icons.info_outline_rounded), selectedIcon: Icon(Icons.info_rounded), label: 'About'),
          ],
        ),
      ])),
    );
  }

  Widget _suggestion(String label, IconData icon) => ActionChip(
    avatar: Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
    label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    onPressed: () => _search(label),
    side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    backgroundColor: Theme.of(context).colorScheme.surface,
  );

  Widget _resultCard(PdfItem item) {
    final theme = Theme.of(context);
    final saved = _favorites.contains(item.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 13),
      child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 48, height: 58, decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(13)), child: Icon(Icons.picture_as_pdf_rounded, color: theme.colorScheme.primary, size: 27)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.25)),
            const SizedBox(height: 5),
            Text(item.creator, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(item.source, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            Wrap(spacing: 9, children: [
              if (item.year.isNotEmpty) _meta(Icons.calendar_today_rounded, item.year),
              _meta(Icons.download_rounded, _compact(item.downloads)),
            ]),
          ])),
          IconButton(tooltip: saved ? 'Remove saved' : 'Save document', onPressed: () => _toggleFavorite(item), icon: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: saved ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant)),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _source(item), icon: const Icon(Icons.open_in_new_rounded, size: 16), label: const Text('Source'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(onPressed: () => _open(item, download: false), icon: const Icon(Icons.visibility_rounded, size: 16), label: Text(item.pdfUrl != null || item.source == 'Internet Archive' ? 'Preview' : 'Open'))),
          const SizedBox(width: 8),
          IconButton.filledTonal(tooltip: item.pdfUrl == null ? 'Open original source' : 'Open PDF download', onPressed: () => _open(item, download: true), icon: const Icon(Icons.download_rounded)), 
        ]),
      ])),
    );
  }
  Widget _meta(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 11, color: Theme.of(context).colorScheme.onSurfaceVariant), const SizedBox(width: 4), Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant))]);
  String _compact(int n) => n >= 1000000 ? '${(n/1000000).toStringAsFixed(1)}M' : n >= 1000 ? '${(n/1000).toStringAsFixed(1)}K' : '$n';
  Widget _empty(IconData icon, String title, String message, {String? action, VoidCallback? onAction}) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    Icon(icon, size: 43, color: Theme.of(context).colorScheme.primary),
    const SizedBox(height: 14),
    Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
    const SizedBox(height: 7),
    Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.45)),
    if (action != null) ...[const SizedBox(height: 16), FilledButton(onPressed: onAction, child: Text(action))],
  ])));
  Widget _about() => ListView(padding: const EdgeInsets.all(20), children: [
    Text('Made for curious minds.', style: GoogleFonts.manrope(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.8)),
    const SizedBox(height: 8),
    Text('PDF Chai? searches multiple public book and research catalogues, then links you to the original record or an available PDF file.', style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
    const SizedBox(height: 22),
    Card(child: Column(children: const [
      ListTile(leading: Icon(Icons.public_rounded), title: Text('Search providers'), subtitle: Text('Internet Archive · Open Library · Google Books · arXiv · Europe PMC / PMC · DOAJ · Crossref · Zenodo · Semantic Scholar')),
      Divider(height: 1, indent: 56),
      ListTile(leading: Icon(Icons.verified_user_outlined), title: Text('Responsible access'), subtitle: Text('Downloads are provided by the original source.')),
      Divider(height: 1, indent: 56),
      ListTile(leading: Icon(Icons.favorite_border_rounded), title: Text('Your library'), subtitle: Text('Saved items are stored on this device.')),
    ])),
    const SizedBox(height: 14),
    OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse('https://archive.org'), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new), label: const Text('Visit Internet Archive')),
    const SizedBox(height: 8),
    Text('PDF Chai? · Version 1.1.0', textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  ]);
  void _showTheme() {
    showModalBottomSheet(context: context, showDragHandle: true, builder: (ctx) => Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Choose your look', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 14),
      for (final entry in [(ThemeMode.system, 'System default', Icons.brightness_auto_rounded), (ThemeMode.light, 'Light theme', Icons.light_mode_rounded), (ThemeMode.dark, 'Dark theme', Icons.dark_mode_rounded)])
        ListTile(contentPadding: EdgeInsets.zero, leading: Icon(entry.$3), title: Text(entry.$2), trailing: widget.themeMode == entry.$1 ? Icon(Icons.check_circle_rounded, color: Theme.of(context).colorScheme.primary) : null, onTap: () { widget.onThemeChanged(entry.$1); Navigator.pop(ctx); }),
    ])));
  }
}
