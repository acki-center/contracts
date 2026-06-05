// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;

import "./errors.sol";

/// Outbound action for `sendMessages` / `executeFromExtension`. SHELL must
/// travel via `shellAmount` — it sizes the fuel conversion; SHELL inside
/// `extraCurrencies` is rejected (ERR_USE_SHELL_AMOUNT).
struct OutboundAction {
    address dest;
    uint128 value;        // native value
    uint128 shellAmount;  // SHELL fuel
    mapping(uint32 => varuint32) extraCurrencies;  // other ECC; SHELL forbidden here
    uint8   mode;         // transfer flag
    bool    bounce;
    TvmCell body;
    optional(TvmCell) stateInit;  // deploys dest when set
}

abstract contract WalletModifiers is W5Errors {
    string constant w5VersionModifiers = "1.0.0";

    uint constant bitCntAddress = 256;

    uint32 constant CURRENCIES_ID_SHELL = 2;

    /// Pre-flight cap on the actions array; the real constraint is c5 fanout.
    uint16 constant MAX_ACTIONS = 255;

    /// TVM ceiling on c5 outbounds per tx.
    uint16 constant MAX_C5_OUTBOUNDS = 255;

    /// Bounds the linear extension scans.
    uint16 constant MAX_EXTENSIONS = 32;

    // ─── Per-extension permissions ────────────────────────────────────────

    uint8 constant PERM_EXECUTE_ACTIONS  = 0x01;   // executeFromExtension
    uint8 constant PERM_DISABLE_SIG_AUTH = 0x02;   // disableSignatureAuthByExtension
    uint8 constant PERM_ENABLE_SIG_AUTH  = 0x04;   // enableSignatureAuth (the recovery bit)
    uint8 constant PERM_UPGRADE_CODE     = 0x08;   // upgradeCodeByExtension

    uint8 constant PERMS_ALL = PERM_EXECUTE_ACTIONS
                             | PERM_DISABLE_SIG_AUTH
                             | PERM_ENABLE_SIG_AUTH
                             | PERM_UPGRADE_CODE;

    /// Canonical AccountRecoveryExtension shape.
    uint8 constant PERMS_RECOVERY = PERM_DISABLE_SIG_AUTH
                                  | PERM_ENABLE_SIG_AUTH
                                  | PERM_UPGRADE_CODE;

    /// Replay-window cap for signed externals.
    uint32 constant MAX_EXPIRE_HORIZON = 15 * 60;

    address constant ZERO_ADDRESS = address.makeAddrStd(0, 0);

    // ─── Event channels ───────────────────────────────────────────────────

    uint128 constant CHANNEL_ID_WALLET_LIFECYCLE = 870;

    /// `Sent` lands on extern:(BASE + currency_id); SHELL → extern:874.
    uint128 constant ACTIVITY_CHANNEL_BASE = 872;

    // ─── Fuel model ───────────────────────────────────────────────────────
    //
    // No auto-conversion inside compute: the caller sizes the native carry;
    // the owner calls `refuel` to convert SHELL when native runs low.

    // ─── Runtime forward-fee calculator ───────────────────────────────────
    //
    // No GETFORWARDFEE opcode on AN — the executor formula is replicated
    // via tvm.rawConfigParam(25) + cell.dataSize (~5% underestimate).

    uint constant FWD_FEE_MAX_VIEWED_CELLS = 256;    // cap on cell-tree walks

    int32 constant CONFIG_PARAM_FWD_PRICES_WC = 25;  // workchain MsgForwardPrices

    struct FwdPrices {
        uint64 lumpPrice;
        uint64 bitPrice;
        uint64 cellPrice;
    }

    function _loadFwdPrices() internal pure returns (FwdPrices) {
        optional(TvmCell) cfgOpt = tvm.rawConfigParam(CONFIG_PARAM_FWD_PRICES_WC);
        require(cfgOpt.hasValue(), ERR_NO_FWD_PRICES);
        TvmSlice s = cfgOpt.get().toSlice();
        s.load(uint8);                     // skip tag
        uint64 lump = s.load(uint64);
        uint64 bit = s.load(uint64);
        uint64 cell = s.load(uint64);
        return FwdPrices(lump, bit, cell);
    }

    function _estimateFwdFee(TvmCell body) internal pure returns (uint128) {
        FwdPrices p = _loadFwdPrices();
        (uint cells, uint bits, ) = body.dataSize(FWD_FEE_MAX_VIEWED_CELLS);
        // exclude the root cell — the executor measures envelope+body
        if (cells > 0) {
            cells -= 1;
            uint rootBits = body.toSlice().bits();
            bits = bits > rootBits ? bits - rootBits : 0;
        }
        uint128 fwdData = uint128(cells) * uint128(p.cellPrice)
                        + uint128(bits) * uint128(p.bitPrice);
        return uint128(p.lumpPrice) + uint128((fwdData + 0xFFFF) >> 16);
    }

    function _activityChannel(uint32 currencyId) internal pure returns (address) {
        return address.makeAddrExtern(
            ACTIVITY_CHANNEL_BASE + uint128(currencyId),
            bitCntAddress
        );
    }

    function _lifecycleChannel() internal pure returns (address) {
        return address.makeAddrExtern(CHANNEL_ID_WALLET_LIFECYCLE, bitCntAddress);
    }

    function _currentNative() internal pure returns (uint128) {
        return uint128(address(this).balance);
    }

    /// 1 for the transfer + 1 per non-zero currency emit.
    function _c5SlotsForAction(OutboundAction action) internal pure returns (uint256) {
        uint256 slots = 1; // the transfer itself
        if (action.shellAmount > 0) {
            slots += 1;
        }
        optional(uint32, varuint32) cur = action.extraCurrencies.min();
        while (cur.hasValue()) {
            slots += 1;
            (uint32 cid, ) = cur.get();
            cur = action.extraCurrencies.next(cid);
        }
        return slots;
    }

    /// Reverts ERR_C5_BUDGET before accept if the batch exceeds the 255 cap.
    function _assertC5Budget(OutboundAction[] actions) internal pure {
        uint256 totalSlots = 0;
        for (uint i = 0; i < actions.length; i++) {
            totalSlots += _c5SlotsForAction(actions[i]);
        }
        require(totalSlots <= MAX_C5_OUTBOUNDS, ERR_C5_BUDGET);
    }
}
