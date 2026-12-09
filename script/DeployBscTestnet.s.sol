// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {DeployGenesisLocal} from "./DeployGenesisLocal.s.sol";

/// @notice Test-only Genesis with freely mintable 18-decimal assets, mock feeds, inventory and pool.
contract DeployBscTestnet is DeployGenesisLocal {
    function _bscProfile() internal pure override returns (bool) {
        return true;
    }

    function run() external override returns (CoreDeployment memory, PeripheryDeployment memory) {
        require(block.chainid == 97 || block.chainid == 31337, "requires BSC testnet or local Anvil");
        (CoreDeployment memory c, PeripheryDeployment memory p) = _runFixture(vm.envAddress("BSC_TEST_DEPLOYER"));
        if (vm.envOr("BSC_WRITE_MANIFEST", false)) {
            string memory key = "bscTestFixture";
            vm.serializeString(key, "profile", "BSC-TEST-FIXTURE");
            vm.serializeUint(key, "chainId", block.chainid);
            vm.serializeAddress(key, "underlying", address(c.underlying));
            vm.serializeAddress(key, "usd", address(p.usd));
            vm.serializeAddress(key, "perpSr", address(c.perpSr));
            vm.serializeAddress(key, "perpJr", address(c.perpJr));
            vm.serializeAddress(key, "controller", address(c.controller));
            vm.serializeAddress(key, "srVault", address(p.srVault));
            vm.serializeAddress(key, "jrVault", address(p.jrVault));
            vm.serializeAddress(key, "usdVault", address(p.usdVault));
            vm.serializeAddress(key, "dexStrategy", address(p.dexStrategy));
            string memory manifest = vm.serializeAddress(key, "pairRouter", address(p.pairRouter));
            vm.writeJson(manifest, "out/bsc-test-manifest.json");
        }
        return (c, p);
    }
}
