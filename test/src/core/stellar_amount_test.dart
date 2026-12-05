import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stronghold_flutter_sdk/src/core/stellar_amount.dart';

void main() {
  group('StellarAmount.isValid accepts', () {
    const validAmounts = <String>[
      '1',
      '10',
      '10.5',
      '0.0000001',
      '0.1',
      '1.0',
      '1.0000000',
      '0001',
      '1234567.1234567',
      // The largest amount Stellar can represent.
      '922337203685.4775807',
    ];

    for (final amount in validAmounts) {
      test(jsonEncode(amount), () {
        expect(StellarAmount.isValid(amount), isTrue);
      });
    }
  });

  group('StellarAmount.isValid rejects', () {
    const invalidAmounts = <String>[
      '',
      ' ',
      'abc',
      'NaN',
      'Infinity',
      '-Infinity',
      '-1',
      '+1',
      '0',
      '0.0',
      '0.0000000',
      '.5',
      '1.',
      '1e3',
      '1,5',
      '1 ',
      ' 1',
      '1\n',
      // Eight decimals: one more than Stellar allows.
      '1.12345678',
      // One stroop above the largest amount Stellar can represent.
      '922337203685.4775808',
      '922337203686',
      '9223372036854775808',
      // Arabic-Indic digits: digits, but not the ASCII ones accepted here.
      '\u0661\u0660',
    ];

    for (final amount in invalidAmounts) {
      test(jsonEncode(amount), () {
        expect(StellarAmount.isValid(amount), isFalse);
      });
    }
  });

  group('StellarAmount.tryParseStroops', () {
    test('converts whole units', () {
      expect(StellarAmount.tryParseStroops('1'), BigInt.from(10000000));
    });

    test('converts one stroop', () {
      expect(StellarAmount.tryParseStroops('0.0000001'), BigInt.one);
    });

    test('converts the largest amount without losing a digit', () {
      expect(
        StellarAmount.tryParseStroops('922337203685.4775807'),
        BigInt.parse('9223372036854775807'),
      );
    });

    test('returns null for an invalid amount', () {
      expect(StellarAmount.tryParseStroops('abc'), isNull);
    });
  });

  group('StellarAmount.fromStroops', () {
    test('formats whole units', () {
      expect(StellarAmount.fromStroops(BigInt.from(10000000)), '1.0000000');
    });

    test('formats one stroop', () {
      expect(StellarAmount.fromStroops(BigInt.one), '0.0000001');
    });

    test('formats zero', () {
      expect(StellarAmount.fromStroops(BigInt.zero), '0.0000000');
    });

    test('formats a typical amount', () {
      expect(
        StellarAmount.fromStroops(BigInt.from(32792149461)),
        '3279.2149461',
      );
    });

    test('formats the largest amount without losing a digit', () {
      expect(
        StellarAmount.fromStroops(BigInt.parse('9223372036854775807')),
        '922337203685.4775807',
      );
    });
  });

  group('StellarAmount parse and format round trip', () {
    // Each amount, and how it looks once written with seven decimals.
    const amounts = <String, String>{
      '1': '1.0000000',
      '10.5': '10.5000000',
      '0.0000001': '0.0000001',
      '1234567.1234567': '1234567.1234567',
      '922337203685.4775807': '922337203685.4775807',
    };

    for (final entry in amounts.entries) {
      test('${entry.key} comes back as ${entry.value}', () {
        final stroops = StellarAmount.tryParseStroops(entry.key)!;

        expect(StellarAmount.fromStroops(stroops), entry.value);
      });
    }
  });
}
