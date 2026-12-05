@Tags(['integration'])
@Timeout(Duration(minutes: 4))
library;

// Integration tests: these hit Stellar for real. Most use Testnet (Friendbot
// and Horizon); one group only reads quotes from Mainnet, which sends nothing
// and costs nothing. Kept separate from the unit tests, per this project's
// convention.
//
// The real SHx issuer only exists on Mainnet, so no account on Testnet can
// hold SHx and a conversion that involves it cannot complete there. The first
// group uses that: it shows which failures are reported, and that none of
// them sends anything. The last group exercises the same operation and result
// codes with assets of its own, which Testnet can complete.
//
// Horizon is eventually consistent: a request can be served by an instance
// that has not indexed the latest ledger yet. Reads that depend on something
// this file just created (a route, a balance) are polled, not read once.

import 'package:flutter_test/flutter_test.dart';
import 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart';
import 'package:stronghold_flutter_sdk/src/core/payment_support.dart';
import 'package:stronghold_flutter_sdk/src/core/stellar_amount.dart';
import 'package:stronghold_flutter_sdk/stronghold_flutter_sdk.dart';

// A transaction that was signed and submitted, with its hash.
typedef _Sent = ({SubmitTransactionResponse response, String hash});

// On Testnet an account cannot really be shxReady, so the status is set by
// hand to get past the first check of ShxPathPayment.sendStrictSend.
ShxAccount _markedShxReady(ShxAccount account) {
  return account.copyWith(status: ShxAccountStatus.shxReady);
}

// The right code, and no transaction hash: nothing was ever submitted.
Matcher _rejectedWith(ShxPaymentErrorCode code) {
  return throwsA(
    isA<ShxPaymentException>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.transactionHash, 'transactionHash', isNull),
  );
}

// Runs [attempt], which must fail without sending anything. A submitted
// transaction, even a failed one, would have used a sequence number and
// charged a fee.
Future<void> _expectNothingSent(
  ShxAccount source,
  Future<void> Function() attempt,
) async {
  final sequenceBefore = (await StellarSDK.TESTNET.accounts.account(
    source.accountId,
  )).sequenceNumber;
  final xlmBefore = await ShxBalance.getXlmBalance(
    accountId: source.accountId,
    sdk: StellarSDK.TESTNET,
  );

  await attempt();

  final sequenceAfter = (await StellarSDK.TESTNET.accounts.account(
    source.accountId,
  )).sequenceNumber;
  final xlmAfter = await ShxBalance.getXlmBalance(
    accountId: source.accountId,
    sdk: StellarSDK.TESTNET,
  );
  expect(sequenceAfter, sequenceBefore);
  expect(xlmAfter, xlmBefore);
}

// A valid input gets past validation and reaches the destination lookup. A
// destination that was never funded does not exist, so the call stops at
// destinationNotFound instead of invalidAmount.
Future<void> _expectGetsPastValidation({
  required String sendAmount,
  required String destinationMin,
}) {
  return expectLater(
    ShxPathPayment.sendStrictSend(
      source: _markedShxReady(ShxWallet.createPending()),
      sendAsset: Asset.NATIVE,
      sendAmount: sendAmount,
      destinationAsset: ShxAsset.asset,
      destinationMin: destinationMin,
      destinationAccountId: KeyPair.random().accountId,
      sdk: StellarSDK.TESTNET,
      network: Network.TESTNET,
    ),
    _rejectedWith(ShxPaymentErrorCode.destinationNotFound),
  );
}

