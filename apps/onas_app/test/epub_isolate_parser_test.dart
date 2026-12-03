import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onas_app/epub/epub_isolate_parser.dart';

Uint8List _buildTestEpub({
  bool includeContainer = true,
  bool includeDrm = false,
}) {
  final archive = Archive();

  void addText(String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  addText('mimetype', 'application/epub+zip');

  if (includeContainer) {
    addText('META-INF/container.xml', '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''');
  }

  if (includeDrm) {
    addText('META-INF/encryption.xml', '''<?xml version="1.0"?>
<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <EncryptedData><CipherData/></EncryptedData>
</encryption>''');
  }

  addText('OEBPS/content.opf', '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Truyện Ngắn Thử Nghiệm</dc:title>
    <dc:creator>Nam Cao</dc:creator>
    <dc:language>vi</dc:language>
    <meta name="cover" content="cover-img"/>
  </metadata>
  <manifest>
    <item id="cover-img" href="images/cover.png" media-type="image/png"/>
    <item id="ch1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
  </spine>
</package>''');

  final fakePng = <int>[137, 80, 78, 71, 13, 10, 26, 10];
  archive.addFile(
    ArchiveFile('OEBPS/images/cover.png', fakePng.length, fakePng),
  );

  addText('OEBPS/text/ch1.xhtml', '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <h1>CHƯƠNG I: KHỞI ĐẦU</h1>
    <p>- Ừ. Tôi bước ra sân<sup>1</sup>.</p>
    <p>???</p>
    <hr/>
    <p>Tỉ lệ giải ngân đạt 68,5% kế hoạch năm 2026.</p>
  </body>
</html>''');

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('EpubIsolateParser', () {
    test('parses metadata, cover, chapters, and edge-case utterances in isolate', () async {
      final bytes = _buildTestEpub();
      final parsed = await EpubIsolateParser.parseBytes(bytes);

      expect(parsed.title, 'Truyện Ngắn Thử Nghiệm');
      expect(parsed.author, 'Nam Cao');
      expect(parsed.language, 'VI');
      expect(parsed.coverBytes, isNotNull);
      expect(parsed.coverExtension, '.png');
      expect(parsed.chapters.length, 1);

      final ch = parsed.chapters.first;
      expect(ch.title, 'CHƯƠNG I: KHỞI ĐẦU');
      // Heading + 2 sentences in p2 ("- Ừ." + "Tôi bước ra sân.") + "???" + "* * *" + "68,5%...2026."
      expect(ch.sentences.length, 6);

      // Utterance 0: heading normalized to sentence case;
      // Utterance 1: "- Ừ." merged into "Tôi bước ra sân.";
      // Utterance 2: "???" -> non-speakable pause (500 ms);
      // Utterance 3: <hr/> -> scene break pause (800 ms);
      // Utterance 4: "Tỉ lệ giải ngân đạt 68,5% kế hoạch năm 2026."
      expect(ch.utterances.length, 5);
      expect(ch.utterances[0].speechText, 'Chương I: khởi đầu');
      expect(ch.utterances[1].firstSentenceOrder, 1);
      expect(ch.utterances[1].lastSentenceOrder, 2);
      expect(ch.utterances[1].speechText, 'Ừ. Tôi bước ra sân.');
      expect(ch.utterances[2].isSpeakable, isFalse);
      expect(ch.utterances[2].pauseMs, 500);
      expect(ch.utterances[3].isSpeakable, isFalse);
      expect(ch.utterances[3].pauseMs, 800);
      expect(ch.utterances[4].speechText, contains('68,5%'));
    });

    test('throws EpubParseException on missing container.xml or DRM encryption', () async {
      await expectLater(
        EpubIsolateParser.parseBytes(_buildTestEpub(includeContainer: false)),
        throwsA(isA<EpubParseException>()),
      );
      await expectLater(
        EpubIsolateParser.parseBytes(_buildTestEpub(includeDrm: true)),
        throwsA(isA<EpubParseException>()),
      );
      await expectLater(
        EpubIsolateParser.parseBytes(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<EpubParseException>()),
      );
    });

    test('strips DTV-EBOOK signature/footerlink and repeated watermarks safely', () async {
      final archive = Archive();
      void addText(String path, String content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addText('mimetype', 'application/epub+zip');
      addText('META-INF/container.xml', '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''');
      addText('OEBPS/content.opf', '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Hồ Sơ Pháp Y</dc:title>
    <dc:creator>Ngư Hoả Hoả</dc:creator>
    <dc:language>vi</dc:language>
  </metadata>
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch3" href="ch3.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch4" href="ch4.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
    <itemref idref="ch3"/>
    <itemref idref="ch4"/>
  </spine>
</package>''');

      for (var i = 1; i <= 4; i++) {
        final letterSig = i == 2
            ? '<p class="signature">Thân ái, Lan</p>'
            : '';
        addText('OEBPS/ch$i.xhtml', '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <h1>Chương $i: Vụ án số $i</h1>
    <p class="center signature">DTV-EBOOK</p>
    <p>Nguồn: CustomEbookSite.vn</p>
    <p>Nội dung chính của chương $i diễn ra tại hiện trường.</p>
    $letterSig
    <p class="footerlink">Đọc thêm truyện hay tại: DTV-EBOOK.com.vn</p>
  </body>
</html>''');
      }

      final parsed = await EpubIsolateParser.parseBytes(
        Uint8List.fromList(ZipEncoder().encode(archive)),
      );
      expect(parsed.chapters.length, 4);
      for (final ch in parsed.chapters) {
        final joined = ch.sentences.map((s) => s.displayText).join(' ');
        expect(joined, isNot(contains('DTV-EBOOK')));
        expect(joined, isNot(contains('CustomEbookSite.vn')));
        expect(joined, contains('Nội dung chính của chương'));
      }
      // One-off literary letter signature in Chapter 2 MUST be preserved!
      final ch2Joined = parsed.chapters[1].sentences
          .map((s) => s.displayText)
          .join(' ');
      expect(ch2Joined, contains('Thân ái, Lan'));
    });
  });
}
