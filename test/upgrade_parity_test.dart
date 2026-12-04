import 'package:flutter_test/flutter_test.dart';
import 'package:schola_ecs/core/i18n/i18n.dart';
import 'package:schola_ecs/core/ecs/snapshot_pseudonymizer.dart';
import 'package:schola_ecs/core/utils/csv.dart';
import 'package:schola_ecs/core/utils/print_report.dart';

void main() {
  group('toCsv', () {
    final cols = [
      CsvColumn<String>('Name', (r) => r),
      CsvColumn<String>('Len', (r) => r.length),
    ];

    test('escapes commas, quotes and newlines', () {
      final out = toCsv(['Doe, "Jane"\nX'], cols);
      expect(out, contains('"Doe, ""Jane""\nX"'));
    });

    test('neutralises formula injection but keeps plain negatives', () {
      final out = toCsv(['=1+1', '-5'], cols);
      expect(out, contains("'=1+1"));
      expect(out, contains('\r\n-5,2'));
    });

    test('starts with BOM and uses CRLF', () {
      final out = toCsv(['a'], cols);
      expect(out.codeUnitAt(0), 0xFEFF);
      expect(out, contains('\r\n'));
    });
  });

  group('SnapshotPseudonymizer', () {
    test('hides names inside free text and restores them', () {
      final p = SnapshotPseudonymizer(['Amani Otieno', 'Amani']);
      final safe = p.pseudonymize({
        'note': 'Amani Otieno was late; Amani helped.',
      }) as Map;
      expect(safe['note'], isNot(contains('Amani')));
      expect(safe['note'], contains('Learner-001'));
      final restored = p.restore({'overview': 'Learner-001 needs support'}) as Map;
      expect(restored['overview'], 'Amani Otieno needs support');
    });

    test('no names leaves data untouched', () {
      final p = SnapshotPseudonymizer([]);
      expect(p.pseudonymize({'a': 'hello'}), {'a': 'hello'});
    });
  });

  group('i18n', () {
    test('falls back to English for missing keys', () {
      expect(translate(Lang.sw, 'Sign Out'), 'Toka');
      expect(translate(Lang.sw, 'Unknown text'), 'Unknown text');
      expect(translate(Lang.en, 'Sign Out'), 'Sign Out');
    });

    test('child counts', () {
      expect(formatChildCount(Lang.en, 1), '1 child');
      expect(formatChildCount(Lang.en, 2), '2 children');
      expect(formatChildCount(Lang.sw, 1), 'mtoto 1');
      expect(formatChildCount(Lang.sw, 4), 'watoto 4');
    });
  });

  group('markdownToPrintableHtml', () {
    test('converts headings, bullets and bold, and escapes HTML', () {
      final html = markdownToPrintableHtml(
        '# Title\n\n**Learner:** A <b>\n- one\n- two\n\npara',
      );
      expect(html, contains('<h1>Title</h1>'));
      expect(html, contains('<strong>Learner:</strong> A &lt;b&gt;'));
      expect(html, contains('<ul>'));
      expect(html, contains('<li>two</li>'));
      expect(html, contains('<p>para</p>'));
      expect(html, isNot(contains('<b>')));
    });
  });
}
