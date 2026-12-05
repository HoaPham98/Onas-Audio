import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/epub/utterance_packer.dart';

void main() {
  group('UtterancePacker', () {
    test('merges short sentences within paragraph and never across paragraphs', () {
      const inputs = [
        PackableSentenceInput(
          orderIndex: 0,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: '- Ừ.',
        ),
        PackableSentenceInput(
          orderIndex: 1,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: 'Tôi mở cửa bước ra ngoài hành lang.',
        ),
        PackableSentenceInput(
          orderIndex: 2,
          paragraphId: 'p2',
          paragraphKind: 'body',
          displayText: 'Trời đã sáng rõ.',
        ),
      ];

      final packed = UtterancePacker.pack(inputs);
      expect(packed.length, 2);
      expect(packed[0].firstSentenceOrder, 0);
      expect(packed[0].lastSentenceOrder, 1);
      expect(packed[0].speechText, 'Ừ. Tôi mở cửa bước ra ngoài hành lang.');
      expect(packed[1].firstSentenceOrder, 2);
      expect(packed[1].lastSentenceOrder, 2);
    });

    test('converts non-speakable lines and scene breaks into timed pauses', () {
      const inputs = [
        PackableSentenceInput(
          orderIndex: 0,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: 'Anh nhìn cô ấy.',
        ),
        PackableSentenceInput(
          orderIndex: 1,
          paragraphId: 'p2',
          paragraphKind: 'body',
          displayText: '???',
        ),
        PackableSentenceInput(
          orderIndex: 2,
          paragraphId: 'p3',
          paragraphKind: 'sceneBreak',
          displayText: '* * *',
        ),
      ];

      final packed = UtterancePacker.pack(inputs);
      expect(packed.length, 3);
      expect(packed[0].isSpeakable, isTrue);
      expect(packed[1].isSpeakable, isFalse);
      expect(packed[1].pauseMs, 500);
      expect(packed[2].isSpeakable, isFalse);
      expect(packed[2].pauseMs, 800);
    });

    test('splits long clauses at punctuation without breaking 68,5% or 2026', () {
      const longClause =
          'Theo báo cáo tổng hợp đầu quý vừa công bố sáng nay tại hội nghị toàn quốc, '
          'tỉ lệ giải ngân đầu tư công đạt 68,5% kế hoạch năm 2026, '
          'và nhiều địa phương tiếp tục đẩy mạnh tiến độ giải phóng mặt bằng.';

      final parts = UtterancePacker.splitLongClause(longClause, 120);
      expect(parts.length, greaterThan(1));
      for (final part in parts) {
        expect(part.length, lessThanOrEqualTo(120));
      }
      final rejoined = parts.join(' ');
      expect(rejoined, contains('68,5%'));
      expect(rejoined, contains('2026'));
    });

    test('supports custom UtterancePackingConfig thresholds and JSON roundtrip', () {
      const custom = UtterancePackingConfig(
        minSyllables: 2,
        minChars: 5,
        maxClauseChars: 80,
        pauseMs: 350,
        sceneBreakPauseMs: 950,
      );
      final restored = UtterancePackingConfig.fromJsonString(
        custom.toJsonString(),
      );
      expect(restored.signature, custom.signature);

      const inputs = [
        PackableSentenceInput(
          orderIndex: 0,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: 'Tôi đi.',
        ),
        PackableSentenceInput(
          orderIndex: 1,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: 'Đường phố buổi sáng hôm nay rất đông người qua lại.',
        ),
      ];
      final packed = UtterancePacker.pack(inputs, config: custom);
      // With minSyllables=2 & minChars=5, "Tôi đi." (7 chars, 2 syl) stays separate.
      expect(packed.length, 2);
      expect(packed[0].speechText, 'Tôi đi.');
    });

    test('default config raises minSyllables=10 and minChars=40', () {
      const defaults = UtterancePackingConfig();
      expect(defaults.minSyllables, 10);
      expect(defaults.minChars, 40);

      const inputs = [
        PackableSentenceInput(
          orderIndex: 0,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: '“Chuyện gì thế anh?”',
        ),
        PackableSentenceInput(
          orderIndex: 1,
          paragraphId: 'p1',
          paragraphKind: 'body',
          displayText: 'Cô gái khẽ hỏi lại khi thấy mọi người đều im lặng.',
        ),
      ];
      final packed = UtterancePacker.pack(inputs);
      expect(packed.length, 1);
      expect(
        packed.first.speechText,
        'Chuyện gì thế anh? Cô gái khẽ hỏi lại khi thấy mọi người đều im lặng.',
      );
    });
  });
}
