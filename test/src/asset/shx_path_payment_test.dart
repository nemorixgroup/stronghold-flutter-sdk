import 'package:flutter_test/flutter_test.dart';
import 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart';
import 'package:stronghold_flutter_sdk/src/core/stellar_amount.dart';
import 'package:stronghold_flutter_sdk/stronghold_flutter_sdk.dart';

// This file imports the package barrel on purpose, so it also fails if
// ShxPathPayment or ShxPathQuote stop being exported.
//
// Every quote and send call below is rejected before any network call, so a
// real StellarSDK instance is passed but no request is ever made. If a
// validation ever broke, the call would reach Horizon and the failure would
// look like a network error instead of an assertion.

final Asset _usdc = Asset.createNonNativeAsset(
  'USDC',
  KeyPair.random().accountId,
);

ShxAccount _readyAccount() {
  return ShxAccount(
    keyPair: KeyPair.random(),
    status: ShxAccountStatus.shxReady,
  );
}

// The right code, and no transaction hash: nothing was ever submitted.
Matcher _rejectedBeforeAnyRequest(ShxPaymentErrorCode code) {
  return throwsA(
    isA<ShxPaymentException>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.transactionHash, 'transactionHash', isNull),
  );
}

// Changing the last character of an address changes its checksum, and a
// CRC-16 always detects an error that small.
String _withCorruptedChecksum(String accountId) {
  final last = accountId[accountId.length - 1];
  final replacement = last == 'A' ? 'B' : 'A';
  return accountId.substring(0, accountId.length - 1) + replacement;
}

Future<ShxPathQuote> _quote({
  required Asset sendAsset,
  required Asset destinationAsset,
  String sendAmount = '10',
}) {
  return ShxPathPayment.quoteStrictSend(
    sendAsset: sendAsset,
    sendAmount: sendAmount,
    destinationAsset: destinationAsset,
    sdk: StellarSDK.TESTNET,
  );
}

// A valid pair (USDC to SHx) and valid amounts unless a test changes them.
Future<String> _send({
  required ShxAccount source,
  Asset? sendAsset,
  Asset? destinationAsset,
  String sendAmount = '10',
  String destinationMin = '1',
  String? destinationAccountId,
}) {
  return ShxPathPayment.sendStrictSend(
    source: source,
    sendAsset: sendAsset ?? _usdc,
    sendAmount: sendAmount,
    destinationAsset: destinationAsset ?? ShxAsset.asset,
    destinationMin: destinationMin,
    sdk: StellarSDK.TESTNET,
    network: Network.TESTNET,
    destinationAccountId: destinationAccountId,
  );
}

ShxPathQuote _quoteFor(String destinationAmount) {
  return ShxPathQuote(
    sendAsset: _usdc,
    sendAmount: '10',
    destinationAsset: ShxAsset.asset,
    destinationAmount: destinationAmount,
    path: const <Asset>[],
  );
}

