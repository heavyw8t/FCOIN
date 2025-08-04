//SPDX-License-Identifier: MIT

pragma solidity ^0.8.18;

import { Test } from "forge-std/Test.sol";
import { FCOEngine } from "../../src/FCOEngine.sol";
import { FCoin } from "../../src/Fcoin.sol";
import { DeployFOC } from "../../script/DeployFOC.s.sol";
import { HelperConfig } from "../../script/HelperConfig.s.sol";
import { ERC20Mock } from "@openzeppelin/contracts/mocks/ERC20Mock.sol";

contract TestFCOEngine is Test {
    FCOEngine fcoEngine;
    FCoin fcoin;
    DeployFOC deployer;
    HelperConfig config;
    address ethUsdPriceFeed;
    address btcUsdPriceFeed;
    address weth;

    address public USER = makeAddr("user");
    uint256 public constant AMOUNT_COLLATERAL = 10e18;
    uint256 public constant STARTING_ERC20_Balance = 10e18;

    function setUp() public {
        deployer = new DeployFOC();
        (fcoin, fcoEngine, config) = deployer.run();
        (ethUsdPriceFeed, btcUsdPriceFeed, weth,,) = config.activeNetworkConfig();

        ERC20Mock(weth).mint(USER, STARTING_ERC20_Balance);
    }

    /// Constructor Tests ///
    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function testRevertsIfTokenLengthDoesntMatchPriceFeeds() public {
        tokenAddresses.push(weth);
        priceFeedAddresses.push(ethUsdPriceFeed);
        priceFeedAddresses.push(btcUsdPriceFeed);

        vm.expectRevert(FCOEngine.FCOEngine__TokenAddressesAndPriceFeedAdressesMustBeSameLength.selector);
        new FCOEngine(tokenAddresses, priceFeedAddresses, address(fcoin));
    }

    /// Price Feed Tests ///

    function testGetUsdValue() public {
        uint256 ethAmount = 15e18;
        uint256 expected = 30_000e18;
        uint256 actuelUsd = fcoEngine.getUsdValue(weth, ethAmount);
        assertEq(actuelUsd, expected);
    }

    function testGetTokenAmountFromUsd() public {
        uint256 expectedWeth = 0.05 ether;
        uint256 amountWeth = fcoEngine.getTokenAmountFromUsd(weth, 100 ether);
        assertEq(amountWeth, expectedWeth);
    }

    /// Collateral Tests ///

    function testRevertsIfNoCollateral() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(fcoEngine), AMOUNT_COLLATERAL);

        vm.expectRevert(FCOEngine.FCOEngine__MustBeMoreThanZero.selector);
        fcoEngine.depositCollateral(weth, 0);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock randToken = new ERC20Mock("RAN", "RAN", USER, AMOUNT_COLLATERAL);
        vm.startPrank(USER);
        vm.expectRevert(FCOEngine.FCOEngine__TokenNotSupported.selector);
        fcoEngine.depositCollateral(address(randToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    modifier depositedCollateral() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(fcoEngine), AMOUNT_COLLATERAL);
        fcoEngine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    function testCanDepositedCollateralAndGetAccountInfo() public depositedCollateral {
        (uint256 totalFcoinMinted, uint256 collateralValueInUsd) = fcoEngine.getAccountInformation(USER);
        uint256 expectedDepositedAmount = fcoEngine.getTokenAmountFromUsd(weth, collateralValueInUsd);
        assertEq(totalFcoinMinted, 0);
        assertEq(expectedDepositedAmount, AMOUNT_COLLATERAL);
    }
}
