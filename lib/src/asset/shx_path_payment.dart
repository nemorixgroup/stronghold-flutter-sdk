/// Path payments for SHx: converting between SHx and another asset.
library;

import 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart';
import 'package:stronghold_flutter_sdk/src/core/payment_support.dart';
import 'package:stronghold_flutter_sdk/src/core/stellar_amount.dart';
import 'package:stronghold_flutter_sdk/src/core/stronghold_exception.dart';
import 'package:stronghold_flutter_sdk/src/wallet/shx_account.dart';

// ---- Quote ----

/// The best price found for a strict send path payment at one moment.
///
/// A quote is a reading of the market, not a promise: offers and
/// liquidity pools change, so the amount actually received can differ
/// when the payment is sent. That is what the `destinationMin` of
/// [ShxPathPayment.sendStrictSend] protects against.
class ShxPathQuote {
  /// Creates a [ShxPathQuote].
  const ShxPathQuote({
    required this.sendAsset,
    required this.sendAmount,
    required this.destinationAsset,
    required this.destinationAmount,
    required this.path,
  });

  /// The asset that would be sent.
  final Asset sendAsset;

  /// The exact amount of [sendAsset] that would be sent.
  final String sendAmount;

  /// The asset that would be received.
  final Asset destinationAsset;

  /// The amount of [destinationAsset] the best route would deliver now.
  final String destinationAmount;

  /// The intermediate assets of the best route (empty when the two assets
  /// trade directly).
  final List<Asset> path;

  /// The smallest amount to accept, taking [destinationAmount] and
  /// allowing it to fall by [slippageBasisPoints] (100 is 1%).
  ///
  /// The arithmetic is exact, in stroops, and rounds down; the result is
  /// never below one stroop. Pass it as `destinationMin` to
  /// [ShxPathPayment.sendStrictSend]. [slippageBasisPoints] must be
  /// between 0 and 9999.
  ///
  /// Throws [ShxPaymentException] if [slippageBasisPoints] is out of
  /// range or [destinationAmount] is not a valid amount.
  String minimumDestinationAmount({required int slippageBasisPoints}) {
    if (slippageBasisPoints < 0 || slippageBasisPoints > 9999) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.invalidAmount,
        'slippageBasisPoints must be between 0 and 9999 (100 is 1%), '
        'got $slippageBasisPoints',
      );
    }
    final stroops = StellarAmount.tryParseStroops(destinationAmount);
    if (stroops == null) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.invalidAmount,
        'The quoted amount "$destinationAmount" is not a valid amount',
      );
    }
    var minimum =
        stroops *
        BigInt.from(10000 - slippageBasisPoints) ~/
        BigInt.from(10000);
    if (minimum < BigInt.one) {
      minimum = BigInt.one;
    }
    return StellarAmount.fromStroops(minimum);
  }
}

// ---- Path Payments ----

/// Converts between SHx and another Stellar asset in a single operation.
///
/// In a path payment the asset received differs from the asset sent: it
/// crosses the Stellar DEX and liquidity pools on the way, so there has to
/// be a route of offers or pools between the two assets. Stronghold does
/// not publish a conversion API for SHx; this is the standard Stellar
/// operation, wrapped with the checks a wallet needs.
///
/// This class supports strict send: the amount sent is exact, and a
/// minimum to receive protects against a worse price. SHx must be on
/// exactly one side, either the asset sent or the asset received. A
/// conversion is done in two steps. [quoteStrictSend] reads the best price
/// without sending anything, and [sendStrictSend] sends, with an explicit
/// minimum and no default, so the price limit is always the caller's
/// decision.
///
/// Example:
/// ```dart
/// // usdc is an Asset for USDC and its issuer.
/// final quote = await ShxPathPayment.quoteStrictSend(
///   sendAsset: usdc,
///   sendAmount: '10',
///   destinationAsset: ShxAsset.asset,
///   sdk: StellarSDK.PUBLIC,
/// );
/// final txHash = await ShxPathPayment.sendStrictSend(
///   source: myShxReadyAccount,
///   sendAsset: usdc,
///   sendAmount: '10',
///   destinationAsset: ShxAsset.asset,
///   destinationMin: quote.minimumDestinationAmount(slippageBasisPoints: 100),
///   sdk: StellarSDK.PUBLIC,
///   network: Network.PUBLIC,
/// );
/// ```
///
/// See: https://developers.stellar.org/docs/encyclopedia/path-payments
class ShxPathPayment {
  ShxPathPayment._();

  /// Builds a path payment strict send operation. No input is validated:
  /// this is for callers who assemble their own transactions.
  ///
  /// [path] is the list of intermediate assets, as in
  /// [ShxPathQuote.path]; leave it empty for a direct trade.
  static PathPaymentStrictSendOperationBuilder buildStrictSendOperation({
    required Asset sendAsset,
    required String sendAmount,
    required String destinationAccountId,
    required Asset destinationAsset,
    required String destinationMin,
    List<Asset> path = const [],
  }) {
    final builder = PathPaymentStrictSendOperationBuilder(
      sendAsset,
      sendAmount,
      destinationAccountId,
      destinationAsset,
      destinationMin,
    );
    if (path.isNotEmpty) {
      builder.setPath(path);
    }
    return builder;
  }

