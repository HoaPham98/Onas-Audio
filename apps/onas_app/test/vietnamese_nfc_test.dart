import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/utils/vietnamese_nfc.dart';

void main() {
  test('normalizeVietnameseNfc composes decomposed tone and vowel marks', () {
    // Mixed precomposed base + combining tone (e.g. â + \u0301)
    expect(
      normalizeVietnameseNfc('đâ\u0301y ngô\u0300i quâ\u0300y thuô\u0301c'),
      'đấy ngồi quầy thuốc',
    );
    // Full NFD (a + \u0302 + \u0301, o + \u031B + \u0300, u + \u031B + \u0323)
    expect(
      normalizeVietnameseNfc('a\u0302\u0301 o\u031B\u0300 u\u031B\u0323'),
      'ấ ờ ự',
    );
    // Uppercase and canonical reverse order (\u0323 before \u0302)
    expect(
      normalizeVietnameseNfc('TRÂ\u0300N A\u0323\u0302'),
      'TRẦN Ậ',
    );
    // Already NFC fast path
    const nfc = 'Nghe thấy động tĩnh, anh ta có vẻ khó chịu.';
    expect(identical(normalizeVietnameseNfc(nfc), nfc), isTrue);
  });
}
