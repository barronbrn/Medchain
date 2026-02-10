'use strict';

const { Wallets } = require('fabric-network');
const path = require('path');
const fs = require('fs');

const walletPath = path.join(__dirname, 'wallet');
const cryptoPath = path.join(__dirname, '..', '..', 'docker', 'crypto-config');

async function main() {
    try {
        console.log('📝 Setting up Fabric wallet with cryptogen identity...');

        // Create wallet directory if needed
        if (!fs.existsSync(walletPath)) {
            fs.mkdirSync(walletPath, { recursive: true });
        }

        const wallet = await Wallets.newFileSystemWallet(walletPath);

        // Check if already exists
        const existing = await wallet.get('appUser');
        if (existing) {
            console.log('✅ appUser identity already exists in wallet');
            const identities = await wallet.list();
            console.log('📂 Wallet contents:', identities);
            return;
        }

        // Path to Admin@org1 identity (from cryptogen)
        const adminMspPath = path.join(
            cryptoPath,
            'peerOrganizations',
            'org1.example.com',
            'users',
            'Admin@org1.example.com',
            'msp'
        );

        console.log('📁 Looking for identity at:', adminMspPath);

        if (!fs.existsSync(adminMspPath)) {
            console.log('❌ Admin MSP not found. Run setup-fabric.sh first!');
            process.exit(1);
        }

        // Read certificate
        const certPath = path.join(adminMspPath, 'signcerts');
        const certFiles = fs.readdirSync(certPath);
        const certFile = certFiles.find(f => f.endsWith('.pem') || f.endsWith('-cert.pem'));
        if (!certFile) {
            console.log('❌ Certificate not found in', certPath);
            process.exit(1);
        }
        const certificate = fs.readFileSync(path.join(certPath, certFile), 'utf8');
        console.log('✅ Certificate loaded:', certFile);

        // Read private key
        const keyPath = path.join(adminMspPath, 'keystore');
        const keyFiles = fs.readdirSync(keyPath);
        const keyFile = keyFiles.find(f => f.endsWith('_sk'));
        if (!keyFile) {
            console.log('❌ Private key not found in', keyPath);
            process.exit(1);
        }
        const privateKey = fs.readFileSync(path.join(keyPath, keyFile), 'utf8');
        console.log('✅ Private key loaded:', keyFile);

        // Create identity
        const identity = {
            credentials: {
                certificate: certificate,
                privateKey: privateKey,
            },
            mspId: 'Org1MSP',
            type: 'X.509',
        };

        // Import as appUser (admin identity with channel access)
        await wallet.put('appUser', identity);
        console.log('✅ appUser (Admin identity) imported to wallet');

        // Also import as admin
        await wallet.put('admin', identity);
        console.log('✅ admin identity imported to wallet');

        console.log('🎉 Wallet setup complete!');
        console.log('');
        const identities = await wallet.list();
        console.log('📂 Wallet contents:', identities);

    } catch (error) {
        console.error(`❌ Error: ${error.message}`);
        console.error(error.stack);
        process.exit(1);
    }
}

main();
