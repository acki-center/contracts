// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;

import "../modifiers/modifiers.sol";

/// Base for wallet extensions: bound to one wallet, authorised by one
/// signing key, replay-protected via `_seqno`.
abstract contract ExtensionBase is WalletModifiers {
    address static _wallet;     // bound wallet; must have registered this address
    uint256 static _signerKey;  // key authorised to sign externals

    uint32 _seqno;

    /// Signature check only — for idempotent triggers.
    function _requireSignerSig() internal view {
        require(msg.pubkey() == _signerKey, ERR_BAD_SIG);
    }

    /// Signature + seqno. Caller does `tvm.accept` and `_seqno += 1`.
    function _requireSignerSigAndSeqno(uint32 expectedSeqno) internal view {
        require(msg.pubkey() == _signerKey, ERR_BAD_SIG);
        require(expectedSeqno == _seqno, ERR_REPLAY);
    }

    /// AFT excess receiver. Empty and accept-free — can't be used to drain.
    function onAFTExcesses(uint64 /*queryId*/) public pure internalMsg functionID(0xd53276db) {
    }

    /// Accepts plain inbound transfers.
    receive() external {}

    /// `_seqno` blocks replay; the timestamp is skipped, `expireAt` is
    /// enforced and capped at MAX_EXPIRE_HORIZON.
    function afterSignatureCheck(TvmSlice body, TvmCell /*message*/)
        private pure inline returns (TvmSlice)
    {
        body.load(uint64);                     // skip timestamp
        uint32 expireAt = body.load(uint32);
        require(expireAt > block.timestamp, 57);
        require(expireAt <= block.timestamp + MAX_EXPIRE_HORIZON, ERR_EXPIRE_TOO_FAR);
        return body;
    }

    function getSeqno() external view returns (uint32) {
        return _seqno;
    }

    function getWallet() external view returns (address) {
        return _wallet;
    }

    function getSignerKey() external view returns (uint256) {
        return _signerKey;
    }
}
