/// Native Flutter/Dart SDK for the SHx token ecosystem on Stellar.
///
/// A composition layer on top of `stellar_flutter_sdk`, not a fork. See
/// the Stronghold/SHx Knowledge Base (Module 06) for the full
/// architecture rationale.
library;

export 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart'
    show Asset, KeyPair, Network, StellarSDK;
export 'src/asset/shx_asset.dart';
export 'src/asset/shx_path_payment.dart';
export 'src/core/stronghold_exception.dart';
export 'src/core/stronghold_network.dart';
export 'src/escrow/escrow_client.dart';
export 'src/escrow/escrow_models.dart';
export 'src/governance/shx_vote.dart';

// -- wallet --
export 'src/wallet/shx_account.dart';
export 'src/wallet/shx_balance.dart';
export 'src/wallet/shx_wallet.dart';
