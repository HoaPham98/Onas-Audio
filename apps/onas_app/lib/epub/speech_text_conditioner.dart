/// Result of conditioning a raw EPUB sentence for both visual display and TTS.
class ConditionedSentence {
  const ConditionedSentence({
    required this.displayText,
    required this.speechText,
    required this.isSpeakable,
    required this.estimatedSyllables,
  });

  final String displayText;
  final String speechText;
  final bool isSpeakable;
  final int estimatedSyllables;
}

/// Pure-Dart text cleaner and speakability guard for Vietnamese/English fiction
/// EPUBs before feeding `VieNeu-TTS v3 Turbo` + `sea-g2p`.
class SpeechTextConditioner {
  const SpeechTextConditioner._();

  static final RegExp _invisibleChars = RegExp(
    r'[\u200B-\u200D\uFEFF\u00AD\u2060]',
  );
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _footnoteBracket = RegExp(r'\s*\[\d{1,4}\]');
  static final RegExp _leadingDialogueDash = RegExp(r'^[-–—―]+\s*');
  static final RegExp _mixedQuestionBang = RegExp(r'[!?]{2,}');
  static final RegExp _midSentenceEllipsis = RegExp(
    r'(?:\.{3,}|…+)\s+(?=\p{Ll})',
    unicode: true,
  );
  static final RegExp _trailingEllipsis = RegExp(r'(?:\.{3,}|…+)');
  static final RegExp _elongatedLetters = RegExp(
    r'(\p{L})\1{2,}',
    unicode: true,
    caseSensitive: false,
  );
  static final RegExp _speakableChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final RegExp _romanNumeral = RegExp(
    r'^(?=[MDCLXVI]+$)M{0,4}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$',
  );
  static final RegExp _nonAsciiOrLower = RegExp(
    r'[^\x00-\x7F]',
    unicode: true,
  );

  /// Cleans [rawText] for display and produces a safe [speechText] (or marks
  /// `isSpeakable = false` when no speakable letters or digits exist).
  static ConditionedSentence condition(
    String rawText, {
    bool isHeading = false,
  }) {
    final display = rawText
        .replaceAll(_invisibleChars, '')
        .replaceAll(_multiSpace, ' ')
        .trim();

    if (display.isEmpty || !_speakableChar.hasMatch(display)) {
      return ConditionedSentence(
        displayText: display,
        speechText: '',
        isSpeakable: false,
        estimatedSyllables: 0,
      );
    }

    var speech = display;
    speech = speech.replaceAll(_footnoteBracket, '');
    speech = speech.replaceFirst(_leadingDialogueDash, '');

    // Collapse repeated exclamation/question marks ("!?" / "?!?!" -> "?" or "!").
    speech = speech.replaceAllMapped(_mixedQuestionBang, (m) {
      final token = m.group(0)!;
      return token.contains('?') ? '?' : '!';
    });

    // Mid-sentence ellipsis before lowercase becomes a short comma pause;
    // trailing/standalone ellipsis becomes a period.
    speech = speech.replaceAll(_midSentenceEllipsis, ', ');
    speech = speech.replaceAll(_trailingEllipsis, '.');

    // Collapse abnormal elongated letters ("Áaaaaaa!" -> "Áa!", "Ờmmmm" -> "Ờm").
    speech = speech.replaceAllMapped(_elongatedLetters, (m) => m.group(1)!);

    speech = speech.replaceAll(_multiSpace, ' ').trim();
    speech = _unwrapOuterQuotes(speech);

    if (isHeading || _looksLikeAllCapsVietnameseHeading(speech)) {
      speech = _toSentenceCasePreservingAcronyms(speech);
    }

    if (speech.isEmpty || !_speakableChar.hasMatch(speech)) {
      return ConditionedSentence(
        displayText: display,
        speechText: '',
        isSpeakable: false,
        estimatedSyllables: 0,
      );
    }

    return ConditionedSentence(
      displayText: display,
      speechText: speech,
      isSpeakable: true,
      estimatedSyllables: countSyllables(speech),
    );
  }

  static String _unwrapOuterQuotes(String text) {
    const pairs = [
      ('"', '"'),
      ("'", "'"),
      ('“', '”'),
      ('‘', '’'),
      ('«', '»'),
    ];
    var current = text.trim();
    var stripped = true;
    while (stripped && current.length >= 2) {
      stripped = false;
      for (final (open, close) in pairs) {
        if (current.startsWith(open) && current.endsWith(close)) {
          current = current
              .substring(open.length, current.length - close.length)
              .trim();
          stripped = true;
          break;
        }
      }
    }
    return current;
  }

  /// Estimates spoken syllable count by counting tokens with speakable letters/digits.
  static int countSyllables(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    var count = 0;
    for (final token in trimmed.split(_multiSpace)) {
      if (_speakableChar.hasMatch(token)) {
        count++;
      }
    }
    return count;
  }

  static bool _looksLikeAllCapsVietnameseHeading(String text) {
    final letters = RegExp(r'\p{L}', unicode: true)
        .allMatches(text)
        .map((m) => m.group(0)!)
        .toList();
    if (letters.length < 4) return false;
    final allUpper = letters.every((ch) => ch == ch.toUpperCase() && ch != ch.toLowerCase());
    if (!allUpper) return false;
    // Multi-word uppercase or Vietnamese diacritics uppercase -> normalize to sentence case.
    return text.contains(' ') || _nonAsciiOrLower.hasMatch(text);
  }

  static String _toSentenceCasePreservingAcronyms(String text) {
    final words = text.split(_multiSpace);
    final out = <String>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final strippedPunct = w.replaceAll(RegExp(r'[.,!?:;]+$'), '');
      if (strippedPunct.isNotEmpty && _romanNumeral.hasMatch(strippedPunct)) {
        out.add(w);
        continue;
      }
      // Preserve short pure-ASCII acronyms like AI, TTS, NATO.
      final isAsciiWord = RegExp(r'^[A-Z]{2,5}[.,!?:;]?$').hasMatch(w);
      if (isAsciiWord && !_nonAsciiOrLower.hasMatch(w) && words.length == 1) {
        out.add(w);
        continue;
      }
      final lower = w.toLowerCase();
      if (i == 0 && lower.isNotEmpty) {
        out.add(lower[0].toUpperCase() + lower.substring(1));
      } else {
        out.add(lower);
      }
    }
    return out.join(' ');
  }
}
