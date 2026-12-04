import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../utils/vietnamese_nfc.dart';
import 'speech_text_conditioner.dart';
import 'utterance_packer.dart';

/// User-facing exception thrown when an `.epub` archive is malformed or DRM-protected.
class EpubParseException implements Exception {
  const EpubParseException(this.message);
  final String message;

  @override
  String toString() => 'EpubParseException: $message';
}

class ParsedParagraph {
  const ParsedParagraph({required this.orderIndex, required this.kind});

  final int orderIndex;
  final String kind; // 'heading' | 'body' | 'sceneBreak'
}

class ParsedSentence {
  const ParsedSentence({
    required this.orderIndex,
    required this.paragraphOrder,
    required this.displayText,
    required this.durationSeconds,
  });

  final int orderIndex;
  final int paragraphOrder;
  final String displayText;
  final int durationSeconds;
}

class ParsedChapter {
  const ParsedChapter({
    required this.orderIndex,
    required this.title,
    required this.paragraphs,
    required this.sentences,
    required this.utterances,
    required this.totalDurationSeconds,
  });

  final int orderIndex;
  final String title;
  final List<ParsedParagraph> paragraphs;
  final List<ParsedSentence> sentences;
  final List<PackedUtterance> utterances;
  final int totalDurationSeconds;
}

class ParsedEpub {
  const ParsedEpub({
    required this.title,
    required this.author,
    required this.language,
    required this.chapters,
    this.coverBytes,
    this.coverExtension,
  });

  final String title;
  final String author;
  final String language;
  final Uint8List? coverBytes;
  final String? coverExtension;
  final List<ParsedChapter> chapters;
}

/// Pure-Dart EPUB parser executing inside `Isolate.run` so large books never
/// block the Flutter UI thread.
class EpubIsolateParser {
  const EpubIsolateParser._();

  static final Set<String> _abbreviations = {
    'tp.',
    'ths.',
    'ts.',
    'pgs.',
    'gs.',
    'mr.',
    'mrs.',
    'ms.',
    'dr.',
    'prof.',
    'st.',
    'vd.',
    'v.v.',
  };

  /// Reads [filePath] and parses the EPUB inside a background [Isolate].
  static Future<ParsedEpub> parseFile(
    String filePath, {
    UtterancePackingConfig packingConfig = const UtterancePackingConfig(),
  }) async {
    return Isolate.run(() async {
      final bytes = await File(filePath).readAsBytes();
      final fallbackTitle = p.basenameWithoutExtension(filePath);
      return parseBytesSync(
        bytes,
        packingConfig: packingConfig,
        fallbackTitle: fallbackTitle,
      );
    });
  }

  /// Parses raw EPUB [bytes] inside a background [Isolate].
  static Future<ParsedEpub> parseBytes(
    Uint8List bytes, {
    UtterancePackingConfig packingConfig = const UtterancePackingConfig(),
    String fallbackTitle = 'Sách EPUB',
  }) {
    return Isolate.run(
      () => parseBytesSync(
        bytes,
        packingConfig: packingConfig,
        fallbackTitle: fallbackTitle,
      ),
    );
  }

