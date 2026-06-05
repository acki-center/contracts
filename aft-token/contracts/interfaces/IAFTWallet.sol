// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;

interface IAFTWallet {
    /// `destOwner` duplicates the receiver's `_owner` so a sender's
    /// `onBounce` can recover the destination from the bounced body.
    function internalTransfer(
        uint64 queryId,
        uint128 amount,
        address from,
        address destOwner,
        address responseAddress,
        uint128 forwardShellAmount,
        TvmCell forwardPayload
    ) external functionID(0x178d4519);
}