void main() {
  group('ShxPathPayment on Testnet, where SHx does not exist', () {
    test('quoting XLM to SHx finds no route', () async {
      await expectLater(
        ShxPathPayment.quoteStrictSend(
          sendAsset: Asset.NATIVE,
          sendAmount: '100',
          destinationAsset: ShxAsset.asset,
          sdk: StellarSDK.TESTNET,
        ),
        _rejectedWith(ShxPaymentErrorCode.noPathFound),
      );
    });

    test('quoting SHx to XLM finds no route', () async {
      await expectLater(
        ShxPathPayment.quoteStrictSend(
          sendAsset: ShxAsset.asset,
          sendAmount: '100',
          destinationAsset: Asset.NATIVE,
          sdk: StellarSDK.TESTNET,
        ),
        _rejectedWith(ShxPaymentErrorCode.noPathFound),
      );
    });

    test('reports a destination that does not exist', () async {
      await _expectGetsPastValidation(sendAmount: '10', destinationMin: '1');
    });

    test(
      'reports a destination without the trustline, and sends nothing',
      () async {
        final source = _markedShxReady(
          await ShxWallet.fundOnTestnet(ShxWallet.createPending()),
        );
        final destination = await ShxWallet.fundOnTestnet(
          ShxWallet.createPending(),
        );

        await _expectNothingSent(source, () {
          return expectLater(
            ShxPathPayment.sendStrictSend(
              source: source,
              sendAsset: Asset.NATIVE,
              sendAmount: '10',
              destinationAsset: ShxAsset.asset,
              destinationMin: '1',
              destinationAccountId: destination.accountId,
              sdk: StellarSDK.TESTNET,
              network: Network.TESTNET,
            ),
            _rejectedWith(ShxPaymentErrorCode.destinationNoTrustline),
          );
        });
      },
    );

    test('reports a missing route, and sends nothing', () async {
      final source = _markedShxReady(
        await ShxWallet.fundOnTestnet(ShxWallet.createPending()),
      );

      // The destination is the account itself, which holds XLM, so the call
      // gets as far as looking for a route from SHx.
      await _expectNothingSent(source, () {
        return expectLater(
          ShxPathPayment.sendStrictSend(
            source: source,
            sendAsset: ShxAsset.asset,
            sendAmount: '10',
            destinationAsset: Asset.NATIVE,
            destinationMin: '1',
            sdk: StellarSDK.TESTNET,
            network: Network.TESTNET,
          ),
          _rejectedWith(ShxPaymentErrorCode.noPathFound),
        );
      });
    });

    const limits = <({String sendAmount, String destinationMin})>[
      // One stroop, the smallest amount.
      (sendAmount: '0.0000001', destinationMin: '0.0000001'),
      // The largest amount Stellar can represent.
      (
        sendAmount: '922337203685.4775807',
        destinationMin: '922337203685.4775807',
      ),
    ];

    for (final limit in limits) {
      test(
        'accepts a sendAmount of ${limit.sendAmount} and a destinationMin of '
        '${limit.destinationMin}',
        () async {
          await _expectGetsPastValidation(
            sendAmount: limit.sendAmount,
            destinationMin: limit.destinationMin,
          );
        },
      );
    }

    test(
      'converts SHx and returns the transaction hash (happy path)',
      () {},
      skip:
          'Needs a funded Mainnet account holding SHx: the real SHx issuer '
          'only exists on Mainnet. See docs-sdk/phase-2/shx-trustline/.',
    );
  });

  group('ShxPathPayment.quoteStrictSend on Mainnet (read-only)', () {
    // The Mainnet USDC issuer, as published by Circle.
    final usdc = Asset.createNonNativeAsset(
      'USDC',
      'GA5ZSEJYB37JRC5AVCIA5MOP4RHTM335X2KGX3IHOJAPP5RE34K4KZVN',
    );

    // Prices move, so these check the shape of a quote, never its amount.
    Future<void> expectUsableQuote({
      required Asset sendAsset,
      required String sendAmount,
      required Asset destinationAsset,
    }) async {
      final quote = await ShxPathPayment.quoteStrictSend(
        sendAsset: sendAsset,
        sendAmount: sendAmount,
        destinationAsset: destinationAsset,
        sdk: StellarSDK.PUBLIC,
      );

      final quoted = StellarAmount.tryParseStroops(quote.destinationAmount);
      expect(quoted, isNotNull);
      expect(quote.path.length, lessThanOrEqualTo(5));

      final minimum = StellarAmount.tryParseStroops(
        quote.minimumDestinationAmount(slippageBasisPoints: 100),
      );
      expect(minimum, isNotNull);
      expect(minimum! < quoted!, isTrue);
    }

    test('finds a route from XLM to SHx', () async {
      await expectUsableQuote(
        sendAsset: Asset.NATIVE,
        sendAmount: '100',
        destinationAsset: ShxAsset.asset,
      );
    });

    test('finds a route from USDC to SHx', () async {
      await expectUsableQuote(
        sendAsset: usdc,
        sendAmount: '10',
        destinationAsset: ShxAsset.asset,
      );
    });

    test('finds a route from SHx to USDC', () async {
      await expectUsableQuote(
        sendAsset: ShxAsset.asset,
        sendAmount: '100000',
        destinationAsset: usdc,
      );
    });
  });

  group('strict send along a route, with assets of its own, on Testnet', () {
    // A small market: the maker sells BBB for AAA at 2 BBB per AAA. The
    // sender pays in AAA and the receiver wants BBB. Nobody sells CCC, so
    // there is no route to it.
    late ShxAccount issuer;
    late ShxAccount sender;
    late ShxAccount maker;
    late ShxAccount receiver;
    late Asset assetA;
    late Asset assetB;
    late Asset assetC;

    Future<_Sent> signAndSubmit(
      KeyPair signer,
      List<Operation> operations,
    ) async {
      final account = await StellarSDK.TESTNET.accounts.account(
        signer.accountId,
      );
      final builder = TransactionBuilder(account);
      for (final operation in operations) {
        builder.addOperation(operation);
      }
      final transaction = builder.build()..sign(signer, Network.TESTNET);
      final hash = Util.bytesToHex(transaction.hash(Network.TESTNET));
      final response = await StellarSDK.TESTNET.submitTransaction(transaction);
      return (response: response, hash: hash);
    }

    Future<void> mustSucceed(
      KeyPair signer,
      List<Operation> operations,
      String step,
    ) async {
      final sent = await signAndSubmit(signer, operations);
      expect(
        sent.response.success,
        isTrue,
        reason:
            '$step failed: '
            '${sent.response.extras?.resultCodes?.operationsResultCodes}',
      );
    }

    // The classification the SDK would give to a failed submission.
    ShxPaymentException classify(_Sent sent) {
      final codes = sent.response.extras?.resultCodes;
      return ShxPaymentException.fromPathResultCodes(
        transactionHash: sent.hash,
        transactionResultCode: codes?.transactionResultCode,
        operationResultCodes:
            codes?.operationsResultCodes?.whereType<String>().toList() ??
            const <String>[],
      );
    }

    // Asks Horizon for the route from AAA to BBB, the way quoteStrictSend
    // does. Horizon builds its routes from the offers it has indexed, which
    // happens a little after the offer is created, and different Horizon
    // instances can be a ledger or two apart. So the route is asked for until
    // it shows up, instead of once.
    Future<PathResponse> findBestRoute() async {
      var recordsSeen = 0;
      for (var attempt = 0; attempt < 15; attempt++) {
        final page = await StellarSDK.TESTNET.strictSendPaths
            .sourceAsset(assetA)
            .sourceAmount('10')
            .destinationAssets([assetB])
            .execute();
        recordsSeen = page.records.length;
        final best = PaymentSupport.bestPath(page.records);
        if (best != null) {
          return best;
        }
        await Future<void>.delayed(const Duration(seconds: 3));
      }
      fail(
        'Horizon reported no usable route after 45 seconds '
        '($recordsSeen records in the last answer)',
      );
    }

    // Builds the strict send along the best route Horizon reports.
    Future<Operation> strictSendAlongBestRoute({
      required String destinationMin,
    }) async {
      final best = await findBestRoute();
      return ShxPathPayment.buildStrictSendOperation(
        sendAsset: assetA,
        sendAmount: '10',
        destinationAccountId: receiver.accountId,
        destinationAsset: assetB,
        destinationMin: destinationMin,
        path: best.path,
      ).build();
    }

    // The receiver's BBB balance. Horizon can serve a balance from before the
    // payment was indexed, so it is read until it shows the expected amount,
    // and the last value seen is returned if it never does.
    Future<String> receivedBbb(String expected) async {
      var received = '';
      for (var attempt = 0; attempt < 10; attempt++) {
        final account = await StellarSDK.TESTNET.accounts.account(
          receiver.accountId,
        );
        received = account.balances
            .firstWhere((balance) => balance.assetCode == 'BBB')
            .balance;
        if (received == expected) {
          return received;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      return received;
    }

    setUpAll(() async {
      issuer = await ShxWallet.fundOnTestnet(ShxWallet.createPending());
      sender = await ShxWallet.fundOnTestnet(ShxWallet.createPending());
      maker = await ShxWallet.fundOnTestnet(ShxWallet.createPending());
      receiver = await ShxWallet.fundOnTestnet(ShxWallet.createPending());
      assetA = Asset.createNonNativeAsset('AAA', issuer.accountId);
      assetB = Asset.createNonNativeAsset('BBB', issuer.accountId);
      assetC = Asset.createNonNativeAsset('CCC', issuer.accountId);

      Operation trust(Asset asset) {
        return ChangeTrustOperationBuilder(
          asset,
          ChangeTrustOperationBuilder.MAX_LIMIT,
        ).build();
      }

      await mustSucceed(sender.keyPair, [trust(assetA)], 'sender trust');
      await mustSucceed(maker.keyPair, [
        trust(assetA),
        trust(assetB),
      ], 'maker trust');
      await mustSucceed(receiver.keyPair, [
        trust(assetB),
        trust(assetC),
      ], 'receiver trust');
      await mustSucceed(issuer.keyPair, [
        PaymentOperationBuilder(sender.accountId, assetA, '100').build(),
        PaymentOperationBuilder(maker.accountId, assetB, '100').build(),
      ], 'issuing');
      await mustSucceed(maker.keyPair, [
        ManageSellOfferOperation(assetB, assetA, '100', '0.5', '0'),
      ], 'offer');
    });

    test('completes along the route Horizon finds', () async {
      final operation = await strictSendAlongBestRoute(destinationMin: '19');

      final sent = await signAndSubmit(sender.keyPair, [operation]);

      expect(
        sent.response.success,
        isTrue,
        reason: 'result codes: ${classify(sent).operationResultCodes}',
      );
      expect(await receivedBbb('20.0000000'), '20.0000000');
    });

    test('reports a price below the minimum as priceLimitExceeded', () async {
      final operation = await strictSendAlongBestRoute(destinationMin: '25');

      final sent = await signAndSubmit(sender.keyPair, [operation]);
      final error = classify(sent);

      expect(sent.response.success, isFalse);
      expect(
        error.operationResultCodes,
        contains('op_under_dest_min'),
        reason: 'actual codes: ${error.operationResultCodes}',
      );
      expect(error.code, ShxPaymentErrorCode.priceLimitExceeded);
    });

    test('reports a missing route as noPathFound', () async {
      final operation = ShxPathPayment.buildStrictSendOperation(
        sendAsset: assetA,
        sendAmount: '10',
        destinationAccountId: receiver.accountId,
        destinationAsset: assetC,
        destinationMin: '1',
      ).build();

      final sent = await signAndSubmit(sender.keyPair, [operation]);
      final error = classify(sent);

      expect(sent.response.success, isFalse);
      expect(
        error.operationResultCodes,
        contains('op_too_few_offers'),
        reason: 'actual codes: ${error.operationResultCodes}',
      );
      expect(error.code, ShxPaymentErrorCode.noPathFound);
    });
  });
}
