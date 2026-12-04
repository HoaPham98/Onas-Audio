/// Normalizes decomposed (NFD / combining) Vietnamese vowel+diacritic sequences
/// into precomposed Unicode (NFC) characters so Windows/mobile fonts never
/// split tone marks onto separate fallback glyphs.
String normalizeVietnameseNfc(String input) {
  if (input.isEmpty) return input;
  // Fast path: skip allocation when no combining diacritical marks exist.
  var hasCombining = false;
  for (var i = 0; i < input.length; i++) {
    final code = input.codeUnitAt(i);
    if (code >= 0x0300 && code <= 0x036F) {
      hasCombining = true;
      break;
    }
  }
  if (!hasCombining) return input;

  final runes = input.runes.toList(growable: false);
  final out = StringBuffer();
  var i = 0;
  while (i < runes.length) {
    final base = runes[i];
    if (!_isVietnameseBaseVowel(base) || i + 1 >= runes.length) {
      out.writeCharCode(base);
      i++;
      continue;
    }

    var modifier = 0;
    var tone = 0;
    var consumed = 0;

    // Look ahead up to 2 combining marks (e.g. a + ^ + acute).
    for (var look = 1; look <= 2 && i + look < runes.length; look++) {
      final mark = runes[i + look];
      if (_isVowelModifier(mark) && modifier == 0) {
        modifier = mark;
        consumed = look;
      } else if (_isToneMark(mark) && tone == 0) {
        tone = mark;
        consumed = look;
      } else {
        break;
      }
    }

    if (consumed == 0) {
      out.writeCharCode(base);
      i++;
      continue;
    }

    final modifiedBase = modifier == 0
        ? base
        : (_applyModifier(base, modifier) ?? -1);
    if (modifiedBase == -1) {
      out.writeCharCode(base);
      i++;
      continue;
    }

    final composed = tone == 0
        ? modifiedBase
        : (_applyTone(modifiedBase, tone) ?? -1);
    if (composed == -1) {
      out.writeCharCode(base);
      i++;
      continue;
    }

    out.writeCharCode(composed);
    i += 1 + consumed;
  }

  return out.toString();
}

bool _isVowelModifier(int mark) =>
    mark == 0x0302 || mark == 0x0306 || mark == 0x031B;

bool _isToneMark(int mark) =>
    mark == 0x0300 ||
    mark == 0x0301 ||
    mark == 0x0303 ||
    mark == 0x0309 ||
    mark == 0x0323;

bool _isVietnameseBaseVowel(int c) => switch (c) {
  0x0061 || // a
  0x00E2 || // â
  0x0103 || // ă
  0x0065 || // e
  0x00EA || // ê
  0x0069 || // i
  0x006F || // o
  0x00F4 || // ô
  0x01A1 || // ơ
  0x0075 || // u
  0x01B0 || // ư
  0x0079 || // y
  0x0041 || // A
  0x00C2 || // Â
  0x0102 || // Ă
  0x0045 || // E
  0x00CA || // Ê
  0x0049 || // I
  0x004F || // O
  0x00D4 || // Ô
  0x01A0 || // Ơ
  0x0055 || // U
  0x01AF || // Ư
  0x0059 => true, // Y
  _ => false,
};

int? _applyModifier(int base, int modifier) {
  return switch ((base, modifier)) {
    (0x0061, 0x0302) => 0x00E2, // â
    (0x0061, 0x0306) => 0x0103, // ă
    (0x0065, 0x0302) => 0x00EA, // ê
    (0x006F, 0x0302) => 0x00F4, // ô
    (0x006F, 0x031B) => 0x01A1, // ơ
    (0x0075, 0x031B) => 0x01B0, // ư
    (0x0041, 0x0302) => 0x00C2, // Â
    (0x0041, 0x0306) => 0x0102, // Ă
    (0x0045, 0x0302) => 0x00CA, // Ê
    (0x004F, 0x0302) => 0x00D4, // Ô
    (0x004F, 0x031B) => 0x01A0, // Ơ
    (0x0055, 0x031B) => 0x01AF, // Ư
    _ => null,
  };
}

