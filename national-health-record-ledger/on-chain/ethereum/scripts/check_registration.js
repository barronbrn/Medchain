const ethers = require('ethers');

async function main() {
    const provider = new ethers.JsonRpcProvider("http://127.0.0.1:8545");
    const contractAddress = "0x9631e3685ad0104397d5cA14C1Ce5f80326b0140";

    // ABI for isHospitalRegistered
    const abi = [
        "function isHospitalRegistered(address _address) public view returns (bool)",
        "function hospitals(address) public view returns (string, string, bool, uint256)"
    ];

    const contract = new ethers.Contract(contractAddress, abi, provider);

    const account0 = "0x963b29f3b6188A014c24341D88CC69140A0ab5c1";

    console.log(`Checking registration for ${account0}...`);

    try {
        const isReg = await contract.isHospitalRegistered(account0);
        console.log(`Is Registered: ${isReg}`);

        if (isReg) {
            const info = await contract.hospitals(account0);
            console.log("Info:", info);
        } else {
            console.log("❌ Account 0 is NOT a registered hospital.");
            console.log("   (This explains the revert if you are trying to anchor with this account)");
        }
    } catch (e) {
        console.error("Error:", e.message);
    }
}

main();
