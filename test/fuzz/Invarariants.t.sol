// SPDX-License-Identifier: MIT

pragma solidity ^0.8.0;

import { Test } from "forge-std/Test.sol";
import { console } from "forge-std/console.sol";
import { StdInvariant } from "forge-std/StdInvariant.sol";
import { DeployFOC } from "../../script/DeployFOC.s.sol";
import { FCOEngine } from "../../src/FCOEngine.sol";
import { FCoin } from "../../src/Fcoin.sol";
import { HelperConfig } from "../../script/HelperConfig.s.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { Handler } from "./Handler.t.sol";

contract InvariantsTest is StdInvariant, Test {
    DeployFOC deployer;
    FCOEngine engine;
    FCoin fcoin;
    HelperConfig helper;
    Handler handler;
    address weth;
    address wbtc;

    function setUp() external {
        deployer = new DeployFOC();
        (fcoin, engine, helper) = deployer.run();
        (,, weth, wbtc,) = helper.activeNetworkConfig();
        handler = new Handler(engine, fcoin);
        targetContract(address(handler));
    }

    function invariant_ProtocolMustHaveMoreValueThanTotalSupply() public view {
        uint256 totalSupply = fcoin.totalSupply();
        uint256 totalWethInContract = IERC20(weth).balanceOf(address(fcoin));
        uint256 totalWbtcInContract = IERC20(wbtc).balanceOf(address(fcoin));
        uint256 wethValue = engine.getUsdValue(weth, totalWethInContract);
        uint256 wbtcValue = engine.getUsdValue(wbtc, totalWbtcInContract);

        console.log("totalSupply: ", totalSupply);
        console.log("wethValue: ", totalWethInContract);
        console.log("wbtcValue: ", totalWbtcInContract);
        console.log("Times Mint Called", handler.timesMintIsCalled());

        assert(wethValue + wbtcValue >= totalSupply);
    }

    function invarant_gettersShouldNotRevert() public {
        engine.getUsdValue(address(weth), 100);
        engine.getCollateralTokens();
        engine.getAccountInformation(address(this));
        engine.getCollateralBalanceOfUser(address(this), address(this));
        engine.getAccountCollateralValue(address(this));
        engine.getTokenAmountFromUsd(address(weth), 100);
    }
}
