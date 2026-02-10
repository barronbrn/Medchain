const hre = require("hardhat");

async function main() {
    const [admin] = await hre.ethers.getSigners();
    console.log("Registering Admin as Hospital...");
    console.log("Admin Address:", admin.address);

    const contractAddress = "0x9631e3685ad0104397d5cA14C1Ce5f80326b0140";
    const MedicalAnchor = await hre.ethers.getContractFactory("MedicalAnchor");
    const contract = MedicalAnchor.attach(contractAddress);

    try {
        const tx = await contract.registerHospital(
            admin.address,
            "ADMIN-HOSPITAL",
            "Admin Hospital (Dev)"
        );
        console.log("Transaction sent:", tx.hash);
        await tx.wait();
        console.log("✅ Admin registered successfully!");
    } catch (error) {
        console.error("Error registering:", error.message);
    }
}

main()
    .then(() => process.exit(0))
    .catch((error) => {
        console.error(error);
        process.exit(1);
    });
