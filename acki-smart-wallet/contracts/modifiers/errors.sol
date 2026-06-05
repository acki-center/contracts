// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;

abstract contract W5Errors {
    string constant w5VersionErrors = "1.0.0";

    // ─── Signed-external guards ───────────────────────────────────────────
    uint16 constant ERR_BAD_SIG = 200;             // msg.pubkey() != _publicKey
    uint16 constant ERR_REPLAY = 201;              // expectedSeqno != _seqno
    uint16 constant ERR_SIG_AUTH_DISABLED = 202;   // _isSignatureAuthEnabled == false
    uint16 constant ERR_BAD_ACTION_COUNT = 203;    // 0 or > MAX_ACTIONS
    uint16 constant ERR_EXPIRE_TOO_FAR = 222;      // expireAt beyond MAX_EXPIRE_HORIZON

    // ─── Extensions ───────────────────────────────────────────────────────
    uint16 constant ERR_NOT_REGISTERED_EXT = 204;  // msg.sender not in _extensions
    uint16 constant ERR_ALREADY_REGISTERED = 205;  // addExtension: already registered
    uint16 constant ERR_NOT_OWNER_OR_EXT = 206;    // (reserved)
    uint16 constant ERR_BAD_EXTENSION = 209;       // addExtension: zero address or self
    uint16 constant ERR_EXTENSION_LIMIT = 218;     // addExtension: over MAX_EXTENSIONS
    uint16 constant ERR_EXT_NOT_PERMITTED = 219;   // extension lacks the required PERM_* bit
    uint16 constant ERR_BAD_PERMISSIONS  = 220;    // addExtension: zero or unknown bits

    // ─── Kill switch ──────────────────────────────────────────────────────
    uint16 constant ERR_SIG_ALREADY_ENABLED = 207;  // enableSignatureAuth: already enabled
    uint16 constant ERR_SIG_ALREADY_DISABLED = 208; // (reserved)
    uint16 constant ERR_BAD_KEY = 210;              // enableSignatureAuth: newPublicKey == 0
    uint16 constant ERR_NO_RECOVERY_EXTENSION = 217; // disableSignatureAuth: no recovery-capable extension

    // ─── Reference extensions ─────────────────────────────────────────────
    uint16 constant ERR_BAD_PERIOD = 211;          // Subscription: periodSeconds == 0
    uint16 constant ERR_PERIOD_NOT_ELAPSED = 212;  // Subscription: charge before period elapsed
    uint16 constant ERR_BAD_LIMIT = 213;           // SpendingLimit: zero limit or window
    uint16 constant ERR_LIMIT_EXCEEDED = 214;      // SpendingLimit: over window budget
    uint16 constant ERR_RECOVERY_KEY_MATCH = 215;  // AccountRecovery: new key == old key

    // ─── Self-upgrade ─────────────────────────────────────────────────────
    uint16 constant ERR_BAD_CODE = 216;            // zero-depth code cell
    uint16 constant ERR_CODE_UNCHANGED = 221;      // newCode hash equals current

    // ─── Fees / multi-currency ────────────────────────────────────────────
    uint16 constant ERR_NO_FWD_PRICES = 223;       // config param 25 absent
    uint16 constant ERR_USE_SHELL_AMOUNT = 225;    // SHELL in extraCurrencies — use shellAmount
    uint16 constant ERR_C5_BUDGET = 226;           // c5 fanout over the 255 cap
}
