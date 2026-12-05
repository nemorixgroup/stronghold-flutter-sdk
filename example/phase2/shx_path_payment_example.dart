// Demonstrates converting between SHx and another asset in one operation: it
// reads the best price, sends with a minimum to receive, and handles each way
// the conversion can fail.
//
// IMPORTANT: like the trustline, bootstrap, and payment examples, this one
// requires Mainnet. The real SHx issuer only exists on Mainnet, so Testnet
// has no market for it (a quote there finds no route). It moves real funds:
// use a small amount the first time.
//
// You need a Mainnet account that:
// - already holds the SHx trustline (see shx_trustline_example.dart), and
// - holds the asset you send (USDC here) and its trustline.
//
// Note: this file is illustrative. stellar_flutter_sdk depends on Flutter, so
// it cannot run with `dart run`. Copy the function into a Flutter app and
// call it from there.

import 'package:stronghold_flutter_sdk/stronghold_flutter_sdk.dart';

Future<void> shxPathPaymentExample() async {
  // Replace with the secret seed of the converting Mainnet account. An app
  // would load it from secure storage, never hard-code it.
  final source = ShxAccount(
    keyPair: KeyPair.fromSecretSeed('S...'),
    status: ShxAccountStatus.shxReady,
  );

  // The Mainnet USDC issuer, as published by Circle.
  final usdc = Asset.createNonNativeAsset(
    'USDC',
    'GA5ZSEJYB37JRC5AVCIA5MOP4RHTM335X2KGX3IHOJAPP5RE34K4KZVN',
  );

  try {
    // 1. Read the best price. Nothing is sent.
    final quote = await ShxPathPayment.quoteStrictSend(
      sendAsset: usdc,
      sendAmount: '10',
      destinationAsset: ShxAsset.asset,
      sdk: StellarSDK.PUBLIC,
    );
    print('Best price: 10 USDC for ${quote.destinationAmount} SHx');

    // 2. Decide how much worse a price you accept: 100 basis points is 1%.
    final minimum = quote.minimumDestinationAmount(slippageBasisPoints: 100);
    print('Minimum accepted: $minimum SHx');

    // 3. Send exactly 10 USDC and receive at least the minimum. With no
    // destinationAccountId, the SHx lands in the same account.
    final txHash = await ShxPathPayment.sendStrictSend(
      source: source,
      sendAsset: usdc,
      sendAmount: '10',
      destinationAsset: ShxAsset.asset,
      destinationMin: minimum,
      sdk: StellarSDK.PUBLIC,
      network: Network.PUBLIC,
    );
    print('Converted. Transaction: $txHash');
  } on ShxPaymentException catch (error) {
    if (error.code == ShxPaymentErrorCode.outcomeUnknown) {
      // The network did not give a definitive answer: the conversion may have
      // been applied. Do NOT send again blindly, or you can convert twice.
      // Look up the transaction by its hash first.
      print('Unknown outcome. Check transaction ${error.transactionHash}');
    } else if (error.code == ShxPaymentErrorCode.noPathFound) {
      print('No route connects these assets for this amount right now.');
    } else if (error.code == ShxPaymentErrorCode.priceLimitExceeded) {
      // The market moved, or the minimum was too tight. Quote again.
      print('The price is worse than your minimum: ${error.message}');
    } else if (error.code == ShxPaymentErrorCode.sourceNoTrustline) {
      print('The account has no trustline for the asset it is sending.');
    } else if (error.code == ShxPaymentErrorCode.insufficientSendAsset) {
      print('Not enough of the asset to send.');
    } else if (error.code == ShxPaymentErrorCode.insufficientXlmForFee) {
      print('Not enough XLM to pay the fee: top up the account.');
    } else {
      // Any exception that is not outcomeUnknown means nothing was applied.
      print('Conversion failed (${error.code.name}): ${error.message}');
    }
  }
}
