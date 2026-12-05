import 'dart:convert';

import 'speech_text_conditioner.dart';

/// Configurable thresholds controlling how parsed sentences are grouped or split
/// into TTS-safe utterances for `VieNeu-TTS v3 Turbo`.
class UtterancePackingConfig {
  const UtterancePackingConfig({
    this.minSyllables = 10,
    this.minChars = 40,
    this.maxClauseChars = 220,
    this.pauseMs = 500,
    this.sceneBreakPauseMs = 800,
  });

  final int minSyllables;
  final int minChars;
  final int maxClauseChars;
  final int pauseMs;
  final int sceneBreakPauseMs;

  /// Canonical signature used to detect stale cached `tts_utterances` rows.
  String get signature =>
      's$minSyllables-c$minChars-m$maxClauseChars-p$pauseMs-b$sceneBreakPauseMs-v3';

  Map<String, dynamic> toJson() => {
    'minSyllables': minSyllables,
    'minChars': minChars,
    'maxClauseChars': maxClauseChars,
    'pauseMs': pauseMs,
    'sceneBreakPauseMs': sceneBreakPauseMs,
  };

  factory UtterancePackingConfig.fromJson(Map<String, dynamic> json) {
    return UtterancePackingConfig(
      minSyllables: (json['minSyllables'] as num?)?.toInt() ?? 10,
      minChars: (json['minChars'] as num?)?.toInt() ?? 40,
      maxClauseChars: (json['maxClauseChars'] as num?)?.toInt() ?? 220,
      pauseMs: (json['pauseMs'] as num?)?.toInt() ?? 500,
      sceneBreakPauseMs: (json['sceneBreakPauseMs'] as num?)?.toInt() ?? 800,
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory UtterancePackingConfig.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return UtterancePackingConfig.fromJson(decoded);
    }
    return const UtterancePackingConfig();
  }

  UtterancePackingConfig copyWith({
    int? minSyllables,
    int? minChars,
    int? maxClauseChars,
    int? pauseMs,
    int? sceneBreakPauseMs,
  }) {
    return UtterancePackingConfig(
      minSyllables: minSyllables ?? this.minSyllables,
      minChars: minChars ?? this.minChars,
      maxClauseChars: maxClauseChars ?? this.maxClauseChars,
      pauseMs: pauseMs ?? this.pauseMs,
      sceneBreakPauseMs: sceneBreakPauseMs ?? this.sceneBreakPauseMs,
    );
  }
}

/// Input sentence unit belonging to a paragraph in chapter order.
class PackableSentenceInput {
  const PackableSentenceInput({
    required this.orderIndex,
    required this.paragraphId,
    required this.paragraphKind,
    required this.displayText,
  });

  final int orderIndex;
  final String paragraphId;
  final String paragraphKind; // 'heading' | 'body' | 'sceneBreak'
  final String displayText;
}

/// Output speech batch or timed pause segment mapped to `[firstSentenceOrder..lastSentenceOrder]`.
class PackedUtterance {
  const PackedUtterance({
    required this.orderIndex,
    required this.firstSentenceOrder,
    required this.lastSentenceOrder,
    required this.speechText,
    required this.pauseMs,
    required this.isSpeakable,
  });

  final int orderIndex;
  final int firstSentenceOrder;
  final int lastSentenceOrder;
  final String speechText;
  final int pauseMs;
  final bool isSpeakable;
}

/// Groups short sentences within paragraphs and splits over-long clauses at
/// punctuation while preserving numeric clusters (e.g. `68,5%`, `2026`).
class UtterancePacker {
  const UtterancePacker._();

  static final RegExp _numericSpan = RegExp(r'\d+(?:[.,:/-]\d+)*%?');

