// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;
pragma AbiHeader expire;
pragma AbiHeader pubkey;

import "../modifiers/modifiers.sol";
import "../interfaces/IAckiSmartWallet.sol";
import "./ExtensionBase.sol";

/// Recurring AFT payments to a fixed merchant. Anyone may call `charge()` —
/// the period gate is the only auth. Cancellation = the user removes the
/// extension from the wallet.
contract SubscriptionExtension is ExtensionBase {
    string constant version = "1.0.0";

    uint64 _periodSeconds;        // min interval between charges
    address _chargeDest;          // target AFT-wallet
    uint128 _chargeValue;         // native attached per charge
    uint128 _chargeShellAmount;   // fuel forwarded per charge
    TvmCell _chargeBody;          // pre-encoded transfer body
    uint64 _lastChargeTimestamp;  // 0 = first charge allowed immediately
    uint32 _chargeCount;

    constructor(
        uint64 periodSeconds,
        address chargeDest,
        uint128 chargeValue,
        uint128 chargeShellAmount,
        TvmCell chargeBody
    ) {
        _requireSignerSig();
        require(periodSeconds > 0, ERR_BAD_PERIOD);
        tvm.accept();
        _periodSeconds = periodSeconds;
        _chargeDest = chargeDest;
        _chargeValue = chargeValue;
        _chargeShellAmount = chargeShellAmount;
        _chargeBody = chargeBody;
    }

    /// One charge cycle. The timestamp is bumped before relaying, so a
    /// failed downstream transfer still consumes the cycle.
    function charge() public {
        uint64 nowTs = uint64(block.timestamp);
        require(
            nowTs >= _lastChargeTimestamp + _periodSeconds,
            ERR_PERIOD_NOT_ELAPSED
        );
        tvm.accept();
        _lastChargeTimestamp = nowTs;
        _chargeCount += 1;

        OutboundAction[] actions = new OutboundAction[](1);
        optional(TvmCell) noStateInit;
        mapping(uint32 => varuint32) noExtraCurrencies;
        actions[0] = OutboundAction({
            dest: _chargeDest,
            value: _chargeValue,
            shellAmount: _chargeShellAmount,
            extraCurrencies: noExtraCurrencies,
            mode: 1,
            bounce: false,
            body: _chargeBody,
            stateInit: noStateInit
        });

        mapping(uint32 => varuint32) cc;
        cc[CURRENCIES_ID_SHELL] = varuint32(_chargeShellAmount);

        IAckiSmartWallet(_wallet).executeFromExtension{
            value: varuint16(1_000_000_000),
            currencies: cc,
            flag: 0,
            bounce: false
        }(actions);
    }

    function getDetails() external view returns (
        address wallet,
        address chargeDest,
        uint128 chargeShellAmount,
        uint64 periodSeconds,
        uint64 lastChargeTimestamp,
        uint32 chargeCount
    ) {
        return (
            _wallet,
            _chargeDest,
            _chargeShellAmount,
            _periodSeconds,
            _lastChargeTimestamp,
            _chargeCount
        );
    }

    function nextChargeAt() external view returns (uint64) {
        return _lastChargeTimestamp + _periodSeconds;
    }
}
