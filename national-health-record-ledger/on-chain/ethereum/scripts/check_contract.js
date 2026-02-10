const ethers = require('ethers');

async function main() {
    const provider = new ethers.JsonRpcProvider("http://localhost:8545");
    const address = "0x7b9B7E41B3DdbE8C2570bB75C0197d50f9eBC595";

    try {
        const code = await provider.getCode(address);
        console.log(`Code at ${address}:`, code);
        if (code === '0x') {
            console.log("⚠️ NO CODE found at this address. Contract is missing.");
        } else {
            console.log("✅ Code found. Contract exists.");
        }
    } catch (e) {
        console.error("Error connecting:", e.message);
    }
}

main();
