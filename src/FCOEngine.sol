// SPDX-License-Identifier: MIT

// Layout of Contract:
// version
// imports
// interfaces, libraries, contracts
// errors
// Type declarations
// State variables
// Events
// Modifiers
// Functions

// Layout of Functions:
// constructor
// receive function (if exists)
// fallback function (if exists)
// external
// public
// internal
// private
// view & pure functions

pragma solidity ^0.8.0;

import { FCoin } from "./Fcoin.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import { IERC20 } from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import { AggregatorV3Interface } from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import { OracleLib } from "./libraries/OracleLib.sol";

/*
 * @title FCOEngine
 * @author heavyw8t
 *
 * The system is designed to be as minimal as possible, and have the tokens maintain a 1 token == $1 peg at all times.
 * This is a stablecoin with the properties:
 * - Exogenously Collateralized
 * - Dollar Pegged
 * - Algorithmically Stable
 *
 * It is similar to DAI if DAI had no governance, no fees, and was backed by only WETH and WBTC.
 *
 * The Fcoin system should always be "overcollateralized". At no point, should the value of
 * all collateral < the $ backed value of all the FCO.
 *
 * @notice This contract is the core of the FCO system. It handles all the logic
 * for minting and redeeming DSC, as well as depositing and withdrawing collateral.
 * @notice This contract is based on the MakerDAO DSS system
 */

