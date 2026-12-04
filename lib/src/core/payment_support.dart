/// Internal helpers shared by the payment classes. Not exported.
library;

import 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart';
import 'package:stronghold_flutter_sdk/src/core/stellar_amount.dart';
import 'package:stronghold_flutter_sdk/src/core/stronghold_exception.dart';
import 'package:stronghold_flutter_sdk/src/core/stronghold_network.dart';

/// Checks and lookups shared by `ShxPayment` and `ShxPathPayment`.
///
/// They were first written inside `ShxPayment`; a path payment needs the
/// same address check, the same account lookups, and a way to compare
/// assets, so they live here once instead of twice.
class PaymentSupport {
  PaymentSupport._();

  static final RegExp _accountIdPattern = RegExp(r'^G[A-Z2-7]{55}$');

  /// Whether [accountId] is a classic Stellar account address (starting
  /// with G) with a valid checksum.
  static bool isValidAccountId(String accountId) {
    if (!_accountIdPattern.hasMatch(accountId)) {
      return false;
    }
    // The pattern checks the shape; decoding also checks the checksum. Any
    // failure to decode, of whatever type, means the address is invalid.
    try {
      KeyPair.fromAccountId(accountId);
      return true;
    } on Object {
      return false;
    }
  }

  /// Whether [asset] is XLM or an issued asset (code and issuer). Other
  /// kinds, such as pool shares, are not supported by the payment classes.
  static bool isSupportedAsset(Asset asset) {
    return asset is AssetTypeNative || asset is AssetTypeCreditAlphaNum;
  }

  /// Whether [asset] is SHx: matched on code and issuer together, never on
  /// the code alone.
  static bool isShx(Asset asset) {
    return asset is AssetTypeCreditAlphaNum &&
        asset.code == StrongholdConstants.shxAssetCode &&
        asset.issuerId == StrongholdConstants.shxIssuerAccountId;
  }

  /// A short name for [asset] to use in messages: `XLM` or its code.
  static String assetLabel(Asset asset) {
    if (asset is AssetTypeNative) {
      return 'XLM';
    }
    if (asset is AssetTypeCreditAlphaNum) {
      return asset.code;
    }
    return asset.type;
  }

  /// Whether [account] can hold [asset]: always for XLM, and for an issued
  /// asset only if it has a trustline matching code and issuer.
  static bool holdsAsset(AccountResponse account, Asset asset) {
    if (asset is AssetTypeNative) {
      return true;
    }
    if (asset is AssetTypeCreditAlphaNum) {
      return account.balances.any(
        (balance) =>
            balance.assetCode == asset.code &&
            balance.assetIssuer == asset.issuerId,
      );
    }
    return false;
  }

  /// The route in [records] that delivers the most, or null if none has a
  /// valid amount.
  ///
  /// Amounts are compared as exact stroops, not as text or as `double`,
  /// and the order of [records] does not matter. Records with an amount
  /// that is not valid or is zero are skipped. If two routes deliver the
  /// same amount, the first one is kept.
  static PathResponse? bestPath(Iterable<PathResponse> records) {
    PathResponse? best;
    var bestStroops = BigInt.zero;
    for (final record in records) {
      final stroops = StellarAmount.tryParseStroops(record.destinationAmount);
      if (stroops != null && stroops > bestStroops) {
        best = record;
        bestStroops = stroops;
      }
    }
    return best;
  }

  /// Loads the destination account. A 404 means it does not exist on this
  /// network and is reported as [ShxPaymentErrorCode.destinationNotFound];
  /// any other failure is a [StrongholdException]. Nothing was sent in
  /// either case.
  static Future<AccountResponse> loadDestination(
    StellarSDK sdk,
    String accountId,
  ) async {
    try {
      return await sdk.accounts.account(accountId);
    } on ErrorResponse catch (e) {
      if (e.code == 404) {
        throw ShxPaymentException(
          ShxPaymentErrorCode.destinationNotFound,
          'The destination account $accountId does not exist on this '
          'network; it must be created and funded first',
        );
      }
      throw StrongholdException(
        'Failed to load destination account $accountId: HTTP ${e.code}',
      );
    } catch (e) {
      throw StrongholdException(
        'Failed to load destination account $accountId: $e',
      );
    }
  }

  /// Loads the source account, for its current sequence number. Any
  /// failure is a [StrongholdException]; nothing was sent.
  static Future<AccountResponse> loadSource(
    StellarSDK sdk,
    String accountId,
  ) async {
    try {
      return await sdk.accounts.account(accountId);
    } catch (e) {
      throw StrongholdException(
        'Failed to load source account $accountId: $e',
      );
    }
  }
}
