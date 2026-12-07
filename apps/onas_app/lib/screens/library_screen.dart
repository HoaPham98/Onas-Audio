import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../controllers/library_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';

/// Responsive Library screen with adaptive grid columns, search, progress,
/// `.epub` file import, and book deletion.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.controller,
    required this.spec,
    required this.onOpenBook,
  });

  final LibraryController controller;
  final OnasAdaptiveSpec spec;
  final ValueChanged<Audiobook> onOpenBook;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final TextEditingController _searchCtrl;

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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final cols = _columnCountForWidth(widget.spec.width);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final books = widget.controller.filteredBooks;
        final isImporting = widget.controller.isImporting;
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
                              (gridConstraints.maxWidth - (cols - 1) * spacing) /
                              cols;
                          final coverWidth = (cardWidth - 24).clamp(
                            40.0,
                            double.infinity,
                          );
                          final coverHeight = coverWidth * 1.5;
                          final textScale = MediaQuery.textScalerOf(
                            context,
                          ).scale(1.0).clamp(1.0, 2.2);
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
        book.coverImagePath != null &&
        File(book.coverImagePath!).existsSync();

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
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      book.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.primary),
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
