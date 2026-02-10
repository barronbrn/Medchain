#!/bin/bash
# ============================================
# MedChain Chaincode Deployment Script
# Fabric 2.x Lifecycle
# ============================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHAINCODE_NAME="medrecords"
CHAINCODE_VERSION="1.0"
CHANNEL_NAME="medchannel"
SEQUENCE=1

# Path to chaincode source
CHAINCODE_PATH="$SCRIPT_DIR/../on-chain/hyperledger/chaincode"

echo "============================================"
echo "MedChain Chaincode Deployment"
echo "============================================"
echo "Chaincode: $CHAINCODE_NAME v$CHAINCODE_VERSION"
echo "Channel: $CHANNEL_NAME"
echo ""

# Check containers
if ! docker ps | grep -q "medchain-peer-org1"; then
    echo "❌ Fabric network not running. Run setup-fabric.sh first!"
    exit 1
fi

echo "Step 1: Packaging chaincode..."

# Create temp dir for chaincode
rm -rf /tmp/chaincode
mkdir -p /tmp/chaincode

# Copy chaincode to temp
cp -r "$CHAINCODE_PATH"/* /tmp/chaincode/

# Create go mod if not exists
if [ ! -f /tmp/chaincode/go.mod ]; then
    cat > /tmp/chaincode/go.mod << 'EOF'
module medrecords

go 1.21

require github.com/hyperledger/fabric-contract-api-go v1.2.1
EOF
fi

# Package using fabric-tools
docker run --rm \
    -v /tmp/chaincode:/chaincode \
    -v "$SCRIPT_DIR":/artifacts \
    -w /chaincode \
    hyperledger/fabric-tools:2.5 \
    sh -c "cd /chaincode && GO111MODULE=on go mod tidy && peer lifecycle chaincode package /artifacts/${CHAINCODE_NAME}.tar.gz --path . --lang golang --label ${CHAINCODE_NAME}_${CHAINCODE_VERSION}"

echo "✅ Chaincode packaged"

echo ""
echo "Step 2: Installing chaincode on Org1..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR":/artifacts \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode install /artifacts/${CHAINCODE_NAME}.tar.gz

echo "✅ Chaincode installed on Org1"

echo ""
echo "Step 3: Installing chaincode on Org2..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR":/artifacts \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode install /artifacts/${CHAINCODE_NAME}.tar.gz

echo "✅ Chaincode installed on Org2"

echo ""
echo "Step 4: Getting package ID..."
PACKAGE_ID=$(docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode queryinstalled 2>&1 | grep "${CHAINCODE_NAME}_${CHAINCODE_VERSION}" | sed 's/Package ID: //' | sed 's/, Label:.*//')

echo "Package ID: $PACKAGE_ID"

echo ""
echo "Step 5: Approving chaincode for Org1..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode approveformyorg -o orderer.example.com:7050 --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --package-id $PACKAGE_ID --sequence $SEQUENCE

echo "✅ Chaincode approved by Org1"

echo ""
echo "Step 6: Approving chaincode for Org2..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode approveformyorg -o orderer.example.com:7050 --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --package-id $PACKAGE_ID --sequence $SEQUENCE

echo "✅ Chaincode approved by Org2"

echo ""
echo "Step 7: Checking commit readiness..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode checkcommitreadiness --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --sequence $SEQUENCE

echo ""
echo "Step 8: Committing chaincode definition..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode commit -o orderer.example.com:7050 --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --sequence $SEQUENCE --peerAddresses peer0.org1.example.com:7051 --peerAddresses peer0.org2.example.com:9051

echo "✅ Chaincode committed"

echo ""
echo "Step 9: Verifying deployment..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/crypto-config":/crypto-config \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode querycommitted --channelID $CHANNEL_NAME --name $CHAINCODE_NAME

echo ""
echo "============================================"
echo "✅ Chaincode deployment complete!"
echo "============================================"
echo ""
echo "Chaincode: $CHAINCODE_NAME"
echo "Version: $CHAINCODE_VERSION"
echo "Channel: $CHANNEL_NAME"
echo ""
