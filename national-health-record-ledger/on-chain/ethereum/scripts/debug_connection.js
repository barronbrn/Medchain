const ethers = require('ethers');

async function main() {
    const url = "http://127.0.0.1:8545";
    console.log(`Connecting to ${url}...`);

    try {
        const provider = new ethers.JsonRpcProvider(url);

        // 1. Get Network
        const network = await provider.getNetwork();
        console.log("✅ Connected!");
        console.log("   Chain ID:", network.chainId.toString());

        // 2. Get Accounts
        const accounts = await provider.listAccounts();
        console.log("   Accounts found:", accounts.length);
        if (accounts.length > 0) {
            console.log("   Account[0]:", accounts[0].address);
        } else {
            console.warn("⚠️ No accounts found!");
        }

    } catch (e) {
        console.error("❌ Connection failed:", e.message);
        if (e.code) console.error("   Code:", e.code);
    }
}

main();