  /// Finds the best price to send exactly [sendAmount] of [sendAsset] and
  /// receive [destinationAsset], without sending anything.
  ///
  /// SHx must be on exactly one side. Horizon returns every route it
  /// finds; the one that delivers the most is chosen explicitly, without
  /// relying on the order of the results.
  ///
  /// See: https://developers.stellar.org/docs/data/apis/horizon/api-reference/list-strict-send-payment-paths
  ///
  /// Throws [ShxPaymentException] with
  /// [ShxPaymentErrorCode.invalidAssetPair] or
  /// [ShxPaymentErrorCode.invalidAmount] for invalid input, and with
  /// [ShxPaymentErrorCode.noPathFound] if no route exists. Throws
  /// [StrongholdException] if the lookup fails for another reason.
  static Future<ShxPathQuote> quoteStrictSend({
    required Asset sendAsset,
    required String sendAmount,
    required Asset destinationAsset,
    required StellarSDK sdk,
  }) async {
    _checkAssetPair(sendAsset, destinationAsset);
    _checkAmount(sendAmount, 'sendAmount');

    // Ask Horizon for every route that can deliver the destination asset.
    final Page<PathResponse> page;
    try {
      page = await sdk.strictSendPaths
          .sourceAsset(sendAsset)
          .sourceAmount(sendAmount)
          .destinationAssets([destinationAsset])
          .execute();
    } catch (e) {
      throw StrongholdException('Failed to look up payment paths: $e');
    }

    // Keep the route that delivers the most.
    final best = PaymentSupport.bestPath(page.records);
    if (best == null) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.noPathFound,
        'No route of offers or liquidity pools connects '
        '${PaymentSupport.assetLabel(sendAsset)} and '
        '${PaymentSupport.assetLabel(destinationAsset)} for $sendAmount',
      );
    }

    return ShxPathQuote(
      sendAsset: sendAsset,
      sendAmount: sendAmount,
      destinationAsset: destinationAsset,
      destinationAmount: best.destinationAmount,
      path: best.path,
    );
  }

  /// Sends exactly [sendAmount] of [sendAsset] from [source] and delivers
  /// [destinationAsset] to [destinationAccountId], and returns the
  /// transaction hash (lowercase hex).
  ///
  /// SHx must be on exactly one side of the pair. [source] must be
  /// [ShxAccountStatus.shxReady]. [destinationMin] is the smallest amount
  /// of [destinationAsset] to accept; it is required and has no default. A
  /// [destinationAccountId] of null means [source] itself, which is how
  /// an account converts its own funds.
  ///
  /// Before submitting, the destination is looked up (it must exist and
  /// hold [destinationAsset]) and the best route is found again. If the
  /// best price available already falls below [destinationMin], the call
  /// fails with [ShxPaymentErrorCode.priceLimitExceeded] without sending
  /// anything, so no fee is spent. The market can still move between that
  /// check and the network, which the network answers with the same code.
  ///
  /// The source account is not checked beforehand: if it lacks a
  /// trustline for [sendAsset] or does not hold enough of it, the network
  /// answers with [ShxPaymentErrorCode.sourceNoTrustline] or
  /// [ShxPaymentErrorCode.insufficientSendAsset].
  ///
  /// This method never retries. Any exception thrown before the
  /// transaction is submitted means nothing was sent. Only
  /// [ShxPaymentErrorCode.outcomeUnknown] means the payment may have been
  /// applied: look up `transactionHash` on the network before sending
  /// again, because resubmitting blindly can pay twice.
  ///
  /// The real SHx issuer only exists on Mainnet, so a successful
  /// conversion can only happen there. This version has no memo.
  ///
  /// See: https://developers.stellar.org/docs/build/guides/transactions/path-payments
  ///
  /// Throws [ShxPaymentException] for invalid input, a destination that
  /// cannot receive the asset, an unavailable route or price, and when the
  /// network rejects the payment or does not answer. Throws
  /// [StrongholdException] if a lookup fails for another reason (nothing
  /// was sent).
  static Future<String> sendStrictSend({
    required ShxAccount source,
    required Asset sendAsset,
    required String sendAmount,
    required Asset destinationAsset,
    required String destinationMin,
    required StellarSDK sdk,
    required Network network,
    String? destinationAccountId,
  }) async {
    // Only an account that already holds the SHx trustline can convert.
    if (source.status != ShxAccountStatus.shxReady) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.sourceNotReady,
        'The source account must be shxReady, but it is '
        '${source.status.name}',
      );
    }

    // Reject malformed input before any network call.
    _checkAssetPair(sendAsset, destinationAsset);
    final destinationId = destinationAccountId ?? source.accountId;
    if (!PaymentSupport.isValidAccountId(destinationId)) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.invalidDestination,
        '"$destinationId" is not a valid Stellar account address; '
        'only addresses starting with G are supported',
      );
    }
    _checkAmount(sendAmount, 'sendAmount');
    _checkAmount(destinationMin, 'destinationMin');

    // Confirm the destination exists and can hold what it will receive.
    final destination = await PaymentSupport.loadDestination(
      sdk,
      destinationId,
    );
    if (!PaymentSupport.holdsAsset(destination, destinationAsset)) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.destinationNoTrustline,
        'The destination account $destinationId has no trustline for '
        '${PaymentSupport.assetLabel(destinationAsset)}, so it cannot '
        'receive it',
      );
    }

    // Find the best route now, and stop early if it cannot meet the limit.
    final quote = await quoteStrictSend(
      sendAsset: sendAsset,
      sendAmount: sendAmount,
      destinationAsset: destinationAsset,
      sdk: sdk,
    );
    final quotedStroops = StellarAmount.tryParseStroops(
      quote.destinationAmount,
    );
    final minimumStroops = StellarAmount.tryParseStroops(destinationMin);
    if (quotedStroops != null &&
        minimumStroops != null &&
        quotedStroops < minimumStroops) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.priceLimitExceeded,
        'The best price available delivers ${quote.destinationAmount} '
        '${PaymentSupport.assetLabel(destinationAsset)}, below the '
        'minimum of $destinationMin',
      );
    }

    // Load the source account's current sequence number from Horizon.
    final sourceAccount = await PaymentSupport.loadSource(
      sdk,
      source.accountId,
    );

    // Build the path payment along the route that was found.
    final operation = buildStrictSendOperation(
      sendAsset: sendAsset,
      sendAmount: sendAmount,
      destinationAccountId: destinationId,
      destinationAsset: destinationAsset,
      destinationMin: destinationMin,
      path: quote.path,
    ).build();

    // Sign, and compute the hash now: it identifies this transaction even
    // if the network never answers.
    final transaction = TransactionBuilder(
      sourceAccount,
    ).addOperation(operation).build()..sign(source.keyPair, network);
    final hash = Util.bytesToHex(transaction.hash(network));

    return _submit(sdk, transaction, hash);
  }

  // ---- Private Helpers ----

  // Both assets must be XLM or issued assets, and SHx must be on exactly one
  // side: with neither it is not an SHx conversion, and with both it is a
  // plain payment (see ShxPayment).
  static void _checkAssetPair(Asset sendAsset, Asset destinationAsset) {
    if (!PaymentSupport.isSupportedAsset(sendAsset) ||
        !PaymentSupport.isSupportedAsset(destinationAsset)) {
      throw const ShxPaymentException(
        ShxPaymentErrorCode.invalidAssetPair,
        'Only XLM and issued assets (a code and an issuer) are supported',
      );
    }
    if (PaymentSupport.isShx(sendAsset) ==
        PaymentSupport.isShx(destinationAsset)) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.invalidAssetPair,
        'SHx must be on exactly one side of the conversion, but the pair is '
        '${PaymentSupport.assetLabel(sendAsset)} to '
        '${PaymentSupport.assetLabel(destinationAsset)}',
      );
    }
  }

  static void _checkAmount(String amount, String name) {
    if (!StellarAmount.isValid(amount)) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.invalidAmount,
        '$name "$amount" is not a valid amount: use a plain decimal with '
        'up to 7 decimals, greater than zero',
      );
    }
  }

  // TODO(nemorixgroup): this submit-and-classify block repeats the one in
  // ShxPayment.send, because neither is exercised by a test yet. Share it
  // once a Mainnet pass has verified them.
  static Future<String> _submit(
    StellarSDK sdk,
    Transaction transaction,
    String hash,
  ) async {
    // Submit once; an exception here leaves the outcome unknown.
    final SubmitTransactionResponse response;
    try {
      response = await sdk.submitTransaction(transaction);
    } catch (e) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.outcomeUnknown,
        'The network did not give a definitive answer, so the payment may '
        'or may not have been applied. Do not retry blindly: look up '
        'transaction $hash first. Cause: $e',
        transactionHash: hash,
      );
    }

    if (response.success) {
      return hash;
    }

    // A rejection is only definitive if the network returned result codes.
    final codes = response.extras?.resultCodes;
    final transactionCode = codes?.transactionResultCode;
    final operationCodes =
        codes?.operationsResultCodes?.whereType<String>().toList() ??
        const <String>[];
    if (transactionCode == null && operationCodes.isEmpty) {
      throw ShxPaymentException(
        ShxPaymentErrorCode.outcomeUnknown,
        'The network reported a failure without result codes, so the '
        'payment may or may not have been applied. Do not retry blindly: '
        'look up transaction $hash first.',
        transactionHash: hash,
      );
    }
    throw ShxPaymentException.fromPathResultCodes(
      transactionHash: hash,
      transactionResultCode: transactionCode,
      operationResultCodes: operationCodes,
    );
  }
}
