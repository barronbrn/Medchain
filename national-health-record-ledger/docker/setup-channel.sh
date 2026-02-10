#!/bin/bash
# ============================================
# MedChain Channel & Chaincode Setup Script
# ============================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHANNEL_NAME="medchannel"

echo "============================================"
echo "MedChain Channel & Chaincode Setup"
echo "============================================"

# Wait for containers to be ready
echo ""
echo "Step 1: Waiting for containers to be ready..."
sleep 3

# Check if containers are running
if ! docker ps | grep -q "medchain-peer-org1"; then
    echo "❌ medchain-peer-org1 is not running"
    echo "Please run: docker-compose up -d"
    exit 1
fi

echo "✅ Containers are running"

echo ""
echo "Step 2: Creating channel using fabric-tools..."

# Use fabric-tools container to create channel with proper admin context
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/channel-artifacts:/channel-artifacts" \
    -v "$SCRIPT_DIR/crypto-config:/crypto-config" \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel create -o orderer.example.com:7050 -c $CHANNEL_NAME -f /channel-artifacts/medchannel.tx --outputBlock /channel-artifacts/${CHANNEL_NAME}.block

echo "✅ Channel created"

echo ""
echo "Step 3: Joining Org1 peer to channel..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/channel-artifacts:/channel-artifacts" \
    -v "$SCRIPT_DIR/crypto-config:/crypto-config" \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel join -b /channel-artifacts/${CHANNEL_NAME}.block

echo "✅ Org1 peer joined channel"

echo ""
echo "Step 4: Joining Org2 peer to channel..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/channel-artifacts:/channel-artifacts" \
    -v "$SCRIPT_DIR/crypto-config:/crypto-config" \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel join -b /channel-artifacts/${CHANNEL_NAME}.block

echo "✅ Org2 peer joined channel"

echo ""
echo "Step 5: Updating anchor peers for Org1..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/channel-artifacts:/channel-artifacts" \
    -v "$SCRIPT_DIR/crypto-config:/crypto-config" \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel update -o orderer.example.com:7050 -c $CHANNEL_NAME -f /channel-artifacts/Org1MSPanchors.tx

echo "✅ Org1 anchor peer updated"

echo ""
echo "Step 6: Updating anchor peers for Org2..."
docker run --rm \
    --network docker_medchain-network \
    -v "$SCRIPT_DIR/channel-artifacts:/channel-artifacts" \
    -v "$SCRIPT_DIR/crypto-config:/crypto-config" \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel update -o orderer.example.com:7050 -c $CHANNEL_NAME -f /channel-artifacts/Org2MSPanchors.tx

echo "✅ Org2 anchor peer updated"

echo ""
echo "============================================"
echo "✅ Channel setup complete!"
echo "============================================"
echo ""
echo "Channel: $CHANNEL_NAME"
echo "Peers joined: peer0.org1.example.com, peer0.org2.example.com"
echo ""
echo "Verify with:"
echo "  docker exec medchain-peer-org1 peer channel list"
echo ""
