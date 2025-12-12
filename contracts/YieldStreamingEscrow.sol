// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title YieldStreamingEscrow
/// @notice Unique DeFi primitive: streams are funded into an ERC4626 vault.
///         Recipients claim *vested shares* over time, so the stream is naturally yield-boosted.
///         If cancelable, sender can cancel and receive unvested shares' value.
contract YieldStreamingEscrow is ReentrancyGuard {
    using SafeERC20 for IERC20;

    error ZeroAddress();
    error InvalidTime();
    error ZeroAmount();
    error NotSender();
    error NotRecipient();
    error NotCancelable();
    error AlreadyCanceled();
    error NothingToClaim();
    error AssetMismatch();

    event StreamCreated(
        uint256 indexed streamId,
        address indexed sender,
        address indexed recipient,
        address vault,
        address asset,
        uint256 depositedAssets,
        uint256 totalShares,
        uint64 start,
        uint64 end,
        bool cancelable
    );

    event Claimed(uint256 indexed streamId, address indexed recipient, uint256 sharesRedeemed, uint256 assetsReceived);
    event Canceled(uint256 indexed streamId, address indexed sender, uint256 sharesRedeemedToSender, uint256 assetsToSender);

    struct Stream {
        address sender;
        address recipient;
        IERC4626 vault;
        uint256 totalShares; // may shrink on cancel
        uint256 claimedShares;
        uint64 start;
        uint64 end;
        bool cancelable;
        bool canceled;
    }

    uint256 public nextStreamId = 1;
    mapping(uint256 => Stream) public streams;

    function createStream(
        IERC4626 vault,
        address recipient,
        uint256 assets,
        uint64 start,
        uint64 end,
        bool cancelable
    ) external nonReentrant returns (uint256 streamId) {
        if (address(vault) == address(0) || recipient == address(0)) revert ZeroAddress();
        if (assets == 0) revert ZeroAmount();
        if (end <= start || start == 0) revert InvalidTime();

        IERC20 asset = IERC20(vault.asset());

        // Pull assets from sender.
        asset.safeTransferFrom(msg.sender, address(this), assets);

        // Deposit into vault; escrow holds shares.
        asset.safeIncreaseAllowance(address(vault), assets);
        uint256 shares = vault.deposit(assets, address(this));

        streamId = nextStreamId++;
        streams[streamId] = Stream({
            sender: msg.sender,
            recipient: recipient,
            vault: vault,
            totalShares: shares,
            claimedShares: 0,
            start: start,
            end: end,
            cancelable: cancelable,
            canceled: false
        });

        emit StreamCreated(
            streamId,
            msg.sender,
            recipient,
            address(vault),
            address(asset),
            assets,
            shares,
            start,
            end,
            cancelable
        );
    }

    function vestedShares(uint256 streamId, uint64 timestamp) public view returns (uint256) {
        Stream memory s = streams[streamId];
        if (s.sender == address(0)) return 0;

        if (timestamp <= s.start) return 0;
        if (timestamp >= s.end) return s.totalShares;

        uint256 elapsed = uint256(timestamp - s.start);
        uint256 duration = uint256(s.end - s.start);
        return (s.totalShares * elapsed) / duration;
    }

    function claimableShares(uint256 streamId) public view returns (uint256) {
        Stream memory s = streams[streamId];
        uint256 vested = vestedShares(streamId, uint64(block.timestamp));
        if (vested <= s.claimedShares) return 0;
        return vested - s.claimedShares;
    }

    function previewClaimAssets(uint256 streamId) external view returns (uint256 assetsOut) {
        Stream memory s = streams[streamId];
        uint256 shares = claimableShares(streamId);
        if (shares == 0) return 0;
        return s.vault.previewRedeem(shares);
    }

    function claim(uint256 streamId) external nonReentrant returns (uint256 assetsOut) {
        Stream storage s = streams[streamId];
        if (s.sender == address(0)) revert ZeroAddress();
        if (msg.sender != s.recipient) revert NotRecipient();
        if (s.canceled) {
            // still claimable if vested, but we keep this check to prevent confusing state?
            // Allow claims after cancel: do not revert.
        }

        uint256 shares = _claimableShares(s);
        if (shares == 0) revert NothingToClaim();

        s.claimedShares += shares;
        assetsOut = s.vault.redeem(shares, s.recipient, address(this));

        emit Claimed(streamId, s.recipient, shares, assetsOut);
    }

    function cancel(uint256 streamId) external nonReentrant returns (uint256 assetsToSender) {
        Stream storage s = streams[streamId];
        if (s.sender == address(0)) revert ZeroAddress();
        if (msg.sender != s.sender) revert NotSender();
        if (!s.cancelable) revert NotCancelable();
        if (s.canceled) revert AlreadyCanceled();

        // Freeze vesting to "now" by shrinking totalShares to vestedSharesNow.
        uint256 vestedNow = vestedShares(streamId, uint64(block.timestamp));
        if (vestedNow > s.totalShares) vestedNow = s.totalShares;

        uint256 unvested = s.totalShares - vestedNow;
        s.totalShares = vestedNow;
        s.canceled = true;

        if (unvested == 0) {
            emit Canceled(streamId, s.sender, 0, 0);
            return 0;
        }

        assetsToSender = s.vault.redeem(unvested, s.sender, address(this));
        emit Canceled(streamId, s.sender, unvested, assetsToSender);
    }

    function _claimableShares(Stream storage s) internal view returns (uint256) {
        if (block.timestamp <= s.start) return 0;

        uint256 vested;
        if (block.timestamp >= s.end) {
            vested = s.totalShares;
        } else {
            uint256 elapsed = block.timestamp - uint256(s.start);
            uint256 duration = uint256(s.end - s.start);
            vested = (s.totalShares * elapsed) / duration;
        }

        if (vested <= s.claimedShares) return 0;
        return vested - s.claimedShares;
    }
}