  /// Packs [sentences] in chapter order according to [config].
  static List<PackedUtterance> pack(
    List<PackableSentenceInput> sentences, {
    UtterancePackingConfig config = const UtterancePackingConfig(),
  }) {
    final out = <PackedUtterance>[];
    if (sentences.isEmpty) return out;

    // Group sentences by paragraphId so we never merge across paragraph breaks.
    final groups = <List<PackableSentenceInput>>[];
    for (final s in sentences) {
      if (groups.isEmpty || groups.last.first.paragraphId != s.paragraphId) {
        groups.add([s]);
      } else {
        groups.last.add(s);
      }
    }

    var nextOrder = 0;
    for (final group in groups) {
      final isHeading = group.first.paragraphKind == 'heading';
      final isSceneBreak = group.first.paragraphKind == 'sceneBreak';

      if (isSceneBreak) {
        out.add(
          PackedUtterance(
            orderIndex: nextOrder++,
            firstSentenceOrder: group.first.orderIndex,
            lastSentenceOrder: group.last.orderIndex,
            speechText: '',
            pauseMs: config.sceneBreakPauseMs,
            isSpeakable: false,
          ),
        );
        continue;
      }

      // Condition every sentence in this paragraph first.
      final conditioned = group
          .map(
            (s) => (
              input: s,
              cond: SpeechTextConditioner.condition(
                s.displayText,
                isHeading: isHeading,
              ),
            ),
          )
          .toList();

      var i = 0;
      while (i < conditioned.length) {
        final cur = conditioned[i];
        if (!cur.cond.isSpeakable) {
          out.add(
            PackedUtterance(
              orderIndex: nextOrder++,
              firstSentenceOrder: cur.input.orderIndex,
              lastSentenceOrder: cur.input.orderIndex,
              speechText: '',
              pauseMs: config.pauseMs,
              isSpeakable: false,
            ),
          );
          i++;
          continue;
        }

        var combinedText = cur.cond.speechText;
        var firstOrder = cur.input.orderIndex;
        var lastOrder = cur.input.orderIndex;
        var syllables = cur.cond.estimatedSyllables;

        // Merge ultra-short sentences with following speakable neighbors in the
        // same paragraph until meeting minimum length or running out of room.
        while (i + 1 < conditioned.length &&
            (syllables < config.minSyllables ||
                combinedText.length < config.minChars)) {
          final next = conditioned[i + 1];
          if (!next.cond.isSpeakable) break;
          final candidate = '$combinedText ${next.cond.speechText}';
          if (candidate.length > config.maxClauseChars && syllables >= 2) {
            break;
          }
          combinedText = candidate;
          lastOrder = next.input.orderIndex;
          syllables += next.cond.estimatedSyllables;
          i++;
        }

        // If still too long, split safely at clause punctuation or spaces without
        // breaking numeric tokens like 68,5% or 2026.
        final parts = splitLongClause(combinedText, config.maxClauseChars);
        for (final part in parts) {
          out.add(
            PackedUtterance(
              orderIndex: nextOrder++,
              firstSentenceOrder: firstOrder,
              lastSentenceOrder: lastOrder,
              speechText: part,
              pauseMs: 0,
              isSpeakable: true,
            ),
          );
        }
        i++;
      }
    }

    return out;
  }

  /// Splits [text] into segments `<= maxChars` preferring `, ; : —` boundaries
  /// and never cutting inside numeric spans like `68,5%` or `2026`.
  static List<String> splitLongClause(String text, int maxChars) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const [];
    if (maxChars <= 0 || trimmed.length <= maxChars) return [trimmed];

    final protected = _numericSpan
        .allMatches(trimmed)
        .map((m) => (start: m.start, end: m.end))
        .toList();

    bool isInsideNumber(int index) {
      for (final span in protected) {
        if (index > span.start && index < span.end) return true;
      }
      return false;
    }

    final result = <String>[];
    var cursor = 0;

    while (trimmed.length - cursor > maxChars) {
      final windowEnd = cursor + maxChars;
      var cut = -1;

      // 1. Prefer clause punctuation (, ; : — –) followed by whitespace.
      for (var j = windowEnd; j > cursor + (maxChars ~/ 3); j--) {
        if (j >= trimmed.length) continue;
        final ch = trimmed[j - 1];
        final isPunct = ch == ',' || ch == ';' || ch == ':' || ch == '—' || ch == '–';
        if (isPunct && trimmed[j] == ' ' && !isInsideNumber(j - 1)) {
          cut = j;
          break;
        }
      }

      // 2. Fallback: cut at whitespace outside numeric spans.
      if (cut == -1) {
        for (var j = windowEnd; j > cursor; j--) {
          if (trimmed[j] == ' ' && !isInsideNumber(j)) {
            cut = j;
            break;
          }
        }
      }

      // 3. Hard fallback if single token exceeds maxChars.
      if (cut == -1 || cut <= cursor) {
        cut = windowEnd;
      }

      final piece = trimmed.substring(cursor, cut).trim();
      if (piece.isNotEmpty) result.add(piece);

      cursor = cut;
      while (cursor < trimmed.length && trimmed[cursor] == ' ') {
        cursor++;
      }
    }

    if (cursor < trimmed.length) {
      final tail = trimmed.substring(cursor).trim();
      if (tail.isNotEmpty) result.add(tail);
    }

    return result;
  }
}
