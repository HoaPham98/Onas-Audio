import 'package:flutter/material.dart';

import '../controllers/library_controller.dart';
import '../layout/onas_adaptive_layout.dart';
import '../models/audiobook_models.dart';
import '../theme/onas_theme.dart';

/// Responsive Library screen with adaptive grid columns, search, progress,
/// and an EPUB import trigger.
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

  Future<void> _showImportDialog() async {
    final titleCtrl = TextEditingController();
    final authorCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nhập sách EPUB'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Tên sách',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: authorCtrl,
              decoration: const InputDecoration(
                labelText: 'Tác giả',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Thêm vào thư viện'),
          ),
        ],
      ),
    );

    if (confirmed == true && titleCtrl.text.trim().isNotEmpty) {
      final book = widget.controller.importSampleEpub(
        title: titleCtrl.text.trim(),
        author: authorCtrl.text.trim().isEmpty
            ? 'Khuyết danh'
            : authorCtrl.text.trim(),
      );
      widget.onOpenBook(book);
    }
    titleCtrl.dispose();
    authorCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final cols = _columnCountForWidth(widget.spec.width);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final books = widget.controller.filteredBooks;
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
                  Text(
                    'Thư viện sách nói',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _showImportDialog,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Nhập EPUB'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _searchCtrl,
                onChanged: widget.controller.setSearchQuery,
                decoration: InputDecoration(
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
                    : GridView.builder(
                        key: const PageStorageKey<String>('library_grid'),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent:
                              228 *
                              MediaQuery.textScalerOf(
                                context,
                              ).scale(1.0).clamp(1.0, 1.6),
                        ),
                        itemCount: books.length,
                        itemBuilder: (context, index) {
                          final book = books[index];
                          return _BookCard(
                            book: book,
                            palette: palette,
                            onTap: () => widget.onOpenBook(book),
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

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.palette,
    required this.onTap,
  });

  final Audiobook book;
  final OnasPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pct = (book.progress * 100).round();
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '${book.title}, tác giả ${book.author}, đã nghe $pct phần trăm',
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: book.coverColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.topLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              book.language,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const Align(
                          alignment: Alignment.bottomLeft,
                          child: Icon(
                            Icons.headphones_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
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
                    valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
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
    );
  }
}
