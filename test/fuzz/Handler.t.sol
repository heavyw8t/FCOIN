// SPDX-License-Identifier: MIT

pragma solidity ^0.8.0;

import { Test } from "forge-std/Test.sol";
import { console } from "forge-std/console.sol";
import { FCOEngine } from "../../src/FCOEngine.sol";
import { FCoin } from "../../src/Fcoin.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";
import { MockV3Aggregator } from "../mocks/MockV3Aggregator.sol";

contract Handler is Test {
    FCOEngine fcoEngine;
    FCoin fCoin;

    ERC20Mock weth;
    ERC20Mock wbtc;
    uint256 public timesMintIsCalled;
    address[] public usersWithCollateralDeposited;
    MockV3Aggregator public ethUsdPriceFeed;

    uint256 MAX_DEPOSIT_SIZE = type(uint96).max;

    constructor(FCOEngine _fcoEngine, FCoin _fCoin) {
        fcoEngine = _fcoEngine;
        fCoin = _fCoin;

        address[] memory collateralTokens = fcoEngine.getCollateralTokens();
        weth = ERC20Mock(collateralTokens[0]);
        wbtc = ERC20Mock(collateralTokens[1]);
        console.log("weth: ", address(weth));
        console.log("wbtc: ", address(wbtc));

        ethUsdPriceFeed = MockV3Aggregator(fcoEngine.getCollateralTokenPriceFeed((address(weth))));
    }
    // this function causes a revert when tested becuase the wrong parameters (address, uint256) are passed instead of
    // (uint256, uint256) for some reason i cant figure out

    function depositCollateral(uint256 collateralSeed, uint256 amountCollateral) public {
        ERC20Mock collateral = _getCollateralFromSeed(collateralSeed);
        console.log("collateral: ", address(collateral));
        amountCollateral = bound(amountCollateral, 1, MAX_DEPOSIT_SIZE);
        vm.prank(msg.sender);
        collateral.mint(msg.sender, amountCollateral);
        collateral.approve(address(fcoEngine), amountCollateral);
        fcoEngine.depositCollateral(address(collateral), amountCollateral);
        vm.stopPrank();
        usersWithCollateralDeposited.push(msg.sender);
    }

    function mintFcoin(uint256 amountFcoin, uint256 addressSeed) public {
        if (usersWithCollateralDeposited.length == 0) {
            return;
        }
        address sender = usersWithCollateralDeposited[addressSeed % usersWithCollateralDeposited.length];
        (uint256 totalFcoinMinted, uint256 collateralValueinUsd) = fcoEngine.getAccountInformation(sender);

        int256 maxFcoinToMint = (int256(collateralValueinUsd) / 2) - int256(totalFcoinMinted);
        if (maxFcoinToMint < 0) {
            return;
        }
        amountFcoin = bound(amountFcoin, 0, uint256(maxFcoinToMint));
        if (amountFcoin == 0) {
            return;
        }

        vm.startPrank(sender);
        fcoEngine.mintFcoin(amountFcoin);

        vm.stopPrank();
        timesMintIsCalled++;
    }

    function redeemCollateralFromSeed(uint256 collateralSeed, uint256 amountCollateral) public {
        ERC20Mock collateral = _getCollateralFromSeed(collateralSeed);
        uint256 maxCollateralToRedeem = fcoEngine.getCollateralBalanceOfUser(address(collateral), msg.sender);
        amountCollateral = bound(amountCollateral, 0, maxCollateralToRedeem);
        if (amountCollateral == 0) {
            return;
        }
        fcoEngine.redeemColleteral(address(collateral), amountCollateral);
    }

    function updateCollateralPrice(uint96 newPrice) public {
        int256 newPriceInt = int256(uint256(newPrice));
        ethUsdPriceFeed.updateAnswer(newPriceInt);
    }

    function _getCollateralFromSeed(uint256 collateralSeed) private view returns (ERC20Mock) {
        if (collateralSeed % 2 == 0) {
            return weth;
        }
        return wbtc;
    }
}