void main() {
  final validDestination = KeyPair.random().accountId;

  group('ShxPathQuote.minimumDestinationAmount', () {
    const cases =
        <({String destinationAmount, int basisPoints, String expected})>[
          (
            destinationAmount: '3279.2149461',
            basisPoints: 100,
            expected: '3246.4227966',
          ),
          (destinationAmount: '10', basisPoints: 0, expected: '10.0000000'),
          (destinationAmount: '1', basisPoints: 9999, expected: '0.0001000'),
          (destinationAmount: '2.5', basisPoints: 2000, expected: '2.0000000'),
          // Never below one stroop.
          (
            destinationAmount: '0.0000001',
            basisPoints: 100,
            expected: '0.0000001',
          ),
          // Rounds down: 3 stroops at 50% is 1.5, which becomes 1.
          (
            destinationAmount: '0.0000003',
            basisPoints: 5000,
            expected: '0.0000001',
          ),
        ];

    for (final testCase in cases) {
      test(
        '${testCase.basisPoints} basis points off '
        '${testCase.destinationAmount} gives ${testCase.expected}',
        () {
          final minimum = _quoteFor(
            testCase.destinationAmount,
          ).minimumDestinationAmount(slippageBasisPoints: testCase.basisPoints);

          expect(minimum, testCase.expected);
        },
      );
    }

    test('uses exact arithmetic at the largest amount', () {
      final minimum = _quoteFor(
        '922337203685.4775807',
      ).minimumDestinationAmount(slippageBasisPoints: 1);

      expect(
        StellarAmount.tryParseStroops(minimum),
        BigInt.parse('9223372036854775807') *
            BigInt.from(9999) ~/
            BigInt.from(10000),
      );
    });

    for (final basisPoints in [-1, 10000]) {
      test('rejects a tolerance of $basisPoints basis points', () {
        expect(
          () => _quoteFor(
            '10',
          ).minimumDestinationAmount(slippageBasisPoints: basisPoints),
          throwsA(
            isA<ShxPaymentException>().having(
              (e) => e.code,
              'code',
              ShxPaymentErrorCode.invalidAmount,
            ),
          ),
        );
      });
    }

    test('rejects a quoted amount that is not valid', () {
      expect(
        () => _quoteFor('abc').minimumDestinationAmount(slippageBasisPoints: 1),
        throwsA(
          isA<ShxPaymentException>().having(
            (e) => e.code,
            'code',
            ShxPaymentErrorCode.invalidAmount,
          ),
        ),
      );
    });
  });

  group('ShxPathPayment.buildStrictSendOperation', () {
    test('builds an operation with the given assets, amounts and account', () {
      final operation = ShxPathPayment.buildStrictSendOperation(
        sendAsset: _usdc,
        sendAmount: '10',
        destinationAccountId: validDestination,
        destinationAsset: ShxAsset.asset,
        destinationMin: '3000',
      ).build();

      expect(operation.sendAsset, _usdc);
      expect(operation.sendAmount, '10');
      expect(operation.destination.ed25519AccountId, validDestination);
      expect(operation.destAsset, ShxAsset.asset);
      expect(operation.destMin, '3000');
      expect(operation.path, isEmpty);
    });

    test('carries the route through the intermediate assets', () {
      final route = <Asset>[Asset.NATIVE];

      final operation = ShxPathPayment.buildStrictSendOperation(
        sendAsset: _usdc,
        sendAmount: '10',
        destinationAccountId: validDestination,
        destinationAsset: ShxAsset.asset,
        destinationMin: '3000',
        path: route,
      ).build();

      expect(operation.path, orderedEquals(route));
    });
  });

  group('ShxPathPayment.quoteStrictSend rejects before any request', () {
    test('a pair with neither side SHx (XLM to USDC)', () async {
      await expectLater(
        _quote(sendAsset: Asset.NATIVE, destinationAsset: _usdc),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    test('a pair with neither side SHx (USDC to another asset)', () async {
      final other = Asset.createNonNativeAsset(
        'EURC',
        KeyPair.random().accountId,
      );

      await expectLater(
        _quote(sendAsset: _usdc, destinationAsset: other),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    test('a pair with SHx on both sides', () async {
      await expectLater(
        _quote(sendAsset: ShxAsset.asset, destinationAsset: ShxAsset.asset),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    test('a pool share on one side', () async {
      final poolShare = AssetTypePoolShare(assetA: Asset.NATIVE, assetB: _usdc);

      await expectLater(
        _quote(sendAsset: poolShare, destinationAsset: ShxAsset.asset),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    const invalidAmounts = <String>[
      '',
      'abc',
      '0',
      '-1',
      '1e3',
      '.5',
      '1.12345678',
    ];

    for (final amount in invalidAmounts) {
      test('the amount "$amount"', () async {
        await expectLater(
          _quote(
            sendAsset: _usdc,
            destinationAsset: ShxAsset.asset,
            sendAmount: amount,
          ),
          _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAmount),
        );
      });
    }
  });

  group('ShxPathPayment.sendStrictSend rejects before any request', () {
    for (final status in ShxAccountStatus.values) {
      if (status == ShxAccountStatus.shxReady) {
        continue;
      }

      test('a source that is ${status.name}', () async {
        final source = ShxAccount(keyPair: KeyPair.random(), status: status);

        await expectLater(
          _send(source: source),
          _rejectedBeforeAnyRequest(ShxPaymentErrorCode.sourceNotReady),
        );
      });
    }

    test('checks the source status before the other inputs', () async {
      final source = ShxAccount(
        keyPair: KeyPair.random(),
        status: ShxAccountStatus.funded,
      );

      await expectLater(
        _send(
          source: source,
          destinationAccountId: 'not-an-address',
          sendAmount: 'abc',
        ),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.sourceNotReady),
      );
    });

    test('a pair with neither side SHx', () async {
      await expectLater(
        _send(
          source: _readyAccount(),
          sendAsset: Asset.NATIVE,
          destinationAsset: _usdc,
        ),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    test('a pair with SHx on both sides', () async {
      await expectLater(
        _send(
          source: _readyAccount(),
          sendAsset: ShxAsset.asset,
          destinationAsset: ShxAsset.asset,
        ),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    test('checks the asset pair before the destination', () async {
      await expectLater(
        _send(
          source: _readyAccount(),
          sendAsset: Asset.NATIVE,
          destinationAsset: _usdc,
          destinationAccountId: 'not-an-address',
        ),
        _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAssetPair),
      );
    });

    final invalidDestinations = <String, String>{
      'text that is not an address': 'not-an-address',
      'a muxed-looking address starting with M':
          'M${validDestination.substring(1)}',
      'a contract address':
          'CCKCKCPHYVXQD4NECBFJTFSCU2AMSJGCNG4O6K4JVRE2BLPR7WNDBQIQ',
      'an address with a corrupted checksum': _withCorruptedChecksum(
        validDestination,
      ),
    };

    for (final entry in invalidDestinations.entries) {
      test('a destination that is ${entry.key}', () async {
        await expectLater(
          _send(source: _readyAccount(), destinationAccountId: entry.value),
          _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidDestination),
        );
      });
    }

    const invalidAmounts = <String>['', 'abc', '0', '1e3'];

    for (final amount in invalidAmounts) {
      test('a sendAmount of "$amount"', () async {
        await expectLater(
          _send(source: _readyAccount(), sendAmount: amount),
          _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAmount),
        );
      });

      test('a destinationMin of "$amount"', () async {
        await expectLater(
          _send(source: _readyAccount(), destinationMin: amount),
          _rejectedBeforeAnyRequest(ShxPaymentErrorCode.invalidAmount),
        );
      });
    }
  });
}
