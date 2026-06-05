// SPDX-License-Identifier: MIT
pragma gosh-solidity >= 0.76.1;
pragma AbiHeader expire;
pragma AbiHeader pubkey;

import "./modifiers/modifiers.sol";

/// Acki Smart Wallet — single-owner user wallet with pluggable extensions.
/// Owner-signed externals are gated by signature + seqno; extensions act
/// within a PERM_* bitmap. Funds in SHELL fuel; lifecycle events on extern:870.
contract AckiSmartWallet is WalletModifiers {
    string constant version = "1.0.0";

    // ─── Events (lifecycle channel) ───────────────────────────────────────
    // triggeredBy: address(0) = owner-signed, else the calling extension.

    event CodeUpgraded(
        uint256 oldCodeHash,
        uint256 newCodeHash,
        address triggeredBy,
        uint64  upgradedAt
    );

    event SignatureAuthChanged(
        bool    newState,
        address triggeredBy,
        uint64  changedAt
    );

    event OwnerKeyRotated(
        uint256 oldPublicKey,
        uint256 newPublicKey,
        address triggeredBy,
        uint64  rotatedAt
    );

    event ExtensionAdded(
        address ext,
        uint8   permissions,
        uint64  addedAt
    );

    event ExtensionRemoved(
        address ext,
        uint64  removedAt
    );

    // ─── Events (activity channels) ───────────────────────────────────────

    /// One per outbound currency, on extern:(ACTIVITY_CHANNEL_BASE + currencyId).
    event Sent(
        uint32  currencyId,
        uint128 amount,
        address dest,
        address viaExtension
    );


    // ─── Storage ──────────────────────────────────────────────────────────

    uint256 static _publicKey;

    uint32 _seqno;
    bool _isSignatureAuthEnabled;

    mapping(address => bool) _extensions;
    mapping(address => uint8) _extensionPermissions;  // PERM_* bitmap
    address[] _extensionList;                         // iterable; order not preserved

    // ─── Constructor ──────────────────────────────────────────────────────

    /// Parameter-less — identity is bound via the `_publicKey` varInit.
    constructor() {
        tvm.accept();
        _seqno = 0;
        _isSignatureAuthEnabled = true;
    }

    /// `_seqno` blocks replay; the timestamp is skipped, `expireAt` is
    /// enforced and capped at MAX_EXPIRE_HORIZON.
    function afterSignatureCheck(TvmSlice body, TvmCell /*message*/)
        private pure inline returns (TvmSlice)
    {
        body.load(uint64); // skip timestamp
        uint32 expireAt = body.load(uint32);
        require(expireAt > block.timestamp, 57);
        require(expireAt <= block.timestamp + MAX_EXPIRE_HORIZON, ERR_EXPIRE_TOO_FAR);
        return body;
    }

    // ─── Signed-external entrypoints (owner key) ──────────────────────────

    /// Owner-signed outbound batch.
    function sendMessages(
        uint32 expectedSeqno,
        OutboundAction[] actions
    ) public externalMsg {
        _authSigned(expectedSeqno);
        require(actions.length > 0 && actions.length <= MAX_ACTIONS, ERR_BAD_ACTION_COUNT);
        _assertC5Budget(actions);
        tvm.accept();
        _seqno += 1;

        _emitSentEvents(actions, address(0));
        _executeActions(actions);
    }

    /// Registers `ext` with a PERM_* bitmap. To change bits: remove, re-add.
    function addExtension(uint32 expectedSeqno, address ext, uint8 permissions) public externalMsg {
        _authSigned(expectedSeqno);
        require(ext != ZERO_ADDRESS && ext != address(this), ERR_BAD_EXTENSION);
        require(permissions != 0 && (permissions & ~PERMS_ALL) == 0, ERR_BAD_PERMISSIONS);
        require(!_extensions[ext], ERR_ALREADY_REGISTERED);
        require(_extensionList.length < MAX_EXTENSIONS, ERR_EXTENSION_LIMIT);
        tvm.accept();
        _seqno += 1;
        _extensions[ext] = true;
        _extensionPermissions[ext] = permissions;
        _extensionList.push(ext);
        emit ExtensionAdded{dest: _lifecycleChannel()}(
            ext,
            permissions,
            uint64(block.timestamp)
        );
    }

    function removeExtension(uint32 expectedSeqno, address ext) public externalMsg {
        _authSigned(expectedSeqno);
        require(_extensions[ext], ERR_NOT_REGISTERED_EXT);
        tvm.accept();
        _seqno += 1;
        delete _extensions[ext];
        delete _extensionPermissions[ext];

        uint256 lastIdx = _extensionList.length - 1;
        for (uint256 i = 0; i <= lastIdx; i++) {
            if (_extensionList[i] == ext) {
                if (i != lastIdx) {
                    _extensionList[i] = _extensionList[lastIdx];
                }
                _extensionList.pop();
                break;
            }
        }
        emit ExtensionRemoved{dest: _lifecycleChannel()}(
            ext,
            uint64(block.timestamp)
        );
    }

    /// Owner-signed code swap; `onCodeUpgrade()` migrates storage in the same tx.
    function upgradeCode(uint32 expectedSeqno, TvmCell newCode) public externalMsg {
        _authSigned(expectedSeqno);
        require(newCode.depth() > 0, ERR_BAD_CODE);
        // before setcode — tvm.code() returns the new cell after
        uint256 oldCodeHash = tvm.hash(tvm.code());
        uint256 newCodeHash = tvm.hash(newCode);
        require(oldCodeHash != newCodeHash, ERR_CODE_UNCHANGED);
        tvm.accept();
        _seqno += 1;
        emit CodeUpgraded{dest: _lifecycleChannel()}(
            oldCodeHash,
            newCodeHash,
            address(0),
            uint64(block.timestamp)
        );
        tvm.setcode(newCode);
        tvm.setCurrentCode(newCode);
        onCodeUpgrade();
    }

    /// Kill switch. Refuses unless a recovery-capable extension is registered.
    function disableSignatureAuth(uint32 expectedSeqno) public externalMsg {
        _authSigned(expectedSeqno);
        require(_hasRecoveryCapableExtension(), ERR_NO_RECOVERY_EXTENSION);
        tvm.accept();
        _seqno += 1;
        _isSignatureAuthEnabled = false;
        emit SignatureAuthChanged{dest: _lifecycleChannel()}(
            false,
            address(0),
            uint64(block.timestamp)
        );
    }

    /// Converts SHELL to native. Action-phase — lands after this tx.
    function refuel(uint32 expectedSeqno, uint64 shellAmount) public externalMsg {
        _authSigned(expectedSeqno);
        tvm.accept();
        _seqno += 1;
        gosh.cnvrtshellq(shellAmount);
    }

    // ─── Internal-msg entrypoints (extension-driven) ──────────────────────

    /// Outbound batch from an extension holding PERM_EXECUTE_ACTIONS.
    /// Does not bump `_seqno`.
    function executeFromExtension(
        OutboundAction[] actions
    ) public internalMsg {
        require(_extensions[msg.sender], ERR_NOT_REGISTERED_EXT);
        require((_extensionPermissions[msg.sender] & PERM_EXECUTE_ACTIONS) != 0, ERR_EXT_NOT_PERMITTED);
        require(actions.length > 0 && actions.length <= MAX_ACTIONS, ERR_BAD_ACTION_COUNT);
        _assertC5Budget(actions);

        tvm.accept();

        _emitSentEvents(actions, msg.sender);
        _executeActions(actions);
    }

    /// Accepts plain inbound transfers.
    receive() external {}

    /// Extension-driven kill switch.
    function disableSignatureAuthByExtension() public internalMsg {
        require(_extensions[msg.sender], ERR_NOT_REGISTERED_EXT);
        require((_extensionPermissions[msg.sender] & PERM_DISABLE_SIG_AUTH) != 0, ERR_EXT_NOT_PERMITTED);

        tvm.accept();
        _isSignatureAuthEnabled = false;
        emit SignatureAuthChanged{dest: _lifecycleChannel()}(
            false,
            msg.sender,
            uint64(block.timestamp)
        );
    }

    /// Rotates the owner key and re-enables sig-auth in one tx. Only valid
    /// while sig-auth is disabled.
    function enableSignatureAuth(uint256 newPublicKey) public internalMsg {
        require(_extensions[msg.sender], ERR_NOT_REGISTERED_EXT);
        require((_extensionPermissions[msg.sender] & PERM_ENABLE_SIG_AUTH) != 0, ERR_EXT_NOT_PERMITTED);
        require(!_isSignatureAuthEnabled, ERR_SIG_ALREADY_ENABLED);
        require(newPublicKey != 0, ERR_BAD_KEY);

        tvm.accept();
        uint256 oldPublicKey = _publicKey;
        _publicKey = newPublicKey;
        _isSignatureAuthEnabled = true;
        // _seqno not reset — old-key messages fail the sig check anyway
        emit OwnerKeyRotated{dest: _lifecycleChannel()}(
            oldPublicKey,
            newPublicKey,
            msg.sender,
            uint64(block.timestamp)
        );
        emit SignatureAuthChanged{dest: _lifecycleChannel()}(
            true,
            msg.sender,
            uint64(block.timestamp)
        );
    }

    /// Extension-driven code swap; same migration semantics as `upgradeCode`.
    function upgradeCodeByExtension(TvmCell newCode) public internalMsg {
        require(_extensions[msg.sender], ERR_NOT_REGISTERED_EXT);
        require((_extensionPermissions[msg.sender] & PERM_UPGRADE_CODE) != 0, ERR_EXT_NOT_PERMITTED);
        require(newCode.depth() > 0, ERR_BAD_CODE);
        uint256 oldCodeHash = tvm.hash(tvm.code());
        uint256 newCodeHash = tvm.hash(newCode);
        require(oldCodeHash != newCodeHash, ERR_CODE_UNCHANGED);

        tvm.accept();
        emit CodeUpgraded{dest: _lifecycleChannel()}(
            oldCodeHash,
            newCodeHash,
            msg.sender,
            uint64(block.timestamp)
        );
        tvm.setcode(newCode);
        tvm.setCurrentCode(newCode);
        onCodeUpgrade();
    }

    /// Storage-migration hook — new code overrides.
    function onCodeUpgrade() private pure {}

    /// AFT excess receiver. Empty and accept-free — can't be used to drain.
    function onAFTExcesses(uint64 /*queryId*/) public pure internalMsg functionID(0xd53276db) {
    }

    // ─── Views ────────────────────────────────────────────────────────────

    function getSeqno() external view returns (uint32) {
        return _seqno;
    }

    function getPublicKey() external view returns (uint256) {
        return _publicKey;
    }

    function getStatus() external view returns (
        bool sigAuthEnabled,
        uint32 seqno,
        uint256 publicKey
    ) {
        return (_isSignatureAuthEnabled, _seqno, _publicKey);
    }

    function isExtensionRegistered(address ext) external view returns (bool) {
        return _extensions[ext];
    }

    function getExtensions() external view returns (address[]) {
        return _extensionList;
    }

    /// Forward-fee estimate for `body` (~5% underestimate; `dest` unused).
    function estimateFwdFee(address dest, TvmCell body) external pure returns (uint128) {
        dest;
        return _estimateFwdFee(body);
    }

    function getFwdPrices() external pure returns (uint64 lumpPrice, uint64 bitPrice, uint64 cellPrice) {
        FwdPrices p = _loadFwdPrices();
        return (p.lumpPrice, p.bitPrice, p.cellPrice);
    }

    /// Bitmap for `ext`; 0 if not registered.
    function getExtensionPermissions(address ext) external view returns (uint8) {
        return _extensionPermissions[ext];
    }

    // ─── Internal helpers ─────────────────────────────────────────────────

    /// kill-switch → signature → seqno.
    function _authSigned(uint32 expectedSeqno) internal view {
        require(_isSignatureAuthEnabled, ERR_SIG_AUTH_DISABLED);
        require(msg.pubkey() == _publicKey, ERR_BAD_SIG);
        require(expectedSeqno == _seqno, ERR_REPLAY);
    }

    /// True iff some extension holds PERM_ENABLE_SIG_AUTH.
    function _hasRecoveryCapableExtension() internal view returns (bool) {
        uint256 len = _extensionList.length;
        for (uint256 i = 0; i < len; i++) {
            if ((_extensionPermissions[_extensionList[i]] & PERM_ENABLE_SIG_AUTH) != 0) {
                return true;
            }
        }
        return false;
    }

    /// One `Sent` per non-zero currency per action; native is not emitted.
    function _emitSentEvents(OutboundAction[] actions, address viaExtension) internal pure {
        for (uint i = 0; i < actions.length; i++) {
            uint128 shellAmt = actions[i].shellAmount;
            if (shellAmt > 0) {
                emit Sent{dest: _activityChannel(CURRENCIES_ID_SHELL)}(
                    CURRENCIES_ID_SHELL,
                    shellAmt,
                    actions[i].dest,
                    viaExtension
                );
            }
            optional(uint32, varuint32) cur = actions[i].extraCurrencies.min();
            while (cur.hasValue()) {
                (uint32 cid, varuint32 amt) = cur.get();
                emit Sent{dest: _activityChannel(cid)}(
                    cid,
                    uint128(amt),
                    actions[i].dest,
                    viaExtension
                );
                cur = actions[i].extraCurrencies.next(cid);
            }
        }
    }

    /// One transfer per action. `stateInit`, when set, deploys the dest.
    function _executeActions(OutboundAction[] actions) internal pure {
        for (uint i = 0; i < actions.length; i++) {
            OutboundAction action = actions[i];

            mapping(uint32 => varuint32) cc;
            if (action.shellAmount > 0) {
                cc[CURRENCIES_ID_SHELL] = varuint32(action.shellAmount);
            }
            optional(uint32, varuint32) cur = action.extraCurrencies.min();
            while (cur.hasValue()) {
                (uint32 cid, varuint32 amt) = cur.get();
                require(cid != CURRENCIES_ID_SHELL, ERR_USE_SHELL_AMOUNT);
                cc[cid] = amt;
                cur = action.extraCurrencies.next(cid);
            }

            if (action.stateInit.hasValue()) {
                action.dest.transfer({
                    value: varuint16(action.value),
                    currencies: cc,
                    flag: action.mode,
                    bounce: action.bounce,
                    body: action.body,
                    stateInit: action.stateInit.get()
                });
            } else {
                action.dest.transfer({
                    value: varuint16(action.value),
                    currencies: cc,
                    flag: action.mode,
                    bounce: action.bounce,
                    body: action.body
                });
            }
        }
    }
}
