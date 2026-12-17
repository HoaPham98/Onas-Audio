import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../controllers/library_controller.dart';
import '../controllers/player_controller.dart';
import '../controllers/prerender_queue_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';
import '../utils/vietnamese_nfc.dart';
import '../widgets/ereader_chrome.dart';

/// Responsive Library screen with adaptive grid columns, search, progress,
/// `.epub` file import, and book deletion.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.controller,
    required this.spec,
    required this.onOpenBook,
    this.onOpenChapter,
    this.preRenderQueueController,
    this.fontFamily = ReaderFontFamily.beVietnamPro,
    this.chapterCachedResolver,
  });

  final LibraryController controller;
  final OnasAdaptiveSpec spec;
  final ValueChanged<Audiobook> onOpenBook;
  final void Function(Audiobook book, int chapterIndex)? onOpenChapter;
  final PreRenderQueueController? preRenderQueueController;
  final ReaderFontFamily fontFamily;
  final bool Function(String chapterId)? chapterCachedResolver;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final TextEditingController _searchCtrl;
  String? _selectedBookId;
  bool _ereaderDetailMode = false;

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: widget.controller.searchQuery);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _columnCountForWidth(double width) {
    if (width < 600) return 2;
    if (width < 840) return 3;
    if (width < 1200) return 4;
    return 5;
  }

  Future<void> _pickAndImportEpub() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['epub'],
      dialogTitle: 'Chọn tệp sách EPUB',
    );
    final path = result?.files.single.path;
    if (path == null || path.isEmpty || !mounted) return;

    final book = await widget.controller.importEpubFile(path);
    if (!mounted) return;

    final error = widget.controller.importError;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      widget.controller.clearImportError();
      return;
    }

    if (book != null) {
      widget.onOpenBook(book);
    }
  }

  Future<void> _confirmDeleteBook(Audiobook book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa sách khỏi thư viện?'),
        content: Text('Xóa "${book.title}" và toàn bộ tiến độ đọc đã lưu?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteBook(book.id);
      if (!mounted) return;
      if (_selectedBookId == book.id) {
        setState(() {
          _selectedBookId = null;
          _ereaderDetailMode = false;
        });
      }
    }
  }

  bool _isChapterCached(String chapterId) {
    final resolver = widget.chapterCachedResolver;
    if (resolver != null) return resolver(chapterId);
    return widget.preRenderQueueController?.isChapterCached(chapterId) ?? false;
  }

  Audiobook? _findBook(List<Audiobook> books, String? id) {
    if (id == null) return null;
    for (final book in books) {
      if (book.id == id) return book;
    }
    return null;
  }

  void _handleEreaderSearchChanged(String query) {
    widget.controller.setSearchQuery(query);
    final filtered = widget.controller.filteredBooks;
    if (filtered.isEmpty) return;
    final allBooks = widget.controller.allBooks;
    final current =
        _selectedBookId ?? (allBooks.isEmpty ? null : allBooks.first.id);
    final stillVisible = filtered.any((book) => book.id == current);
    if (!stillVisible) {
      setState(() => _selectedBookId = filtered.first.id);
    }
  }

  void _clearEreaderSearch() {
    _searchCtrl.clear();
    _handleEreaderSearchChanged('');
  }

  bool get _usesTwoPaneLibrary =>
      widget.spec.isExpanded || widget.spec.verticalHinge != null;

  void _selectEreaderBook(Audiobook book) {
    setState(() {
      _selectedBookId = book.id;
      if (!_usesTwoPaneLibrary) {
        _ereaderDetailMode = true;
      }
    });
  }

  void _stepEreaderBook(List<Audiobook> allBooks, int delta) {
    if (allBooks.isEmpty) return;
    final controllerBooks = widget.controller.allBooks;
    final currentId =
        _selectedBookId ??
        (controllerBooks.isEmpty ? null : controllerBooks.first.id);
    final currentIndex = allBooks.indexWhere((b) => b.id == currentId);
    final safeIndex = currentIndex < 0 ? 0 : currentIndex;
    final target = (safeIndex + delta + allBooks.length) % allBooks.length;
    setState(() => _selectedBookId = allBooks[target].id);
  }

  void _leaveEreaderDetail() {
    if (!_ereaderDetailMode) return;
    setState(() => _ereaderDetailMode = false);
  }

  Widget _wrapEreaderLayeredSheet(OnasComponentTokens tokens, Widget child) {
    final horizontalMargin = widget.spec.isCompact ? 0.0 : 16.0;
    return Padding(
      padding: EdgeInsets.only(left: horizontalMargin, right: horizontalMargin),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tokens.readerSheetRadius),
        ),
        child: ColoredBox(color: tokens.readerSheetBg, child: child),
      ),
    );
  }

  Widget _wrapEreaderSideSheet(OnasComponentTokens tokens, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tokens.readerSheetRadius),
        ),
        child: ColoredBox(color: tokens.readerSheetBg, child: child),
      ),
    );
  }

  Widget _buildEreaderWorkspace(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required List<Audiobook> allBooks,
    required List<Audiobook> visibleBooks,
    required Audiobook? selected,
    required int selectedIndex,
    required bool isImporting,
  }) {
    if (selected == null) {
      final listSheet = _buildEreaderListSheet(
        context,
        palette: palette,
        tokens: tokens,
        visibleBooks: visibleBooks,
        selectedId: null,
        isImporting: isImporting,
      );
      if (_usesTwoPaneLibrary) {
        return OnasTwoPane(
          spec: widget.spec,
          startPane: _buildEreaderEmptyContextPane(context, palette),
          endPane: _wrapEreaderSideSheet(tokens, listSheet),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Text(
              'Thư Viện Sách Nói',
              style: OnasFontResolver.display(
                widget.fontFamily,
                base: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: palette.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Expanded(child: _wrapEreaderLayeredSheet(tokens, listSheet)),
        ],
      );
    }

    if (_usesTwoPaneLibrary) {
      final contextPane = _buildEreaderContextPane(
        context,
        palette: palette,
        tokens: tokens,
        allBooks: allBooks,
        selected: selected,
        selectedIndex: selectedIndex,
      );
      final listSheet = _buildEreaderListSheet(
        context,
        palette: palette,
        tokens: tokens,
        visibleBooks: visibleBooks,
        selectedId: selected.id,
        isImporting: isImporting,
      );
      return OnasTwoPane(
        spec: widget.spec,
        startPane: contextPane,
        endPane: _wrapEreaderSideSheet(tokens, listSheet),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final dense = constraints.maxHeight < 500;
        if (_ereaderDetailMode) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildEreaderHero(
                context,
                palette: palette,
                selected: selected,
                allBooks: allBooks,
                selectedIndex: selectedIndex,
                detail: true,
                dense: dense,
              ),
              Expanded(
                child: _wrapEreaderLayeredSheet(
                  tokens,
                  _buildEreaderDetailSheet(context, palette, tokens, selected),
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildEreaderHero(
              context,
              palette: palette,
              selected: selected,
              allBooks: allBooks,
              selectedIndex: selectedIndex,
              detail: false,
              dense: dense,
            ),
            Expanded(
              child: _wrapEreaderLayeredSheet(
                tokens,
                _buildEreaderListSheet(
                  context,
                  palette: palette,
                  tokens: tokens,
                  visibleBooks: visibleBooks,
                  selectedId: selected.id,
                  isImporting: isImporting,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEreaderEmptyContextPane(
    BuildContext context,
    OnasPalette palette,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 120,
            width: double.infinity,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: -28,
                  top: -16,
                  child: EreaderOrb(
                    size: 138,
                    orbColor: palette.accent,
                    ringColor: palette.accent,
                  ),
                ),
              ],
            ),
          ),
          Text(
            'Thư Viện Sách Nói',
            style: OnasFontResolver.display(
              widget.fontFamily,
              base: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: palette.foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Chưa có sách. Hãy nhập tệp EPUB đầu tiên để bắt đầu đọc và nghe offline.',
            style: OnasFontResolver.ui(
              widget.fontFamily,
              base: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: palette.primary, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEreaderHero(
    BuildContext context, {
    required OnasPalette palette,
    required Audiobook selected,
    required List<Audiobook> allBooks,
    required int selectedIndex,
    required bool detail,
    required bool dense,
  }) {
    final displaySmall = OnasFontResolver.display(
      widget.fontFamily,
      base: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: palette.foreground,
        fontSize: 17,
        fontWeight: FontWeight.w500,
        height: 1.25,
      ),
    );
    final displayLarge = OnasFontResolver.display(
      widget.fontFamily,
      base: Theme.of(context).textTheme.headlineSmall?.copyWith(
        color: palette.foreground,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
    );
    final titleStyle = OnasFontResolver.display(
      widget.fontFamily,
      base: Theme.of(context).textTheme.headlineSmall?.copyWith(
        color: palette.foreground,
        fontSize: 23,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
    );
    final authorStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: palette.foreground,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
    );
    final metaStyle = OnasTheme.tabular(
      OnasFontResolver.ui(
        widget.fontFamily,
        base: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: palette.primary, fontSize: 12, height: 1.35),
      ),
    );
    final pct = (selected.progress * 100).round();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (!dense)
          Positioned(
            right: -30,
            top: -34,
            child: EreaderOrb(
              size: 120,
              orbColor: palette.accent,
              ringColor: palette.accent,
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, dense ? 8 : 14, 20, dense ? 6 : 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!dense) ...[
                if (detail)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 285),
                    child: Text(
                      selected.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: authorStyle,
                    ),
                  )
                else ...[
                  Text('Thư Viện Sách Nói', style: displaySmall),
                  Text('Của Riêng Bạn', style: displayLarge),
                ],
                SizedBox(height: detail ? 6 : 10),
              ],
              _EreaderIndexStepper(
                bookCount: allBooks.length,
                selectedIndex: selectedIndex,
                palette: palette,
                fontFamily: widget.fontFamily,
                compact: widget.spec.isCompact,
                onPrevious: () => _stepEreaderBook(allBooks, -1),
                onNext: () => _stepEreaderBook(allBooks, 1),
              ),
              if (detail && !dense) ...[
                const SizedBox(height: 10),
                Text(
                  normalizeVietnameseNfc(selected.title),
                  key: const Key('ereaderDetailHeroTitle'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
                const SizedBox(height: 4),
                Text(
                  '${selected.chapters.length} chương • Đã nghe $pct%',
                  style: metaStyle,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEreaderSearchField(
    BuildContext context,
    OnasPalette palette,
    OnasComponentTokens tokens,
  ) {
    return TextField(
      key: const Key('ereaderLibrarySearchField'),
      controller: _searchCtrl,
      onChanged: _handleEreaderSearchChanged,
      textInputAction: TextInputAction.search,
      style: OnasFontResolver.ui(
        widget.fontFamily,
        base: TextStyle(color: tokens.readerSheetText, fontSize: 14),
      ),
      cursorColor: tokens.readerSheetAccent,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Tìm sách EPUB...',
        hintStyle: OnasFontResolver.ui(
          widget.fontFamily,
          base: TextStyle(color: tokens.readerSheetBody, fontSize: 13),
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          color: tokens.readerSheetBody,
          size: 20,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 48,
        ),
        suffixIcon: _searchCtrl.text.isEmpty
            ? null
            : Semantics(
                button: true,
                label: 'Xóa tìm kiếm',
                child: IconButton(
                  key: const Key('ereaderLibraryClearSearchBtn'),
                  tooltip: 'Xóa tìm kiếm',
                  onPressed: _clearEreaderSearch,
                  color: tokens.readerSheetBody,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 48,
          minHeight: 48,
        ),
        border: InputBorder.none,
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: tokens.readerSheetHairline),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: tokens.readerSheetAccent, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );
  }

  Widget _buildEreaderImportButton(
    BuildContext context,
    OnasPalette palette,
    OnasComponentTokens tokens,
    bool isImporting,
  ) {
    final labelStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    );
    return Semantics(
      button: true,
      enabled: !isImporting,
      label: isImporting ? 'Đang nhập EPUB' : 'Nhập sách EPUB',
      onTap: isImporting ? null : _pickAndImportEpub,
      child: ExcludeSemantics(
        child: OutlinedButton.icon(
          key: const Key('ereaderLibraryImportBtn'),
          onPressed: isImporting ? null : _pickAndImportEpub,
          style: OutlinedButton.styleFrom(
            foregroundColor: tokens.readerSheetAccent,
            disabledForegroundColor: tokens.readerSheetBody,
            side: BorderSide(
              color: tokens.readerSheetAccent.withValues(alpha: 0.8),
            ),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            textStyle: labelStyle,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(OnasPrimitives.radiusPill),
            ),
          ),
          icon: isImporting
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.readerSheetAccent,
                  ),
                )
              : const Icon(Icons.add_rounded, size: 18),
          label: Text(isImporting ? 'Đang nhập...' : 'Nhập EPUB'),
        ),
      ),
    );
  }

  Widget _buildEreaderListSheet(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required List<Audiobook> visibleBooks,
    required String? selectedId,
    required bool isImporting,
  }) {
    final searchField = _buildEreaderSearchField(context, palette, tokens);
    final importButton = _buildEreaderImportButton(
      context,
      palette,
      tokens,
      isImporting,
    );
    return Column(
      key: const Key('ereaderLibraryListSheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 10, 8),
          child: LayoutBuilder(
            builder: (context, headerConstraints) {
              final wideHeader = headerConstraints.maxWidth >= 520;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: wideHeader
                        ? Row(
                            children: [
                              Expanded(child: searchField),
                              const SizedBox(width: 12),
                              importButton,
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              searchField,
                              const SizedBox(height: 4),
                              importButton,
                            ],
                          ),
                  ),
                  const SizedBox(width: 8),
                  const EreaderHerringboneBadge(size: 80),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Divider(
            height: 1,
            thickness: 1,
            color: tokens.readerSheetHairline.withValues(alpha: 0.5),
          ),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: visibleBooks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Không tìm thấy sách phù hợp.',
                      textAlign: TextAlign.center,
                      style: OnasFontResolver.ui(
                        widget.fontFamily,
                        base: TextStyle(
                          color: tokens.readerSheetBody,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  key: const PageStorageKey<String>(
                    'ereader_library_book_list',
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 6, 10, 24),
                  itemCount: visibleBooks.length,
                  separatorBuilder: (_, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: tokens.readerSheetHairline.withValues(alpha: 0.5),
                    ),
                  ),
                  itemBuilder: (context, index) {
                    final book = visibleBooks[index];
                    return _buildEreaderBookListRow(
                      context,
                      palette: palette,
                      tokens: tokens,
                      book: book,
                      selected: book.id == selectedId,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEreaderBookListRow(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required Audiobook book,
    required bool selected,
  }) {
    final pct = (book.progress * 100).round();
    final titleStyle = OnasFontResolver.display(
      widget.fontFamily,
      base: TextStyle(
        color: tokens.readerSheetText,
        fontSize: 18,
        fontWeight: FontWeight.w500,
        height: 1.25,
      ),
    );
    final metaStyle = OnasTheme.tabular(
      OnasFontResolver.ui(
        widget.fontFamily,
        base: TextStyle(
          color: selected ? tokens.readerSheetText : tokens.readerSheetBody,
          fontSize: 12,
          height: 1.4,
        ),
      ),
    );
    final radius = BorderRadius.circular(OnasPrimitives.radiusControl);
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          color: selected ? tokens.readerSheetHighlightBg : Colors.transparent,
          borderRadius: radius,
        ),
        child: InkWell(
          key: Key('ereaderBookRow_${book.id}'),
          onTap: () => _selectEreaderBook(book),
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 2, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        normalizeVietnameseNfc(book.title),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${book.author} • $pct% • ${book.chapters.length} chương',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: metaStyle,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Semantics(
                  button: true,
                  label: 'Mở sách ${book.title}',
                  child: IconButton(
                    key: Key('ereaderBookOpen_${book.id}'),
                    tooltip: 'Mở sách ${book.title}',
                    onPressed: () => widget.onOpenBook(book),
                    color: selected
                        ? tokens.readerSheetText
                        : tokens.readerSheetAccent,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEreaderContextPane(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required List<Audiobook> allBooks,
    required Audiobook selected,
    required int selectedIndex,
  }) {
    final pct = (selected.progress * 100).round();
    final sectionStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: palette.primary,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
      ),
    );
    final titleStyle = OnasFontResolver.display(
      widget.fontFamily,
      base: Theme.of(context).textTheme.headlineSmall?.copyWith(
        color: palette.foreground,
        fontSize: 26,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
    );
    final metaStyle = OnasTheme.tabular(
      OnasFontResolver.ui(
        widget.fontFamily,
        base: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: palette.primary, fontSize: 12, height: 1.4),
      ),
    );
    final authorStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: palette.foreground,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.3,
      ),
    );
    return ClipRect(
      key: const Key('ereaderLibraryContextPane'),
      child: SingleChildScrollView(
        key: const PageStorageKey<String>('ereader_library_context_scroll'),
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 122,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    left: -36,
                    top: -14,
                    child: EreaderOrb(
                      size: 148,
                      orbColor: palette.accent,
                      ringColor: palette.accent,
                    ),
                  ),
                  Positioned(
                    right: 24,
                    bottom: 12,
                    width: 150,
                    child: Text(
                      selected.author,
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: authorStyle,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _EreaderIndexStepper(
                    bookCount: allBooks.length,
                    selectedIndex: selectedIndex,
                    palette: palette,
                    fontFamily: widget.fontFamily,
                    compact: false,
                    onPrevious: () => _stepEreaderBook(allBooks, -1),
                    onNext: () => _stepEreaderBook(allBooks, 1),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    normalizeVietnameseNfc(selected.title),
                    key: const Key('ereaderContextTitle'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${selected.chapters.length} chương • Đã nghe $pct%',
                    style: metaStyle,
                  ),
                  const SizedBox(height: 12),
                  _buildEreaderDeleteButton(
                    context,
                    palette: palette,
                    tokens: tokens,
                    book: selected,
                    onCharcoal: false,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 2,
                        decoration: BoxDecoration(
                          color: palette.accent,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('MỤC LỤC CHƯƠNG', style: sectionStyle),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ..._buildEreaderTocRows(
                    context,
                    palette: palette,
                    tokens: tokens,
                    book: selected,
                    onCharcoal: false,
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _buildEreaderOpenBookButton(
                      context,
                      palette: palette,
                      tokens: tokens,
                      book: selected,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEreaderDetailSheet(
    BuildContext context,
    OnasPalette palette,
    OnasComponentTokens tokens,
    Audiobook selected,
  ) {
    final titleStyle = OnasFontResolver.display(
      widget.fontFamily,
      base: TextStyle(
        color: tokens.readerSheetText,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
    );
    final metaStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: TextStyle(color: tokens.readerSheetBody, fontSize: 12, height: 1.4),
    );
    final sectionStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: TextStyle(
        color: tokens.readerSheetBody,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        height: 1.3,
      ),
    );
    final pct = (selected.progress * 100).round();
    return ListView(
      key: const PageStorageKey<String>('ereader_library_detail_scroll'),
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    key: const Key('ereaderLibraryBackToListBtn'),
                    onPressed: _leaveEreaderDetail,
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.readerSheetAccent,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      textStyle: OnasFontResolver.ui(
                        widget.fontFamily,
                        base: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Danh sách sách'),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    normalizeVietnameseNfc(selected.title),
                    key: const Key('ereaderDetailTitle'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${selected.author} • ${selected.chapters.length} chương',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: metaStyle,
                  ),
                  const SizedBox(height: 2),
                  Text('Tiến độ: $pct%', style: OnasTheme.tabular(metaStyle)),
                  const SizedBox(height: 8),
                  _buildEreaderDeleteButton(
                    context,
                    palette: palette,
                    tokens: tokens,
                    book: selected,
                    onCharcoal: true,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const EreaderHerringboneBadge(size: 80),
          ],
        ),
        const SizedBox(height: 10),
        Divider(
          height: 1,
          thickness: 1,
          color: tokens.readerSheetHairline.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text('MỤC LỤC CHƯƠNG', style: sectionStyle),
        ),
        const SizedBox(height: 2),
        ..._buildEreaderTocRows(
          context,
          palette: palette,
          tokens: tokens,
          book: selected,
          onCharcoal: true,
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: _buildEreaderOpenBookButton(
            context,
            palette: palette,
            tokens: tokens,
            book: selected,
          ),
        ),
      ],
    );
  }

  Widget _buildEreaderDeleteButton(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required Audiobook book,
    required bool onCharcoal,
  }) {
    final foreground = onCharcoal
        ? tokens.readerSheetAccent
        : palette.secondary;
    final borderColor = onCharcoal
        ? tokens.readerSheetHairline
        : palette.secondary.withValues(alpha: 0.65);
    return Semantics(
      button: true,
      label: 'Xóa sách ${book.title}',
      child: OutlinedButton.icon(
        key: const Key('ereaderDeleteBookBtn'),
        onPressed: () => _confirmDeleteBook(book),
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          side: BorderSide(color: borderColor),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          textStyle: OnasFontResolver.ui(
            widget.fontFamily,
            base: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(OnasPrimitives.radiusPill),
          ),
        ),
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        label: const Text('Xóa sách'),
      ),
    );
  }

  Widget _buildEreaderOpenBookButton(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required Audiobook book,
  }) {
    final hasProgress = book.progress > 0 || book.currentChapterIndex > 0;
    return FilledButton.icon(
      key: const Key('ereaderOpenBookBtn'),
      onPressed: () => widget.onOpenBook(book),
      style: FilledButton.styleFrom(
        backgroundColor: tokens.audioPlayButtonBg,
        foregroundColor: palette.onAccent,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        textStyle: OnasFontResolver.ui(
          widget.fontFamily,
          base: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OnasPrimitives.radiusPill),
        ),
      ),
      icon: const Icon(Icons.play_arrow_rounded, size: 20),
      label: Text(hasProgress ? 'Đọc & Nghe tiếp' : 'Bắt đầu đọc & nghe'),
    );
  }

  List<Widget> _buildEreaderTocRows(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required Audiobook book,
    required bool onCharcoal,
  }) {
    return [
      for (var index = 0; index < book.chapters.length; index++)
        _buildEreaderTocRow(
          context,
          palette: palette,
          tokens: tokens,
          book: book,
          chapterIndex: index,
          onCharcoal: onCharcoal,
        ),
    ];
  }

  Widget _buildEreaderTocRow(
    BuildContext context, {
    required OnasPalette palette,
    required OnasComponentTokens tokens,
    required Audiobook book,
    required int chapterIndex,
    required bool onCharcoal,
  }) {
    final chapter = book.chapters[chapterIndex];
    final isCached = _isChapterCached(chapter.id);
    final activeIndex = book.currentChapterIndex.clamp(
      0,
      book.chapters.isEmpty ? 0 : book.chapters.length - 1,
    );
    final selected = chapterIndex == activeIndex;
    final titleColor = onCharcoal
        ? (selected ? tokens.readerSheetAccent : tokens.readerSheetText)
        : (selected ? palette.secondary : palette.foreground);
    final mutedColor = onCharcoal ? tokens.readerSheetBody : palette.primary;
    final accentColor = onCharcoal
        ? tokens.readerSheetAccent
        : palette.secondary;
    final dividerColor = onCharcoal
        ? tokens.readerSheetHairline.withValues(alpha: 0.5)
        : palette.border;
    final titleStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: TextStyle(
        color: titleColor,
        fontSize: onCharcoal ? 13 : 12.5,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        height: 1.32,
      ),
    );
    final statusColor = isCached ? accentColor : mutedColor;
    final statusStyle = OnasFontResolver.ui(
      widget.fontFamily,
      base: TextStyle(
        color: statusColor,
        fontSize: 10.5,
        fontWeight: isCached ? FontWeight.w600 : FontWeight.w400,
        height: 1.25,
      ),
    );
    final duration = PlayerController.formatDuration(
      chapter.totalDurationSeconds,
    );
    final durationStyle = OnasTheme.tabular(
      OnasFontResolver.display(
        widget.fontFamily,
        base: TextStyle(
          color: mutedColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w400,
          height: 1.25,
        ),
      ),
    );
    final statusLabel = isCached ? 'Đã tạo audio' : 'Chưa tạo';
    void onTap() {
      final openChapter = widget.onOpenChapter;
      if (openChapter != null) {
        openChapter(book, chapterIndex);
      } else {
        widget.onOpenBook(book);
      }
    }

    return Semantics(
      button: true,
      selected: selected,
      label: '${chapter.title}, $statusLabel, thời lượng $duration',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('ereaderTocRow_${chapter.id}'),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: dividerColor, width: 1),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isCached)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, top: 1),
                          child: Icon(
                            Icons.offline_pin_rounded,
                            size: 15,
                            color: accentColor,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          chapter.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          statusLabel,
                          key: Key('ereaderTocStatus_${chapter.id}'),
                          style: statusStyle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(duration, style: durationStyle),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final tokens = OnasComponentTokens.of(context);
    final cols = _columnCountForWidth(widget.spec.width);
    final queue = widget.preRenderQueueController;

    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, ?queue]),
      builder: (context, _) {
        final books = widget.controller.filteredBooks;
        final allBooks = widget.controller.allBooks;
        final isImporting = widget.controller.isImporting;
        if (tokens.usesEreaderLayout) {
          final selected =
              _findBook(allBooks, _selectedBookId) ??
              (allBooks.isEmpty ? null : allBooks.first);
          final selectedIndex = selected == null
              ? 0
              : allBooks.indexWhere((book) => book.id == selected.id);
          return _buildEreaderWorkspace(
            context,
            palette: palette,
            tokens: tokens,
            allBooks: allBooks,
            visibleBooks: books,
            selected: selected,
            selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
            isImporting: isImporting,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Thư viện sách nói',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: isImporting ? null : _pickAndImportEpub,
                    icon: isImporting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_rounded),
                    label: Text(isImporting ? 'Đang nhập...' : 'Nhập EPUB'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _searchCtrl,
                onChanged: widget.controller.setSearchQuery,
                decoration: InputDecoration(
                  labelText: 'Tìm kiếm sách',
                  hintText: 'Tìm theo tên sách hoặc tác giả...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Xóa tìm kiếm',
                          onPressed: () {
                            _searchCtrl.clear();
                            widget.controller.setSearchQuery('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                  filled: true,
                  fillColor: palette.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: palette.border),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: books.isEmpty
                    ? Center(
                        child: Text(
                          'Không tìm thấy sách phù hợp.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: palette.primary),
                        ),
                      )
                    : widget.spec.isCompact
                    ? ListView.separated(
                        key: const PageStorageKey<String>('library_list'),
                        itemCount: books.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final book = books[index];
                          return _BookListTile(
                            book: book,
                            palette: palette,
                            onTap: () => widget.onOpenBook(book),
                            onDelete: () => _confirmDeleteBook(book),
                          );
                        },
                      )
                    : LayoutBuilder(
                        builder: (context, gridConstraints) {
                          const spacing = 12.0;
                          final cardWidth =
                              (gridConstraints.maxWidth -
                                  (cols - 1) * spacing) /
                              cols;
                          final coverWidth = (cardWidth - 24).clamp(
                            40.0,
                            double.infinity,
                          );
                          final coverHeight = coverWidth * 1.5;
                          final textScale = MediaQuery.textScalerOf(context)
                              .scale(1.0)
                              .clamp(1.0, 2.2);
                          final footerHeight = 132.0 * textScale;

                          return GridView.builder(
                            key: const PageStorageKey<String>('library_grid'),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: spacing,
                                  mainAxisSpacing: spacing,
                                  mainAxisExtent: coverHeight + footerHeight,
                                ),
                            itemCount: books.length,
                            itemBuilder: (context, index) {
                              final book = books[index];
                              return _BookCard(
                                book: book,
                                palette: palette,
                                onTap: () => widget.onOpenBook(book),
                                onDelete: () => _confirmDeleteBook(book),
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BookCoverBox extends StatelessWidget {
  const _BookCoverBox({required this.book, this.compactBadge = false});

  final Audiobook book;
  final bool compactBadge;

  @override
  Widget build(BuildContext context) {
    final hasCoverFile =
        book.coverImagePath != null && File(book.coverImagePath!).existsSync();

    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: book.coverColor,
        borderRadius: BorderRadius.circular(compactBadge ? 8 : 10),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasCoverFile)
            Image.file(File(book.coverImagePath!), fit: BoxFit.cover),
          Padding(
            padding: EdgeInsets.all(compactBadge ? 6 : 8),
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: compactBadge ? 6 : 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      book.language,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compactBadge ? 10 : 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (!hasCoverFile)
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Icon(
                      Icons.headphones_rounded,
                      color: Colors.white,
                      size: compactBadge ? 18 : 22,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookListTile extends StatelessWidget {
  const _BookListTile({
    required this.book,
    required this.palette,
    required this.onTap,
    required this.onDelete,
  });

  final Audiobook book;
  final OnasPalette palette;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final pct = (book.progress * 100).round();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Semantics(
            button: true,
            label:
                '${book.title}, tác giả ${book.author}, đã nghe $pct phần trăm',
            child: InkWell(
              onTap: onTap,
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 64,
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: _BookCoverBox(book: book, compactBadge: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 40),
                              child: Text(
                                book.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              book.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: palette.primary),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      value: book.progress.clamp(0.0, 1.0),
                                      minHeight: 5,
                                      backgroundColor: palette.border,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        palette.accent,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '$pct%',
                                  style: OnasTheme.tabular(
                                    Theme.of(context).textTheme.labelSmall ??
                                        const TextStyle(fontSize: 11),
                                  ).copyWith(color: palette.primary),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: IconButton(
              onPressed: onDelete,
              tooltip: 'Xóa sách ${book.title}',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 20,
                color: palette.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.palette,
    required this.onTap,
    required this.onDelete,
  });

  final Audiobook book;
  final OnasPalette palette;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final pct = (book.progress * 100).round();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Semantics(
            button: true,
            label:
                '${book.title}, tác giả ${book.author}, đã nghe $pct phần trăm',
            child: InkWell(
              onTap: onTap,
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: 2 / 3,
                        child: _BookCoverBox(book: book),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        book.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: palette.primary),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: book.progress.clamp(0.0, 1.0),
                          minHeight: 5,
                          backgroundColor: palette.border,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            palette.accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$pct%',
                        style: OnasTheme.tabular(
                          Theme.of(context).textTheme.labelSmall ??
                              const TextStyle(fontSize: 11),
                        ).copyWith(color: palette.primary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              onPressed: onDelete,
              tooltip: 'Xóa sách ${book.title}',
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.55),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}

/// E.reader book-index stepper: active two-digit index plus up to two ghost
/// following indices and accessible previous/next controls.
class _EreaderIndexStepper extends StatelessWidget {
  const _EreaderIndexStepper({
    required this.bookCount,
    required this.selectedIndex,
    required this.palette,
    required this.fontFamily,
    required this.compact,
    required this.onPrevious,
    required this.onNext,
  });

  final int bookCount;
  final int selectedIndex;
  final OnasPalette palette;
  final ReaderFontFamily fontFamily;
  final bool compact;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  String _twoDigits(int zeroBasedIndex) =>
      (zeroBasedIndex + 1).toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final total = bookCount <= 0 ? 1 : bookCount;
    final safeIndex = selectedIndex.clamp(0, total - 1);
    final activeNumber = _twoDigits(safeIndex);
    final ghostIndices = <int>[
      for (var offset = 1; offset <= 2 && offset < total; offset++)
        (safeIndex + offset) % total,
    ];

    final captionStyle = OnasFontResolver.ui(
      fontFamily,
      base: TextStyle(
        color: palette.primary,
        fontSize: compact ? 8 : 9.5,
        fontWeight: FontWeight.w600,
        letterSpacing: compact ? 0.4 : 0.7,
        height: 1.2,
      ),
    );
    final activeStyle = OnasTheme.tabular(
      OnasFontResolver.display(
        fontFamily,
        base: TextStyle(
          color: palette.foreground,
          fontSize: compact ? 44 : 54,
          fontWeight: FontWeight.w300,
          height: 0.95,
        ),
      ),
    );
    final ghostStyle = OnasTheme.tabular(
      OnasFontResolver.display(
        fontFamily,
        base: TextStyle(
          color: palette.primary,
          fontSize: compact ? 20 : 28,
          fontWeight: FontWeight.w300,
          height: 1.0,
        ),
      ),
    );

    Widget actionButton({
      required Key key,
      required String label,
      required IconData icon,
      required VoidCallback onPressed,
    }) {
      return Semantics(
        button: true,
        enabled: true,
        label: label,
        child: IconButton(
          key: key,
          tooltip: label,
          onPressed: onPressed,
          color: palette.foreground,
          icon: Icon(icon),
        ),
      );
    }

    final activeColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sách số', style: captionStyle),
        const SizedBox(height: 2),
        Text(
          activeNumber,
          key: const Key('ereaderBookIndexActive'),
          style: activeStyle,
          semanticsLabel: 'Sách số ${safeIndex + 1} trên $total',
        ),
      ],
    );

    final arrows = [
      actionButton(
        key: const Key('ereaderPrevBookBtn'),
        label: 'Sách trước',
        icon: Icons.arrow_back_rounded,
        onPressed: onPrevious,
      ),
      actionButton(
        key: const Key('ereaderNextBookBtn'),
        label: 'Sách tiếp',
        icon: Icons.arrow_forward_rounded,
        onPressed: onNext,
      ),
    ];

    final ghosts = ghostIndices.isEmpty
        ? const SizedBox.shrink()
        : ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < ghostIndices.length; i++) ...[
                  if (i > 0) SizedBox(width: compact ? 10 : 16),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Sách số', style: captionStyle),
                      const SizedBox(height: 2),
                      Text(
                        _twoDigits(ghostIndices[i]),
                        key: Key('ereaderBookIndexGhost$i'),
                        style: ghostStyle,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );

    if (ghostIndices.isEmpty) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [activeColumn, const Spacer(), ...arrows],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Leave headroom for letter-spacing and text scaling before placing
        // the active index, ghost indices, and arrows on one line.
        final inline = constraints.maxWidth >= (compact ? 320 : 380);
        if (inline) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              activeColumn,
              const Spacer(),
              ghosts,
              SizedBox(width: compact ? 4 : 8),
              ...arrows,
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [activeColumn, const Spacer(), ...arrows],
            ),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerRight, child: ghosts),
          ],
        );
      },
    );
  }
}
