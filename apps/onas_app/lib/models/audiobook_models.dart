import 'package:flutter/material.dart';

/// A single sentence within a [Chapter], used for synced TTS highlight.
@immutable
class Sentence {
  const Sentence({
    required this.id,
    required this.text,
    this.durationSeconds = 6,
    this.paragraphId,
    this.paragraphKind = 'body',
  });

  final String id;
  final String text;
  final int durationSeconds;
  final String? paragraphId;
  final String paragraphKind;
}

/// A chapter belonging to an [Audiobook].
@immutable
class Chapter {
  const Chapter({
    required this.id,
    required this.title,
    required this.sentences,
    this.cachedDurationSeconds,
  });

  final String id;
  final String title;
  final List<Sentence> sentences;
  final int? cachedDurationSeconds;

  int get totalDurationSeconds => sentences.isNotEmpty
      ? sentences.fold(0, (sum, s) => sum + s.durationSeconds)
      : (cachedDurationSeconds ?? 0);

  Chapter copyWith({List<Sentence>? sentences}) {
    return Chapter(
      id: id,
      title: title,
      sentences: sentences ?? this.sentences,
      cachedDurationSeconds: cachedDurationSeconds,
    );
  }
}

/// Local audiobook/EPUB entry displayed in Library and Reader.
@immutable
class Audiobook {
  const Audiobook({
    required this.id,
    required this.title,
    required this.author,
    required this.language,
    required this.coverColor,
    required this.chapters,
    this.coverImagePath,
    this.currentChapterIndex = 0,
    this.currentSentenceIndex = 0,
    this.progress = 0.0,
  });

  final String id;
  final String author;
  final String title;
  final String language;
  final Color coverColor;
  final String? coverImagePath;
  final List<Chapter> chapters;
  final int currentChapterIndex;
  final int currentSentenceIndex;
  final double progress;

  int get totalDurationSeconds =>
      chapters.fold(0, (sum, c) => sum + c.totalDurationSeconds);

  Audiobook copyWith({
    List<Chapter>? chapters,
    int? currentChapterIndex,
    int? currentSentenceIndex,
    double? progress,
  }) {
    return Audiobook(
      id: id,
      title: title,
      author: author,
      language: language,
      coverColor: coverColor,
      coverImagePath: coverImagePath,
      chapters: chapters ?? this.chapters,
      currentChapterIndex: currentChapterIndex ?? this.currentChapterIndex,
      currentSentenceIndex: currentSentenceIndex ?? this.currentSentenceIndex,
      progress: progress ?? this.progress,
    );
  }
}

/// Sample offline Vietnamese/English library data until Drift + EPUB Isolate lands.
List<Audiobook> buildSampleLibrary() {
  return const [
    Audiobook(
      id: 'de-men',
      title: 'Dế Mèn Phiêu Lưu Ký',
      author: 'Tô Hoài',
      language: 'VI',
      coverColor: Color(0xFFB45309),
      progress: 0.34,
      chapters: [
        Chapter(
          id: 'dm-1',
          title: 'Chương 1: Tôi sống độc lập từ thuở bé',
          sentences: [
            Sentence(
              id: 'dm-1-1',
              text:
                  'Tôi sống độc lập từ thuở bé. Ấy là tục lệ lâu đời trong họ nhà dế chúng tôi.',
              durationSeconds: 7,
            ),
            Sentence(
              id: 'dm-1-2',
              text:
                  'Vả lại, mẹ tôi thường bảo chúng tôi rằng: phải như thế để các con biết kiếm ăn một mình cho quen đi.',
              durationSeconds: 8,
            ),
            Sentence(
              id: 'dm-1-3',
              text:
                  'Bởi vậy, lứa sinh nào cũng vậy, đẻ xong là bố mẹ thu xếp cho con cái ra ở riêng.',
              durationSeconds: 7,
            ),
          ],
        ),
        Chapter(
          id: 'dm-2',
          title: 'Chương 2: Cuộc phiêu lưu đầu tiên',
          sentences: [
            Sentence(
              id: 'dm-2-1',
              text:
                  'Nắng sớm trải vàng trên bãi cỏ ven đê, gió thổi rì rào qua từng khóm lau.',
              durationSeconds: 6,
            ),
            Sentence(
              id: 'dm-2-2',
              text:
                  'Tôi cất bước lên đường với đôi càng bóng mượt và lòng háo hức khám phá thế giới rộng lớn.',
              durationSeconds: 8,
            ),
          ],
        ),
      ],
    ),
    Audiobook(
      id: 'so-do',
      title: 'Số Đỏ',
      author: 'Vũ Trọng Phụng',
      language: 'VI',
      coverColor: Color(0xFF92400E),
      progress: 0.62,
      chapters: [
        Chapter(
          id: 'sd-1',
          title: 'Chương 1: Xuân Tóc Đỏ xuất hiện',
          sentences: [
            Sentence(
              id: 'sd-1-1',
              text:
                  'Sáng hôm ấy tại sân quần vợt, tiếng reo hò vang lên không ngớt giữa cái nắng đầu hè.',
              durationSeconds: 7,
            ),
            Sentence(
              id: 'sd-1-2',
              text:
                  'Xuân Tóc Đỏ đứng tựa hàng rào, ánh mắt lanh lợi quan sát từng đường bóng qua lại.',
              durationSeconds: 7,
            ),
          ],
        ),
      ],
    ),
    Audiobook(
      id: 'clean-arch',
      title: 'Clean Architecture',
      author: 'Robert C. Martin',
      language: 'EN',
      coverColor: Color(0xFF1E3A8A),
      progress: 0.18,
      chapters: [
        Chapter(
          id: 'ca-1',
          title: 'Chapter 1: What Is Design and Architecture?',
          sentences: [
            Sentence(
              id: 'ca-1-1',
              text:
                  'The goal of software architecture is to minimize the human resources required to build and maintain the required system.',
              durationSeconds: 8,
            ),
            Sentence(
              id: 'ca-1-2',
              text:
                  'A good architecture keeps options open as long as possible without sacrificing clarity.',
              durationSeconds: 7,
            ),
          ],
        ),
      ],
    ),
    Audiobook(
      id: 'truyen-kieu',
      title: 'Truyện Kiều (Chú giải)',
      author: 'Nguyễn Du',
      language: 'VI',
      coverColor: Color(0xFF065F46),
      progress: 0.05,
      chapters: [
        Chapter(
          id: 'tk-1',
          title: 'Mở đầu: Trăm năm trong cõi người ta',
          sentences: [
            Sentence(
              id: 'tk-1-1',
              text:
                  'Trăm năm trong cõi người ta, chữ tài chữ mệnh khéo là ghét nhau.',
              durationSeconds: 6,
            ),
            Sentence(
              id: 'tk-1-2',
              text:
                  'Trải qua một cuộc bể dâu, những điều trông thấy mà đau đớn lòng.',
              durationSeconds: 6,
            ),
          ],
        ),
      ],
    ),
  ];
}
