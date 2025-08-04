// SPDX-License-Identifier: MIT

pragma solidity ^0.8.0;

import { ERC20Burnable, ERC20 } from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";

// This is considered an Exogenous, Decentralized, Anchored (pegged), Crypto Collateralized low volitility coin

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

/*
*@title Fcoin
*@author heavyw8t
*Colleteral: Exogenous (ETH & BTC)
*Minting: Algorithmic
*Relative Stability: Anchored to USD
*This is the contract meant to be governed by FcoinEngine. This contraxt is just the ER20
implementation of our stablecoin.
*/

contract FCoin is ERC20Burnable, Ownable {
    error FCoin__MustBeMoreThanZero();
    error FCoin__BurnAmountExceedsBalance();
    error FCoin__MintToZeroAddress();

    constructor() Ownable() ERC20("FCOIN", "FCO") { }

    function burn(uint256 _amount) public override onlyOwner {
        uint256 balance = balanceOf(msg.sender);
        if (_amount <= 0) {
            revert FCoin__MustBeMoreThanZero();
        }
        if (balance < _amount) {
            revert FCoin__BurnAmountExceedsBalance();
        }
        super.burn(_amount);
    }

    function mint(address _to, uint256 _amount) external onlyOwner returns (bool) {
        if (_to == address(0)) {
            revert FCoin__MintToZeroAddress();
        }
        if (_amount <= 0) {
            revert FCoin__MustBeMoreThanZero();
        }

        _mint(_to, _amount);
        return true;
    }
}
