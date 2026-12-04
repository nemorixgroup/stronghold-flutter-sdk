import 'package:flutter_test/flutter_test.dart';
import 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart';
import 'package:stronghold_flutter_sdk/src/asset/shx_asset.dart';
import 'package:stronghold_flutter_sdk/src/core/payment_support.dart';
import 'package:stronghold_flutter_sdk/src/core/stronghold_network.dart';

// Changing the last character of an address changes its checksum, and a
// CRC-16 always detects an error that small.
String _withCorruptedChecksum(String accountId) {
  final last = accountId[accountId.length - 1];
  final replacement = last == 'A' ? 'B' : 'A';
  return accountId.substring(0, accountId.length - 1) + replacement;
}

void main() {
  final validAccountId = KeyPair.random().accountId;
  final issuer = KeyPair.random().accountId;

  group('PaymentSupport.isValidAccountId', () {
    test('accepts a valid account address', () {
      expect(PaymentSupport.isValidAccountId(validAccountId), isTrue);
    });

    final invalidAccountIds = <String, String>{
      'an empty string': '',
      'text that is not an address': 'not-an-address',
      'an address one character short': validAccountId.substring(0, 55),
      'an address one character long': '${validAccountId}A',
      'a lowercase address': validAccountId.toLowerCase(),
      'an address with a leading space': ' $validAccountId',
      'a muxed-looking address starting with M':
          'M${validAccountId.substring(1)}',
      'a contract address':
          'CCKCKCPHYVXQD4NECBFJTFSCU2AMSJGCNG4O6K4JVRE2BLPR7WNDBQIQ',
      'an address with a corrupted checksum': _withCorruptedChecksum(
        validAccountId,
      ),
    };

    for (final entry in invalidAccountIds.entries) {
      test('rejects ${entry.key}', () {
        expect(PaymentSupport.isValidAccountId(entry.value), isFalse);
      });
    }
  });

  group('PaymentSupport.isSupportedAsset', () {
    test('accepts XLM', () {
      expect(PaymentSupport.isSupportedAsset(Asset.NATIVE), isTrue);
    });

    test('accepts an issued asset with a code of up to 4 characters', () {
      final usdc = Asset.createNonNativeAsset('USDC', issuer);

      expect(PaymentSupport.isSupportedAsset(usdc), isTrue);
    });

    test('accepts an issued asset with a code of 5 to 12 characters', () {
      final longCode = Asset.createNonNativeAsset('LONGASSET12', issuer);

      expect(PaymentSupport.isSupportedAsset(longCode), isTrue);
    });

    test('rejects a pool share', () {
      final usdc = Asset.createNonNativeAsset('USDC', issuer);
      final poolShare = AssetTypePoolShare(assetA: Asset.NATIVE, assetB: usdc);

      expect(PaymentSupport.isSupportedAsset(poolShare), isFalse);
    });
  });

  group('PaymentSupport.isShx', () {
    test('recognizes SHx', () {
      expect(PaymentSupport.isShx(ShxAsset.asset), isTrue);
    });

    test('rejects the SHx code from another issuer', () {
      final lookalike = Asset.createNonNativeAsset(
        StrongholdConstants.shxAssetCode,
        issuer,
      );

      expect(PaymentSupport.isShx(lookalike), isFalse);
    });

    test('rejects another code from the SHx issuer', () {
      final other = Asset.createNonNativeAsset(
        'SHY',
        StrongholdConstants.shxIssuerAccountId,
      );

      expect(PaymentSupport.isShx(other), isFalse);
    });

    test('rejects XLM', () {
      expect(PaymentSupport.isShx(Asset.NATIVE), isFalse);
    });

    test('rejects USDC', () {
      final usdc = Asset.createNonNativeAsset('USDC', issuer);

      expect(PaymentSupport.isShx(usdc), isFalse);
    });
  });

  group('PaymentSupport.assetLabel', () {
    test('names XLM', () {
      expect(PaymentSupport.assetLabel(Asset.NATIVE), 'XLM');
    });

    test('names SHx by its code', () {
      expect(
        PaymentSupport.assetLabel(ShxAsset.asset),
        StrongholdConstants.shxAssetCode,
      );
    });

    test('names an asset with a long code by that code', () {
      final longCode = Asset.createNonNativeAsset('LONGASSET12', issuer);

      expect(PaymentSupport.assetLabel(longCode), 'LONGASSET12');
    });
  });
}
