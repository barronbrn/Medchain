
import { ethers } from 'ethers';

// Define the shape of the window object with ethereum provider (MetaMask injects this)
declare global {
  interface Window {
    ethereum?: any;
  }
}

// Contract Address - hardcoded to match the user's latest deployment
// If this changes again, we update here or use environment variables (VITE_ETH_CONTRACT_ADDRESS)
const CONTRACT_ADDRESS = "0x9631e3685ad0104397d5cA14C1Ce5f80326b0140";

// Simplified ABI for the 'anchorHash' function
const ANCHOR_ABI = [
  "function anchorHash(string memory recordId, string memory dataHash) public"
];

export const ethereumService = {

  // Connect to MetaMask and request account access
  connectWallet: async (): Promise<string> => {
    if (!window.ethereum) {
      throw new Error("MetaMask is not installed! Please install it to use this feature.");
    }

    try {
      // Create Ethers provider
      const provider = new ethers.BrowserProvider(window.ethereum);

      // Request access to accounts
      const accounts = await provider.send("eth_requestAccounts", []);

      if (accounts.length === 0) {
        throw new Error("No authorized account found");
      }

      return accounts[0]; // Return the first connected address
    } catch (error: any) {
      console.error("Wallet connection failed:", error);
      throw new Error(error.message || "Failed to connect wallet");
    }
  },

  // Anchor a record hash to the Ethereum blockchain
  anchorRecordHash: async (recordId: string, dataHash: string): Promise<string> => {
    if (!window.ethereum) throw new Error("Wallet not connected");

    try {
      const provider = new ethers.BrowserProvider(window.ethereum);
      const signer = await provider.getSigner();

      // Create contract instance connected to the signer
      const contract = new ethers.Contract(CONTRACT_ADDRESS, ANCHOR_ABI, signer);

      console.log(`Creating transaction for record ${recordId} with hash ${dataHash}...`);

      // Send the transaction
      const tx = await contract.anchorHash(recordId, dataHash);

      console.log("Transaction sent:", tx.hash);

      // Return the transaction hash immediately (no need to wait for confirmation for UI responsiveness)
      return tx.hash;
    } catch (error: any) {
      console.error("Anchoring failed:", error);
      throw new Error(error.reason || error.message || "Smart contract interaction failed");
    }
  }
};
