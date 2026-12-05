import 'package:flutter_test/flutter_test.dart';
import 'package:stronghold_flutter_sdk/src/core/stronghold_exception.dart';

const _hash = 'a1b2c3';

// Result codes as documented by Stellar for the Path Payment operations and
// for transactions. Horizon's own texts for op_too_few_offers, op_cross_self
// and op_over_source_max were checked in its source, and op_under_dest_min
// was confirmed against Horizon by a Testnet test.
const _cases =
    <
      ({
        String name,
        String? transactionCode,
        List<String> operationCodes,
        ShxPaymentErrorCode expected,
      })
    >[
      (
        name: 'a fee that would break the reserve',
        transactionCode: 'tx_insufficient_balance',
        operationCodes: [],
        expected: ShxPaymentErrorCode.insufficientXlmForFee,
      ),
      (
        name: 'a destination that does not exist',
        transactionCode: 'tx_failed',
        operationCodes: ['op_no_destination'],
        expected: ShxPaymentErrorCode.destinationNotFound,
      ),
      (
        name: 'a destination without a trustline',
        transactionCode: 'tx_failed',
        operationCodes: ['op_no_trust'],
        expected: ShxPaymentErrorCode.destinationNoTrustline,
      ),
      (
        name: 'a source without a trustline',
        transactionCode: 'tx_failed',
        operationCodes: ['op_src_no_trust'],
        expected: ShxPaymentErrorCode.sourceNoTrustline,
      ),
      (
        name: 'a source without enough of the asset it sends',
        transactionCode: 'tx_failed',
        operationCodes: ['op_underfunded'],
        expected: ShxPaymentErrorCode.insufficientSendAsset,
      ),
      (
        name: 'a destination at its trustline limit',
        transactionCode: 'tx_failed',
        operationCodes: ['op_line_full'],
        expected: ShxPaymentErrorCode.destinationLimitReached,
      ),
      (
        name: 'a route that cannot be completed',
        transactionCode: 'tx_failed',
        operationCodes: ['op_too_few_offers'],
        expected: ShxPaymentErrorCode.noPathFound,
      ),
      (
        name: 'a price below the minimum (strict send)',
        transactionCode: 'tx_failed',
        operationCodes: ['op_under_dest_min'],
        expected: ShxPaymentErrorCode.priceLimitExceeded,
      ),
      (
        name: 'a price above the maximum (strict receive)',
        transactionCode: 'tx_failed',
        operationCodes: ['op_over_source_max'],
        expected: ShxPaymentErrorCode.priceLimitExceeded,
      ),
      (
        name: 'a route that crosses an offer of the source',
        transactionCode: 'tx_failed',
        operationCodes: ['op_cross_self'],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'a malformed path payment',
        transactionCode: 'tx_failed',
        operationCodes: ['op_malformed'],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'a missing issuer',
        transactionCode: 'tx_failed',
        operationCodes: ['op_no_issuer'],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'a destination that is not authorized',
        transactionCode: 'tx_failed',
        operationCodes: ['op_not_authorized'],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'a source that is not authorized',
        transactionCode: 'tx_failed',
        operationCodes: ['op_src_not_authorized'],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'a bad sequence number',
        transactionCode: 'tx_bad_seq',
        operationCodes: [],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'a bad signature',
        transactionCode: 'tx_bad_auth',
        operationCodes: [],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'an insufficient fee',
        transactionCode: 'tx_insufficient_fee',
        operationCodes: [],
        expected: ShxPaymentErrorCode.rejected,
      ),
      (
        name: 'no result codes at all',
        transactionCode: null,
        operationCodes: [],
        expected: ShxPaymentErrorCode.rejected,
      ),
    ];

void main() {
  group('ShxPaymentException.fromPathResultCodes', () {
    for (final testCase in _cases) {
      test('classifies ${testCase.name} as ${testCase.expected.name}', () {
        final error = ShxPaymentException.fromPathResultCodes(
          transactionHash: _hash,
          transactionResultCode: testCase.transactionCode,
          operationResultCodes: testCase.operationCodes,
        );

        expect(error.code, testCase.expected);
        expect(error.transactionHash, _hash);
        expect(error.transactionResultCode, testCase.transactionCode);
        expect(
          error.operationResultCodes,
          orderedEquals(testCase.operationCodes),
        );
      });
    }

    test('defaults the operation codes to an empty list', () {
      final error = ShxPaymentException.fromPathResultCodes(
        transactionHash: _hash,
        transactionResultCode: 'tx_bad_seq',
      );

      expect(error.operationResultCodes, isEmpty);
    });

    test('reads op_underfunded differently from a plain payment', () {
      final path = ShxPaymentException.fromPathResultCodes(
        transactionHash: _hash,
        transactionResultCode: 'tx_failed',
        operationResultCodes: ['op_underfunded'],
      );
      final plain = ShxPaymentException.fromResultCodes(
        transactionHash: _hash,
        transactionResultCode: 'tx_failed',
        operationResultCodes: ['op_underfunded'],
      );

      expect(path.code, ShxPaymentErrorCode.insufficientSendAsset);
      expect(plain.code, ShxPaymentErrorCode.insufficientShx);
    });
  });
}
