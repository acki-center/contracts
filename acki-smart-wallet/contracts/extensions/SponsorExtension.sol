// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;
pragma AbiHeader expire;
pragma AbiHeader pubkey;

import "../modifiers/modifiers.sol";
import "../interfaces/IAckiSmartWallet.sol";
import "./ExtensionBase.sol";

/// Gasless relay: a user with AFT but no fuel signs an action list; the
/// sponsor submits it, lending SHELL_PER_RELAY per call, and is repaid in
/// AFT via a fee action the user includes. The sponsor can refuse to relay
/// but cannot tamper with the signed bytes.
contract SponsorExtension is ExtensionBase {
    string constant version = "1.0.0";

    /// Fuel forwarded into the wallet per relay.
    uint128 constant SHELL_PER_RELAY = 100 vmshell;

    constructor() {
        _requireSignerSig();
        tvm.accept();
    }

    /// User-signed relay; same action shape as `sendMessages`.
    function relayActions(
        uint32 expectedSeqno,
        OutboundAction[] actions
    ) public {
        _requireSignerSigAndSeqno(expectedSeqno);
        require(
            actions.length > 0 && actions.length <= MAX_ACTIONS,
            ERR_BAD_ACTION_COUNT
        );

        tvm.accept();
        _seqno += 1;

        // fuel for the wallet's action loop; native seeds its gas_credit
        mapping(uint32 => varuint32) cc;
        cc[CURRENCIES_ID_SHELL] = varuint32(SHELL_PER_RELAY);

        IAckiSmartWallet(_wallet).executeFromExtension{
            value: varuint16(1_000_000_000),
            currencies: cc,
            flag: 0,
            bounce: false
        }(actions);
    }
}
