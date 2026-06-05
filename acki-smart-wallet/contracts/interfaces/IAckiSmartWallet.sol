// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;

import "../modifiers/modifiers.sol";

/// Wallet entrypoints callable by registered extensions. Auth is a
/// `msg.sender` lookup; `executeFromExtension` does not bump the wallet
/// `_seqno` — replay protection is the extension's concern.
interface IAckiSmartWallet {
    function executeFromExtension(OutboundAction[] actions) external;

    function disableSignatureAuthByExtension() external;

    /// Rotates the owner key and re-enables sig-auth in one call.
    function enableSignatureAuth(uint256 newPublicKey) external;

    function upgradeCodeByExtension(TvmCell newCode) external;
}