int? _applyTone(int vowel, int tone) {
  final row = _toneTable[vowel];
  if (row == null) return null;
  return switch (tone) {
    0x0300 => row[0], // grave
    0x0301 => row[1], // acute
    0x0303 => row[2], // tilde
    0x0309 => row[3], // hook above
    0x0323 => row[4], // dot below
    _ => null,
  };
}

const Map<int, List<int>> _toneTable = {
  // Lowercase
  0x0061: [0x00E0, 0x00E1, 0x00E3, 0x1EA3, 0x1EA1], // a: à á ã ả ạ
  0x00E2: [0x1EA7, 0x1EA5, 0x1EAB, 0x1EA9, 0x1EAD], // â: ầ ấ ẫ ẩ ậ
  0x0103: [0x1EB1, 0x1EAF, 0x1EB5, 0x1EB3, 0x1EB7], // ă: ằ ắ ẵ ẳ ặ
  0x0065: [0x00E8, 0x00E9, 0x1EBD, 0x1EBB, 0x1EB9], // e: è é ẽ ẻ ẹ
  0x00EA: [0x1EC1, 0x1EBF, 0x1EC5, 0x1EC3, 0x1EC7], // ê: ề ế ễ ể ệ
  0x0069: [0x00EC, 0x00ED, 0x0129, 0x1EC9, 0x1ECB], // i: ì í ĩ ỉ ị
  0x006F: [0x00F2, 0x00F3, 0x00F5, 0x1ECF, 0x1ECD], // o: ò ó õ ỏ ọ
  0x00F4: [0x1ED3, 0x1ED1, 0x1ED7, 0x1ED5, 0x1ED9], // ô: ồ ố ỗ ổ ộ
  0x01A1: [0x1EDD, 0x1EDB, 0x1EE1, 0x1EDF, 0x1EE3], // ơ: ờ ớ ỡ ở ợ
  0x0075: [0x00F9, 0x00FA, 0x0169, 0x1EE7, 0x1EE5], // u: ù ú ũ ủ ụ
  0x01B0: [0x1EEB, 0x1EE9, 0x1EEF, 0x1EED, 0x1EF1], // ư: ừ ứ ữ ử ự
  0x0079: [0x1EF3, 0x00FD, 0x1EF9, 0x1EF7, 0x1EF5], // y: ỳ ý ỹ ỷ ỵ
  // Uppercase
  0x0041: [0x00C0, 0x00C1, 0x00C3, 0x1EA2, 0x1EA0], // A
  0x00C2: [0x1EA6, 0x1EA4, 0x1EAA, 0x1EA8, 0x1EAC], // Â
  0x0102: [0x1EB0, 0x1EAE, 0x1EB4, 0x1EB2, 0x1EB6], // Ă
  0x0045: [0x00C8, 0x00C9, 0x1EBC, 0x1EBA, 0x1EB8], // E
  0x00CA: [0x1EC0, 0x1EBE, 0x1EC4, 0x1EC2, 0x1EC6], // Ê
  0x0049: [0x00CC, 0x00CD, 0x0128, 0x1EC8, 0x1ECA], // I
  0x004F: [0x00D2, 0x00D3, 0x00D5, 0x1ECE, 0x1ECC], // O
  0x00D4: [0x1ED2, 0x1ED0, 0x1ED6, 0x1ED4, 0x1ED8], // Ô
  0x01A0: [0x1EDC, 0x1EDA, 0x1EE0, 0x1EDE, 0x1EE2], // Ơ
  0x0055: [0x00D9, 0x00DA, 0x0168, 0x1EE6, 0x1EE4], // U
  0x01AF: [0x1EEA, 0x1EE8, 0x1EEE, 0x1EEC, 0x1EF0], // Ư
  0x0059: [0x1EF2, 0x00DD, 0x1EF8, 0x1EF6, 0x1EF4], // Y
};
