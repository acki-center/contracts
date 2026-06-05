// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;
pragma AbiHeader expire;
pragma AbiHeader pubkey;

import "../modifiers/modifiers.sol";
import "../interfaces/IAckiSmartWallet.sol";
import "./ExtensionBase.sol";

/// Caps AFT spend per rolling window on top of signature auth — bounds the
/// blast radius of a stolen key. Trusts the declared `amount` (the action
/// body is not decoded).
contract SpendingLimitExtension is ExtensionBase {
    string constant version = "1.0.0";

    uint128 _windowLimit;   // max AFT per window
    uint64 _windowSeconds;  // rolling window length
    uint64 _windowStart;
    uint128 _windowSpent;

    constructor(uint128 windowLimit, uint64 windowSeconds) {
        _requireSignerSig();
        require(windowLimit > 0 && windowSeconds > 0, ERR_BAD_LIMIT);
        tvm.accept();
        _windowLimit = windowLimit;
        _windowSeconds = windowSeconds;
    }

    /// Checks `amount` against the window budget, then relays `action`.
    /// The budget is consumed before the outbound — failed calls still count.
    function spend(
        uint32 expectedSeqno,
        uint128 amount,
        OutboundAction action
    ) public {
        _requireSignerSigAndSeqno(expectedSeqno);

        uint64 nowTs = uint64(block.timestamp);
        if (nowTs >= _windowStart + _windowSeconds) {
            _windowStart = nowTs;
            _windowSpent = 0;
        }
        require(
            _windowSpent + amount <= _windowLimit,
            ERR_LIMIT_EXCEEDED
        );

        tvm.accept();
        _seqno += 1;
        _windowSpent += amount;

        OutboundAction[] actions = new OutboundAction[](1);
        actions[0] = action;

        mapping(uint32 => varuint32) cc;
        if (action.shellAmount > 0) {
            cc[CURRENCIES_ID_SHELL] = varuint32(action.shellAmount);
        }

        IAckiSmartWallet(_wallet).executeFromExtension{
            value: varuint16(1_000_000_000),
            currencies: cc,
            flag: 0,
            bounce: false
        }(actions);
    }

    function getDetails() external view returns (
        address wallet,
        uint128 windowLimit,
        uint64 windowSeconds,
        uint64 windowStart,
        uint128 windowSpent
    ) {
        return (_wallet, _windowLimit, _windowSeconds, _windowStart, _windowSpent);
    }

    function remainingInWindow() external view returns (uint128) {
        uint64 nowTs = uint64(block.timestamp);
        if (nowTs >= _windowStart + _windowSeconds) {
            return _windowLimit;
        }
        return _windowLimit > _windowSpent ? _windowLimit - _windowSpent : 0;
    }
}
