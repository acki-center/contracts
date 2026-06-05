// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;
pragma AbiHeader expire;
pragma AbiHeader pubkey;

import "../modifiers/modifiers.sol";
import "../interfaces/IAckiSmartWallet.sol";
import "./ExtensionBase.sol";

/// Rotates a lost or compromised owner key, gated by a separate offline
/// recovery key (`_signerKey`). Deploy and register while the owner key
/// is healthy.
contract AccountRecoveryExtension is ExtensionBase {
    string constant version = "1.0.0";

    constructor() {
        _requireSignerSig();
        tvm.accept();
    }

    /// Atomic disable → re-enable under `newOwnerPubKey` — no window where
    /// the wallet is enabled under the old key.
    function recover(uint32 expectedSeqno, uint256 newOwnerPubKey) public {
        _requireSignerSigAndSeqno(expectedSeqno);
        require(newOwnerPubKey != 0, ERR_BAD_KEY);
        tvm.accept();
        _seqno += 1;

        // the wallet processes the two messages in order: disable, enable
        mapping(uint32 => varuint32) emptyCc;
        IAckiSmartWallet(_wallet).disableSignatureAuthByExtension{
            value: varuint16(1_000_000_000),
            currencies: emptyCc,
            flag: 0,
            bounce: false
        }();

        IAckiSmartWallet(_wallet).enableSignatureAuth{
            value: varuint16(1_000_000_000),
            currencies: emptyCc,
            flag: 0,
            bounce: false
        }(newOwnerPubKey);
    }
}
