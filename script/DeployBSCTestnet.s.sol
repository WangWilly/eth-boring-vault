// SPDX-License-Identifier: SEL-1.0
pragma solidity 0.8.21;

import "forge-std/Script.sol";
import {BoringVault} from "src/base/BoringVault.sol";
import {AccountantWithRateProviders} from "src/base/Roles/AccountantWithRateProviders.sol";
import {TellerWithMultiAssetSupport} from "src/base/Roles/TellerWithMultiAssetSupport.sol";
import {ManagerWithMerkleVerification} from "src/base/Roles/ManagerWithMerkleVerification.sol";
import {RolesAuthority, Authority} from "@solmate/auth/authorities/RolesAuthority.sol";
import {ERC20} from "@solmate/tokens/ERC20.sol";

/**
 * @title  DeployBSCTestnet
 * @author Yuli Wang
 * @notice `source .env && forge script script/DeployBSCTestnet.s.sol --rpc-url $BNB_RPC_URL --broadcast --legacy`
 */
contract DeployBSCTestnet is Script {
    // BSC Testnet WBNB
    address public constant WBNB = 0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd;
    // Dummy Balancer Vault for Manager (not used if no flashloans)
    address public constant BALANCER_VAULT = 0x0000000000000000000000000000000000000001;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployerAddress = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // 1. Deploy BoringVault
        BoringVault vault = new BoringVault(
            deployerAddress,
            "Boring Vault BSC Testnet",
            "BV-BSC",
            18
        );
        console.log("BoringVault deployed at:", address(vault));

        // 2. Deploy Accountant
        // Payout address is deployer for now
        // Starting exchange rate 1.0 (1e18)
        // Allowed change upper/lower: 1.1 / 0.9 (approx, using 10000 base) -> 10% = 1000
        // Min update delay: 0 for testnet
        // Platform fee: 0
        // Performance fee: 0
        AccountantWithRateProviders accountant = new AccountantWithRateProviders(
            deployerAddress,
            address(vault),
            deployerAddress, // payout
            1e18, // starting exchange rate
            WBNB, // base asset
            1000, // allowed change upper (10%)
            1000, // allowed change lower (10%)
            0, // min update delay
            0, // platform fee
            0 // performance fee
        );
        console.log("Accountant deployed at:", address(accountant));

        // 3. Deploy Teller
        TellerWithMultiAssetSupport teller = new TellerWithMultiAssetSupport(
            deployerAddress,
            address(vault),
            address(accountant),
            WBNB
        );
        console.log("Teller deployed at:", address(teller));

        // 4. Deploy Manager
        ManagerWithMerkleVerification manager = new ManagerWithMerkleVerification(
            deployerAddress,
            address(vault),
            BALANCER_VAULT
        );
        console.log("Manager deployed at:", address(manager));

        // 5. Setup Permissions (RolesAuthority)
        // Create a RolesAuthority to manage permissions
        RolesAuthority rolesAuthority = new RolesAuthority(deployerAddress, Authority(address(0)));
        console.log("RolesAuthority deployed at:", address(rolesAuthority));

        // Set Authority on Vault, Teller, Manager, Accountant
        vault.setAuthority(rolesAuthority);
        teller.setAuthority(rolesAuthority);
        manager.setAuthority(rolesAuthority);
        accountant.setAuthority(rolesAuthority);

        // Configure Roles
        // Grant MINTER_ROLE to Teller
        // Grant BURNER_ROLE to Teller
        // Grant MANAGER_ROLE to Manager
        
        // Check BoringVault.sol for role definitions if they are public constants, 
        // but usually they are just hashed strings or specific bits in Solmate Auth?
        // Wait, BoringVault inherits Solmate Auth. 
        // Actually, BoringVault defines roles? No, it uses `requiresAuth` modifier.
        // We need to configure the RolesAuthority to allow specific calls.

        // Allow Teller to call enter/exit on Vault
        rolesAuthority.setRoleCapability(
            1, // TELLER_ROLE
            address(vault),
            BoringVault.enter.selector,
            true
        );
        rolesAuthority.setRoleCapability(
            1, // TELLER_ROLE
            address(vault),
            BoringVault.exit.selector,
            true
        );
        rolesAuthority.setUserRole(address(teller), 1, true);

        // Allow Manager to call manage on Vault
        rolesAuthority.setRoleCapability(
            2, // MANAGER_ROLE
            address(vault),
            bytes4(keccak256("manage(address,bytes,uint256)")),
            true
        );
        rolesAuthority.setUserRole(address(manager), 2, true);

        // Setup Teller Assets
        // Allow WBNB deposits
        teller.updateAssetData(
            ERC20(WBNB),
            true, // allow deposits
            true, // allow withdraws
            0 // share premium
        );

        vm.stopBroadcast();
    }
}