contract FCOEngine is ReentrancyGuard {
    /// Errors ///
    error FCOEngine__MustBeMoreThanZero();
    error FCOEngine__TokenAddressesAndPriceFeedAdressesMustBeSameLength();
    error FCOEngine__TokenNotSupported();
    error FCOEngine__TransferFailed();
    error FCOENgine__BreaksHealthFactor(uint256 healthFactor);
    error FCOEngine__MintFailed();
    error FCOEngine__HealthFactorIsNotBelowThreshold();
    error FCOEngine__HealthFactorNotImproved();

    /// Type ///

    using OracleLib for AggregatorV3Interface;

    /// State Variables ///
    mapping(address => address) private s_priceFeeds; // Mapping of token address to price feed address
    mapping(address user => mapping(address token => uint256 amount)) private s_collateralDeposited; // Mapping of user
    mapping(address user => uint256 amountFcoinMinted) private s_fcoinMinted; // Mapping of user to amount of mitned FCO
    address[] private s_collateralTokens;
    FCoin private i_fco;
    uint256 private constant ADDITIONAL_FEED_PRECISION = 1e10;
    uint256 private constant PRECISION = 1e18;
    uint256 private constant LIQUIDATION_THRESHOLD = 50;
    uint256 private constant LIQUIDATION_PRECISION = 100;
    uint256 private constant MIN_HEALTH_FACTOR = 1;
    uint256 private constant LIQUIDATOR_BONUS = 10;

    /// Events ///
    event CollateralDeposited(address indexed user, address indexed token, uint256 amount);
    event CollateralRedeemed(
        address indexed redeemedFrom, address indexed redeemedTo, address indexed token, uint256 amount
    );

    /// Modifiers ///
    modifier moreThanZero(uint256 _amount) {
        if (_amount <= 0) {
            revert FCOEngine__MustBeMoreThanZero();
        }
        _;
    }

    modifier isAllowedToken(address _token) {
        if (s_priceFeeds[_token] == address(0)) {
            revert FCOEngine__TokenNotSupported();
        }
        _;
    }

    /// Functions ///
    constructor(address[] memory tokenAdresses, address[] memory priceFeedAdresses, address fcoAdress) {
        //USD price Feeds
        if (tokenAdresses.length != priceFeedAdresses.length) {
            revert FCOEngine__TokenAddressesAndPriceFeedAdressesMustBeSameLength();
        }
        for (uint256 i = 0; i < tokenAdresses.length; i++) {
            s_priceFeeds[tokenAdresses[i]] = priceFeedAdresses[i];
            s_collateralTokens.push(tokenAdresses[i]);
        }
        i_fco = FCoin(fcoAdress);
    }

    /// External Functions ///
    /*
     * @notice This function allows the user to deposit collateral and mint Fcoin
     * @param tokenCollateralAddress The address of the token to be deposited as collateral
     * @param amountCollateral The amount of collateral to be deposited
     * @param amountFcoToMint The amount of Fcoin to be minted
     * @notice this function will deposit the collateral and mint the Fcoin with one call
     */
    function depositCollateralAndMintFcoin(
        address tokenCollateralAddress,
        uint256 amountCollateral,
        uint256 amountFcoToMint
    )
        external
    {
        depositCollateral(tokenCollateralAddress, amountCollateral);
        mintFcoin(amountFcoToMint);
    }

    /*
     * @notice This function allows the user to deposit collateral into the system
     * @param tokenCollateralAdress The address of the token to be deposited as collateral
     * @param amountCollateral The amount of collateral to be deposited
     */

    function depositCollateral(
        address tokenCollateralAdress,
        uint256 amountCollateral
    )
        public
        moreThanZero(amountCollateral)
        isAllowedToken(tokenCollateralAdress)
        nonReentrant
    {
        s_collateralDeposited[msg.sender][tokenCollateralAdress] += amountCollateral;
        emit CollateralDeposited(msg.sender, tokenCollateralAdress, amountCollateral);
        bool sucess = IERC20(tokenCollateralAdress).transferFrom(msg.sender, address(this), amountCollateral);
        if (!sucess) {
            revert FCOEngine__TransferFailed();
        }
    }

    function redeemColleteral(
        address tokenCollateralAddress,
        uint256 amountCollateral
    )
        public
        moreThanZero(amountCollateral)
        nonReentrant
    {
        _redeemCollateral(tokenCollateralAddress, amountCollateral, msg.sender, msg.sender);
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    function redeemCollateralForFcoin(
        address tokenCollateralAddress,
        uint256 amountCollateral,
        uint256 amountFcoinToBurc
    )
        external
    {
        burnFcoin(amountFcoinToBurc);
        redeemColleteral(tokenCollateralAddress, amountCollateral);
    }
    /*
     * @param amountFcointoMint The amount of Fcoin to be minted
     * @notice This function allows the user to mint Fcoin if they have enough collateral
     */

    function mintFcoin(uint256 amountFcointoMint) public moreThanZero(amountFcointoMint) nonReentrant {
        s_fcoinMinted[msg.sender] += amountFcointoMint;
        _revertIfHealthFactorIsBroken(msg.sender);
        bool minted = i_fco.mint(msg.sender, amountFcointoMint);
        if (!minted) {
            revert FCOEngine__MintFailed();
        }
    }

    function burnFcoin(uint256 amount) public moreThanZero(amount) {
        _burnFcoin(amount, msg.sender, msg.sender);
    }

    /*
    * @notice This function allows liquidators to liquidate a user's position if their health factor is below the
    threshold e.g. their collateral value is less than 150% of their debt
        * @param collateral The address of the collateral token
        * @param user The address of the user to be liquidated
        * @param debtToCover The amount of fcoin to be burned to increase the health factor
        * @ you can partially liquidate the user's position
        */

    function liquidate(
        address collateral,
        address user,
        uint256 debtToCover
    )
        external
        moreThanZero(debtToCover)
        nonReentrant
    {
        uint256 startingUserHealthFactor = _healthFactor(user);
        if (startingUserHealthFactor >= MIN_HEALTH_FACTOR) {
            revert FCOEngine__HealthFactorIsNotBelowThreshold();
        }
        uint256 tokenAmountFromDebtCovered = getTokenAmountFromUsd(collateral, debtToCover);
        uint256 bonusCollateral = (tokenAmountFromDebtCovered * LIQUIDATOR_BONUS) / LIQUIDATION_PRECISION;
        uint256 totalCollateral = tokenAmountFromDebtCovered + bonusCollateral;
        _redeemCollateral(collateral, totalCollateral, user, msg.sender);
        _burnFcoin(debtToCover, user, msg.sender);

        uint256 endingUserHealthFactor = _healthFactor(user);
        if (endingUserHealthFactor <= startingUserHealthFactor) {
            revert FCOEngine__HealthFactorNotImproved();
        }
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    function getHealthFactor() external { }

    /// Private & Internal View Functions ///

    function _getUsdValue(address token, uint256 amount) private view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeed.stalePriceCheck();
        return ((uint256(price) * ADDITIONAL_FEED_PRECISION) * amount) / PRECISION;
    }

    function _burnFcoin(uint256 amountToBurn, address onBehalfOf, address fcoinFrom) private {
        s_fcoinMinted[onBehalfOf] -= amountToBurn;
        bool success = i_fco.transferFrom(fcoinFrom, address(this), amountToBurn);
        if (!success) {
            revert FCOEngine__TransferFailed();
        }
        i_fco.burn(amountToBurn);
    }

    function _redeemCollateral(
        address tokenCollateralAddress,
        uint256 amountCollateral,
        address from,
        address to
    )
        private
    {
        s_collateralDeposited[msg.sender][tokenCollateralAddress] -= amountCollateral;
        emit CollateralRedeemed(from, to, tokenCollateralAddress, amountCollateral);
        bool sucess = IERC20(tokenCollateralAddress).transfer(to, amountCollateral);
        if (!sucess) {
            revert FCOEngine__TransferFailed();
        }
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    function _getAccountInformation(address user)
        private
        view
        returns (uint256 totalFcoMinted, uint256 collateralValueInUsd)
    {
        totalFcoMinted = s_fcoinMinted[user];
        collateralValueInUsd = getAccountCollateralValue(user);
    }

    function _healthFactor(address user) private view returns (uint256) {
        // total FCO minted
        // total collateral deposited
        if (s_fcoinMinted[user] == 0) {
            return type(uint256).max;
        }
        (uint256 totalFcoMinted, uint256 collateralValueInUsd) = _getAccountInformation(user);
        uint256 collateralAdjustedForThreshold = (collateralValueInUsd * LIQUIDATION_THRESHOLD) / LIQUIDATION_PRECISION;
        return (collateralAdjustedForThreshold * PRECISION) / totalFcoMinted;
    }

    function _revertIfHealthFactorIsBroken(address user) internal view {
        uint256 userhealthFactor = _healthFactor(user);
        if (userhealthFactor < MIN_HEALTH_FACTOR) {
            revert FCOENgine__BreaksHealthFactor(userhealthFactor);
        }
    }

    /// Public and External View Functions ///

    function getAccountInformation(address user)
        external
        view
        returns (uint256 totalFcoinMinted, uint256 collateralValueInUsd)
    {
        return _getAccountInformation(user);
    }

    function getTokenAmountFromUsd(address token, uint256 amountInWei) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeed.stalePriceCheck();
        return ((amountInWei * PRECISION) / uint256(price)) / ADDITIONAL_FEED_PRECISION;
    }

    function getAccountCollateralValue(address user) public view returns (uint256 totalCollateralValueInUsd) {
        for (uint256 i = 0; i < s_collateralTokens.length; i++) {
            address token = s_collateralTokens[i];
            uint256 amount = s_collateralDeposited[user][token];
            totalCollateralValueInUsd += _getUsdValue(token, amount);
        }
        return totalCollateralValueInUsd;
    }

    function getUsdValue(address token, uint256 amount) external view returns (uint256) {
        return _getUsdValue(token, amount);
    }

    function getCollateralBalanceOfUser(address user, address token) external view returns (uint256) {
        return s_collateralDeposited[user][token];
    }

    function getCollateralTokens() external view returns (address[] memory) {
        return s_collateralTokens;
    }

    function getCollateralTokenPriceFeed(address token) external view returns (address) {
        return s_priceFeeds[token];
    }
}