  /// Synchronous parser core (safe to call directly inside tests or isolates).
  static ParsedEpub parseBytesSync(
    Uint8List bytes, {
    UtterancePackingConfig packingConfig = const UtterancePackingConfig(),
    String fallbackTitle = 'Sách EPUB',
  }) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const EpubParseException(
        'Tệp không phải định dạng EPUB/ZIP hợp lệ.',
      );
    }

    final fileMap = <String, ArchiveFile>{};
    for (final file in archive) {
      if (file.isFile) {
        fileMap[_normalizeZipPath(file.name)] = file;
      }
    }

    if (fileMap.containsKey('meta-inf/encryption.xml')) {
      final encContent = utf8.decode(
        fileMap['meta-inf/encryption.xml']!.content as List<int>,
        allowMalformed: true,
      );
      if (encContent.contains('EncryptedData') ||
          encContent.contains('CipherData')) {
        throw const EpubParseException(
          'Sách EPUB được bảo vệ DRM, không hỗ trợ giải mã.',
        );
      }
    }

    final containerFile = fileMap['meta-inf/container.xml'];
    if (containerFile == null) {
      throw const EpubParseException(
        'Thiếu META-INF/container.xml trong tệp EPUB.',
      );
    }

    final opfPath = _extractOpfPath(
      utf8.decode(containerFile.content as List<int>, allowMalformed: true),
    );
    final opfFile = fileMap[opfPath.toLowerCase()];
    if (opfFile == null) {
      throw EpubParseException('Không tìm thấy tệp OPF tại "$opfPath".');
    }

    final opfDir = p.posix.dirname(opfPath);
    final opfDoc = XmlDocument.parse(
      utf8.decode(opfFile.content as List<int>, allowMalformed: true),
    );

    final title =
        _firstElementText(opfDoc, 'title') ??
        (fallbackTitle.isEmpty ? 'Sách EPUB' : fallbackTitle);
    final author = _firstElementText(opfDoc, 'creator') ?? 'Khuyết danh';
    final rawLang = (_firstElementText(opfDoc, 'language') ?? 'vi')
        .toUpperCase();
    final language = rawLang.startsWith('EN') ? 'EN' : 'VI';

    final manifest = <String, ({String href, String mediaType, String props})>{};
    for (final item in opfDoc.findAllElements('*').where(
          (e) => e.name.local == 'item',
        )) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id != null && href != null) {
        manifest[id] = (
          href: href,
          mediaType: item.getAttribute('media-type') ?? '',
          props: item.getAttribute('properties') ?? '',
        );
      }
    }

    // Resolve optional cover image.
    Uint8List? coverBytes;
    String? coverExt;
    final coverMetaId = opfDoc
        .findAllElements('*')
        .where(
          (e) => e.name.local == 'meta' && e.getAttribute('name') == 'cover',
        )
        .map((e) => e.getAttribute('content'))
        .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);

    String? coverHref = coverMetaId != null ? manifest[coverMetaId]?.href : null;
    coverHref ??= manifest.values
        .where((m) => m.props.split(' ').contains('cover-image'))
        .map((m) => m.href)
        .firstOrNull;

    if (coverHref != null) {
      final resolved = _resolveRelativeZipPath(opfDir, coverHref);
      final coverFile = fileMap[resolved];
      if (coverFile != null) {
        coverBytes = Uint8List.fromList(coverFile.content as List<int>);
        coverExt = p.posix.extension(resolved);
      }
    }

    // Walk ordered spine items.
    final spineRefs = opfDoc
        .findAllElements('*')
        .where((e) => e.name.local == 'itemref')
        .map((e) => e.getAttribute('idref'))
        .whereType<String>()
        .toList();

    final chapters = <ParsedChapter>[];
    for (final idref in spineRefs) {
      final item = manifest[idref];
      if (item == null) continue;
      if (!item.mediaType.contains('html') && !item.mediaType.contains('xml')) {
        continue;
      }
      final resolved = _resolveRelativeZipPath(opfDir, item.href);
      final chapterFile = fileMap[resolved];
      if (chapterFile == null) continue;

      final xhtml = utf8.decode(
        chapterFile.content as List<int>,
        allowMalformed: true,
      );
      final parsed = _parseChapterHtml(
        xhtml,
        chapterIndex: chapters.length,
        packingConfig: packingConfig,
      );
      if (parsed != null) {
        chapters.add(parsed);
      }
    }

    if (chapters.isEmpty) {
      throw const EpubParseException(
        'Không tìm thấy nội dung chương đọc được trong tệp EPUB.',
      );
    }

    final cleanedChapters = _stripRepeatedChapterBoilerplate(
      chapters,
      packingConfig: packingConfig,
    );

    return ParsedEpub(
      title: title,
      author: author,
      language: language,
      coverBytes: coverBytes,
      coverExtension: coverExt,
      chapters: cleanedChapters,
    );
  }

  static ParsedChapter? _parseChapterHtml(
    String xhtml, {
    required int chapterIndex,
    required UtterancePackingConfig packingConfig,
  }) {
    final doc = html_parser.parse(xhtml);
    final body = doc.body;
    if (body == null) return null;

    // Strip non-content / footnote / promotional footerlink tags before walking.
    // Keep .signature and <footer> intact at DOM level so literary letter
    // signatures or valid endnotes are not blindly deleted.
    for (final el in body.querySelectorAll(
      'script, style, sup, rt, rp, .footerlink, .watermark',
    )) {
      el.remove();
    }

    final blocks = <({String kind, String text})>[];
    void walk(dom.Element node) {
      final tag = node.localName?.toLowerCase();
      if (tag == 'hr') {
        blocks.add((kind: 'sceneBreak', text: '* * *'));
        return;
      }
      if (tag != null &&
          (tag == 'h1' ||
              tag == 'h2' ||
              tag == 'h3' ||
              tag == 'h4' ||
              tag == 'h5' ||
              tag == 'h6' ||
              tag == 'p' ||
              tag == 'blockquote' ||
              tag == 'li')) {
        // Avoid double-walking nested block elements inside blockquote/li.
        final hasNestedBlock = node.children.any((c) {
          final ct = c.localName?.toLowerCase();
          return ct == 'p' || ct == 'li' || ct == 'blockquote' || ct == 'hr';
        });
        if (!hasNestedBlock) {
          final text = _extractBlockText(node);
          if (text.isNotEmpty) {
            final kind = tag.startsWith('h') ? 'heading' : 'body';
            blocks.add((kind: kind, text: text));
          }
          return;
        }
      }
      for (final child in node.children) {
        walk(child);
      }
    }

    walk(body);

    // Fallback for flat <div>/<br> chapters without <p> tags.
    if (blocks.isEmpty) {
      final raw = body.text.trim();
      if (raw.isNotEmpty) {
        for (final line in raw.split(RegExp(r'\r?\n+'))) {
          final t = line.trim();
          if (t.isNotEmpty) {
            blocks.add((kind: 'body', text: t));
          }
        }
      }
    }

    if (blocks.isEmpty) return null;

    String? chapterTitle;
    final paragraphs = <ParsedParagraph>[];
    final sentences = <ParsedSentence>[];
    final packInputs = <PackableSentenceInput>[];

    var sentenceOrder = 0;
    for (var pIdx = 0; pIdx < blocks.length; pIdx++) {
      final block = blocks[pIdx];
      if (block.kind == 'heading' && chapterTitle == null) {
        chapterTitle = block.text;
      }

      final paraId = 'p-$pIdx';
      paragraphs.add(ParsedParagraph(orderIndex: pIdx, kind: block.kind));

      final split = block.kind == 'sceneBreak'
          ? [block.text]
          : splitIntoSentences(block.text);

      for (final rawSentence in split) {
        final cond = SpeechTextConditioner.condition(
          normalizeVietnameseNfc(rawSentence),
          isHeading: block.kind == 'heading',
        );
        if (cond.displayText.isEmpty) continue;

        final dur = cond.isSpeakable
            ? (cond.estimatedSyllables / 2.8).ceil().clamp(2, 60)
            : 1;

        sentences.add(
          ParsedSentence(
            orderIndex: sentenceOrder,
            paragraphOrder: pIdx,
            displayText: cond.displayText,
            durationSeconds: dur,
          ),
        );
        packInputs.add(
          PackableSentenceInput(
            orderIndex: sentenceOrder,
            paragraphId: paraId,
            paragraphKind: block.kind,
            displayText: cond.displayText,
          ),
        );
        sentenceOrder++;
      }
    }

    if (sentences.isEmpty) return null;

    final utterances = UtterancePacker.pack(packInputs, config: packingConfig);
    final totalDur = sentences.fold(0, (sum, s) => sum + s.durationSeconds);

    return ParsedChapter(
      orderIndex: chapterIndex,
      title: chapterTitle ?? 'Chương ${chapterIndex + 1}',
      paragraphs: paragraphs,
      sentences: sentences,
      utterances: utterances,
      totalDurationSeconds: totalDur,
    );
  }

  /// Splits [paragraphText] into display sentences without breaking decimals
  /// (`68.5`, `1.2`) or common abbreviations (`TP.`, `Mr.`, `Dr.`).
  static List<String> splitIntoSentences(String paragraphText) {
    final clean = paragraphText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return const [];

    final out = <String>[];
    var start = 0;

    for (var i = 0; i < clean.length; i++) {
      final ch = clean[i];
      if (ch != '.' && ch != '!' && ch != '?' && ch != '…') continue;

      // Keep consecutive terminators together ("?!", "...", "!!").
      while (i + 1 < clean.length &&
          (clean[i + 1] == '.' ||
              clean[i + 1] == '!' ||
              clean[i + 1] == '?' ||
              clean[i + 1] == '…')) {
        i++;
      }

      // Skip decimal numbers like 1.5 or 2026.12.
      if (ch == '.' &&
          i > 0 &&
          i + 1 < clean.length &&
          _isDigit(clean[i - 1]) &&
          _isDigit(clean[i + 1])) {
        continue;
      }

      // Skip common abbreviations ("TP. Hồ Chí Minh", "Dr. Martin").
      if (ch == '.') {
        final tokenStart = clean.lastIndexOf(' ', i) + 1;
        final token = clean.substring(tokenStart, i + 1).toLowerCase();
        if (_abbreviations.contains(token)) continue;
      }

      // Consume optional closing quote/bracket after terminator.
      var end = i + 1;
      if (end < clean.length &&
          (clean[end] == '"' || clean[end] == '”' || clean[end] == ')')) {
        end++;
        i++;
      }

      // Only split if at end of string or followed by whitespace.
      if (end == clean.length || clean[end] == ' ') {
        final piece = clean.substring(start, end).trim();
        if (piece.isNotEmpty) out.add(piece);
        start = end;
        while (start < clean.length && clean[start] == ' ') {
          start++;
        }
      }
    }

    if (start < clean.length) {
      final tail = clean.substring(start).trim();
      if (tail.isNotEmpty) out.add(tail);
    }

    return out;
  }

  static bool _isDigit(String ch) =>
      ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57;

  static String _extractBlockText(dom.Element el) {
    final buf = StringBuffer();
    void visit(dom.Node node) {
      if (node is dom.Text) {
        buf.write(node.text);
      } else if (node is dom.Element) {
        if (node.localName?.toLowerCase() == 'br') {
          buf.write('\n');
        } else {
          node.nodes.forEach(visit);
        }
      }
    }

    visit(el);
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _extractOpfPath(String containerXml) {
    final doc = XmlDocument.parse(containerXml);
    final rootfile = doc
        .findAllElements('*')
        .where((e) => e.name.local == 'rootfile')
        .firstOrNull;
    final fullPath = rootfile?.getAttribute('full-path');
    if (fullPath == null || fullPath.trim().isEmpty) {
      throw const EpubParseException(
        'container.xml không khai báo đường dẫn OPF.',
      );
    }
    return fullPath.trim();
  }

  static String? _firstElementText(XmlDocument doc, String localName) {
    final el = doc
        .findAllElements('*')
        .where((e) => e.name.local == localName)
        .firstOrNull;
    final text = el?.innerText.trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  static String _normalizeZipPath(String raw) =>
      p.posix.normalize(raw.replaceAll('\\', '/')).toLowerCase();

  /// Removes recurring site watermarks/credits appearing near the start or end
  /// of most chapters (e.g. `DTV-EBOOK`, `Đọc thêm truyện hay tại: ...`).
  static List<ParsedChapter> _stripRepeatedChapterBoilerplate(
    List<ParsedChapter> chapters, {
    required UtterancePackingConfig packingConfig,
  }) {
    if (chapters.length < 3) return chapters;

    final freq = <String, int>{};
    for (final ch in chapters) {
      final nonHeading = ch.paragraphs
          .where((p) => p.kind != 'heading')
          .map((p) => p.orderIndex)
          .toList();
      if (nonHeading.isEmpty) continue;

      final candidateParaOrders = <int>{
        ...nonHeading.take(2),
        ...nonHeading.skip(nonHeading.length > 2 ? nonHeading.length - 2 : 0),
      };

      final seenInChapter = <String>{};
      for (final pOrder in candidateParaOrders) {
        final text = ch.sentences
            .where((s) => s.paragraphOrder == pOrder)
            .map((s) => s.displayText)
            .join(' ')
            .trim()
            .toLowerCase();
        if (text.isNotEmpty && text.length <= 160 && seenInChapter.add(text)) {
          freq[text] = (freq[text] ?? 0) + 1;
        }
      }
    }

    final minThreshold = (chapters.length * 0.6).ceil().clamp(
      3,
      chapters.length,
    );
    final highFreqThreshold = (chapters.length * 0.8).ceil().clamp(
      4,
      chapters.length,
    );
    final promoHint = RegExp(
      r'(https?:\/\/|\.(com|vn|net|org)\b|ebook|đọc thêm|nguồn:|convert|tải truyện|chia sẻ bởi)',
      caseSensitive: false,
    );

    final boilerplate = freq.entries
        .where((e) {
          if (e.value < minThreshold) return false;
          if (promoHint.hasMatch(e.key)) return true;
          return chapters.length >= 4 &&
              e.value >= highFreqThreshold &&
              e.key.length <= 60;
        })
        .map((e) => e.key)
        .toSet();

    if (boilerplate.isEmpty) return chapters;

    return chapters
        .map((ch) {
          final removedParagraphs = <int>{};
          for (final para in ch.paragraphs) {
            if (para.kind == 'heading') continue;
            final text = ch.sentences
                .where((s) => s.paragraphOrder == para.orderIndex)
                .map((s) => s.displayText)
                .join(' ')
                .trim()
                .toLowerCase();
            if (boilerplate.contains(text)) {
              removedParagraphs.add(para.orderIndex);
            }
          }
          if (removedParagraphs.isEmpty) return ch;

          final keptSentences = ch.sentences
              .where((s) => !removedParagraphs.contains(s.paragraphOrder))
              .toList();
          if (keptSentences.isEmpty) return ch;

          final keptParas = ch.paragraphs
              .where((p) => !removedParagraphs.contains(p.orderIndex))
              .toList();

          final paraOrderRemap = <int, int>{};
          final newParagraphs = <ParsedParagraph>[];
          for (var i = 0; i < keptParas.length; i++) {
            paraOrderRemap[keptParas[i].orderIndex] = i;
            newParagraphs.add(
              ParsedParagraph(orderIndex: i, kind: keptParas[i].kind),
            );
          }

          final kindByNewPara = {
            for (final p in newParagraphs) p.orderIndex: p.kind,
          };
          final newSentences = <ParsedSentence>[];
          final packInputs = <PackableSentenceInput>[];
          for (var i = 0; i < keptSentences.length; i++) {
            final s = keptSentences[i];
            final newParaOrder = paraOrderRemap[s.paragraphOrder] ?? 0;
            newSentences.add(
              ParsedSentence(
                orderIndex: i,
                paragraphOrder: newParaOrder,
                displayText: s.displayText,
                durationSeconds: s.durationSeconds,
              ),
            );
            packInputs.add(
              PackableSentenceInput(
                orderIndex: i,
                paragraphId: 'p-$newParaOrder',
                paragraphKind: kindByNewPara[newParaOrder] ?? 'body',
                displayText: s.displayText,
              ),
            );
          }

          final newUtterances = UtterancePacker.pack(
            packInputs,
            config: packingConfig,
          );
          final totalDur = newSentences.fold(
            0,
            (sum, s) => sum + s.durationSeconds,
          );

          return ParsedChapter(
            orderIndex: ch.orderIndex,
            title: ch.title,
            paragraphs: newParagraphs,
            sentences: newSentences,
            utterances: newUtterances,
            totalDurationSeconds: totalDur,
          );
        })
        .toList(growable: false);
  }

  static String _resolveRelativeZipPath(String baseDir, String href) {
    final decoded = Uri.decodeComponent(href.split('#').first);
    final joined = (baseDir == '.' || baseDir.isEmpty)
        ? decoded
        : p.posix.join(baseDir, decoded);
    return _normalizeZipPath(joined);
  }
}
