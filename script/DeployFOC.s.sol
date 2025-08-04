// SPDX-License-Identifier: MIT

pragma solidity ^0.8.18;

import { Script } from "forge-std/Script.sol";
import { FCoin } from "../src/Fcoin.sol";
import { FCOEngine } from "../src/FCOEngine.sol";
import { HelperConfig } from "./HelperConfig.s.sol";

contract DeployFOC is Script {
    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function run() external returns (FCoin, FCOEngine, HelperConfig) {
        HelperConfig config = new HelperConfig();
        (address wethUsdPriceFeed, address wbtcUsdPriceFeed, address wethtoken, address wbtctoken, uint256 deployerKey)
        = config.activeNetworkConfig();

        tokenAddresses = [wethtoken, wbtctoken];
        priceFeedAddresses = [wethUsdPriceFeed, wbtcUsdPriceFeed];

        vm.startBroadcast(deployerKey);
        FCoin fcoin = new FCoin();
        FCOEngine fcoEngine = new FCOEngine(tokenAddresses, priceFeedAddresses, address(fcoin));
        fcoin.transferOwnership(address(fcoEngine));
        vm.stopBroadcast();
        return (fcoin, fcoEngine, config);
    }
}
