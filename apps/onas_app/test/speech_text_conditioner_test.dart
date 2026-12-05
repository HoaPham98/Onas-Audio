import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/epub/speech_text_conditioner.dart';

void main() {
  group('SpeechTextConditioner', () {
    test('marks punctuation-only and divider lines as non-speakable', () {
      for (final raw in ['!?', '???', '- ...', '* * *', '───', '   \u200B  ']) {
        final cond = SpeechTextConditioner.condition(raw);
        expect(cond.isSpeakable, isFalse, reason: 'Expected non-speakable: $raw');
        expect(cond.speechText, isEmpty);
        expect(cond.estimatedSyllables, 0);
      }
    });

    test('strips footnotes, invisible chars, dialogue dashes, and repeated chars', () {
      final cond = SpeechTextConditioner.condition(
        '- Anh đi\u200B đâu thế[12]?!',
      );
      expect(cond.isSpeakable, isTrue);
      expect(cond.displayText, '- Anh đi đâu thế[12]?!');
      expect(cond.speechText, 'Anh đi đâu thế?');

      final cry = SpeechTextConditioner.condition('Áaaaaaa! Sao thế...');
      expect(cry.speechText, 'Áa! Sao thế.');
    });

    test('normalizes all-caps Vietnamese headings while keeping Roman numerals', () {
      final heading = SpeechTextConditioner.condition(
        'CHƯƠNG IV: BẮT ĐẦU',
        isHeading: true,
      );
      expect(heading.isSpeakable, isTrue);
      expect(heading.speechText, 'Chương IV: bắt đầu');
    });

    test('unwraps outer matching quotes from speechText while keeping displayText', () {
      for (final pair in [
        ('"Chuyện gì thế?"', 'Chuyện gì thế?'),
        ("'Đi thôi nào.'", 'Đi thôi nào.'),
        ('“Có đến, cô gái đó ở phòng 302.”', 'Có đến, cô gái đó ở phòng 302.'),
        ('‘Thật sự ở đây à?’', 'Thật sự ở đây à?'),
        ('«Không thể nào!»', 'Không thể nào!'),
      ]) {
        final cond = SpeechTextConditioner.condition(pair.$1);
        expect(cond.isSpeakable, isTrue);
        expect(cond.displayText, pair.$1);
        expect(cond.speechText, pair.$2);
      }

      // Unmatched or internal quotes stay untouched.
      final partial = SpeechTextConditioner.condition(
        'Anh nói: "Đi thôi" rồi quay đi.',
      );
      expect(partial.speechText, 'Anh nói: "Đi thôi" rồi quay đi.');
    });
  });
}
