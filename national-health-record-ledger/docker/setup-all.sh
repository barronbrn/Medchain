#!/bin/bash
# ============================================
# MedChain Complete Fabric Network Setup
# All-in-one: crypto, genesis, containers,
#   channel, chaincode
# ============================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHANNEL_NAME="medchannel"
CHAINCODE_NAME="medrecords"
CHAINCODE_VERSION="1.0"
CHAINCODE_PATH="$SCRIPT_DIR/../on-chain/hyperledger/chaincode"

echo "============================================"
echo "🏥 MedChain Complete Fabric Network Setup"
echo "============================================"
echo ""

# Helper function to run fabric-tools commands
run_fabric_tools() {
    docker run --rm \
        --network docker_medchain-network \
        -v "${SCRIPT_DIR}/channel-artifacts:/channel-artifacts" \
        -v "${SCRIPT_DIR}/crypto-config:/crypto-config" \
        "$@"
}

# ==========================================
# STEP 1: Clean up everything
# ==========================================
echo "🧹 Step 1: Cleaning up old network..."
cd "$SCRIPT_DIR"
docker-compose down -v --remove-orphans 2>/dev/null || true
docker network prune -f 2>/dev/null || true

# Remove old chaincode containers
docker rm -f $(docker ps -aq --filter "name=dev-peer") 2>/dev/null || true
docker rmi -f $(docker images -q --filter "reference=dev-peer*") 2>/dev/null || true

echo "✅ Cleanup complete"

# ==========================================
# STEP 2: Generate crypto materials
# ==========================================
echo ""
echo "🔐 Step 2: Generating crypto materials..."

# Create configs
cat > "$SCRIPT_DIR/crypto-config.yaml" << 'EOF'
OrdererOrgs:
  - Name: Orderer
    Domain: example.com
    EnableNodeOUs: true
    Specs:
      - Hostname: orderer
        SANS:
          - localhost
          - 127.0.0.1

PeerOrgs:
  - Name: Org1
    Domain: org1.example.com
    EnableNodeOUs: true
    Template:
      Count: 1
      SANS:
        - localhost
        - 127.0.0.1
    Users:
      Count: 1
      
  - Name: Org2
    Domain: org2.example.com
    EnableNodeOUs: true
    Template:
      Count: 1
      SANS:
        - localhost
        - 127.0.0.1
    Users:
      Count: 1
EOF

cat > "$SCRIPT_DIR/configtx.yaml" << 'EOF'
Organizations:
  - &OrdererOrg
    Name: OrdererOrg
    ID: OrdererMSP
    MSPDir: crypto-config/ordererOrganizations/example.com/msp
    Policies:
      Readers:
        Type: Signature
        Rule: "OR('OrdererMSP.member')"
      Writers:
        Type: Signature
        Rule: "OR('OrdererMSP.member')"
      Admins:
        Type: Signature
        Rule: "OR('OrdererMSP.admin')"

  - &Org1
    Name: Org1MSP
    ID: Org1MSP
    MSPDir: crypto-config/peerOrganizations/org1.example.com/msp
    Policies:
      Readers:
        Type: Signature
        Rule: "OR('Org1MSP.admin', 'Org1MSP.peer', 'Org1MSP.client')"
      Writers:
        Type: Signature
        Rule: "OR('Org1MSP.admin', 'Org1MSP.client')"
      Admins:
        Type: Signature
        Rule: "OR('Org1MSP.admin')"
      Endorsement:
        Type: Signature
        Rule: "OR('Org1MSP.peer')"
    AnchorPeers:
      - Host: peer0.org1.example.com
        Port: 7051

  - &Org2
    Name: Org2MSP
    ID: Org2MSP
    MSPDir: crypto-config/peerOrganizations/org2.example.com/msp
    Policies:
      Readers:
        Type: Signature
        Rule: "OR('Org2MSP.admin', 'Org2MSP.peer', 'Org2MSP.client')"
      Writers:
        Type: Signature
        Rule: "OR('Org2MSP.admin', 'Org2MSP.client')"
      Admins:
        Type: Signature
        Rule: "OR('Org2MSP.admin')"
      Endorsement:
        Type: Signature
        Rule: "OR('Org2MSP.peer')"
    AnchorPeers:
      - Host: peer0.org2.example.com
        Port: 9051

Capabilities:
  Channel: &ChannelCapabilities
    V2_0: true
  Orderer: &OrdererCapabilities
    V2_0: true
  Application: &ApplicationCapabilities
    V2_5: true

Application: &ApplicationDefaults
  Organizations:
  Policies:
    Readers:
      Type: ImplicitMeta
      Rule: "ANY Readers"
    Writers:
      Type: ImplicitMeta
      Rule: "ANY Writers"
    Admins:
      Type: ImplicitMeta
      Rule: "MAJORITY Admins"
    LifecycleEndorsement:
      Type: ImplicitMeta
      Rule: "MAJORITY Endorsement"
    Endorsement:
      Type: ImplicitMeta
      Rule: "MAJORITY Endorsement"
  Capabilities:
    <<: *ApplicationCapabilities

Orderer: &OrdererDefaults
  OrdererType: solo
  Addresses:
    - orderer.example.com:7050
  BatchTimeout: 2s
  BatchSize:
    MaxMessageCount: 10
    AbsoluteMaxBytes: 99 MB
    PreferredMaxBytes: 512 KB
  Organizations:
  Policies:
    Readers:
      Type: ImplicitMeta
      Rule: "ANY Readers"
    Writers:
      Type: ImplicitMeta
      Rule: "ANY Writers"
    Admins:
      Type: ImplicitMeta
      Rule: "MAJORITY Admins"
    BlockValidation:
      Type: ImplicitMeta
      Rule: "ANY Writers"

Channel: &ChannelDefaults
  Policies:
    Readers:
      Type: ImplicitMeta
      Rule: "ANY Readers"
    Writers:
      Type: ImplicitMeta
      Rule: "ANY Writers"
    Admins:
      Type: ImplicitMeta
      Rule: "MAJORITY Admins"
  Capabilities:
    <<: *ChannelCapabilities

Profiles:
  MedChainOrdererGenesis:
    <<: *ChannelDefaults
    Orderer:
      <<: *OrdererDefaults
      Organizations:
        - *OrdererOrg
      Capabilities:
        <<: *OrdererCapabilities
    Consortiums:
      MedChainConsortium:
        Organizations:
          - *Org1
          - *Org2
          
  MedChannel:
    Consortium: MedChainConsortium
    <<: *ChannelDefaults
    Application:
      <<: *ApplicationDefaults
      Organizations:
        - *Org1
        - *Org2
      Capabilities:
        <<: *ApplicationCapabilities
EOF

# Remove old artifacts
rm -rf "$SCRIPT_DIR/crypto-config"
rm -rf "$SCRIPT_DIR/channel-artifacts"
mkdir -p "$SCRIPT_DIR/channel-artifacts"

cd "$SCRIPT_DIR"

# Generate crypto
docker run --rm -v "${SCRIPT_DIR}:/work" -w /work hyperledger/fabric-tools:2.5 \
    cryptogen generate --config=./crypto-config.yaml --output=./crypto-config
echo "✅ Crypto materials generated"

# Generate genesis block
docker run --rm -v "${SCRIPT_DIR}:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChainOrdererGenesis -channelID system-channel -outputBlock ./channel-artifacts/genesis.block
echo "✅ Genesis block created"

# Generate channel TX
docker run --rm -v "${SCRIPT_DIR}:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChannel -outputCreateChannelTx ./channel-artifacts/medchannel.tx -channelID $CHANNEL_NAME
echo "✅ Channel TX created"

# Generate anchor peer updates
docker run --rm -v "${SCRIPT_DIR}:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChannel -outputAnchorPeersUpdate ./channel-artifacts/Org1MSPanchors.tx -channelID $CHANNEL_NAME -asOrg Org1MSP

docker run --rm -v "${SCRIPT_DIR}:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChannel -outputAnchorPeersUpdate ./channel-artifacts/Org2MSPanchors.tx -channelID $CHANNEL_NAME -asOrg Org2MSP
echo "✅ Anchor peer updates created"

# ==========================================
# STEP 3: Start Docker containers
# ==========================================
echo ""
echo "🐳 Step 3: Starting Docker containers..."
cd "$SCRIPT_DIR"
docker-compose up -d

echo "⏳ Waiting 15 seconds for containers to start..."
sleep 15

# Verify containers
echo ""
echo "📋 Container status:"
docker ps --format "table {{.Names}}\t{{.Status}}"
echo ""

# ==========================================
# STEP 4: Create channel
# ==========================================
echo "📡 Step 4: Creating channel '$CHANNEL_NAME'..."

# Create channel
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel create -o orderer.example.com:7050 -c $CHANNEL_NAME -f /channel-artifacts/medchannel.tx --outputBlock /channel-artifacts/${CHANNEL_NAME}.block
echo "✅ Channel created"

# ==========================================
# STEP 5: Join peers to channel
# ==========================================
echo ""
echo "🔗 Step 5: Joining peers to channel..."

# Join Org1
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel join -b /channel-artifacts/${CHANNEL_NAME}.block
echo "✅ Org1 peer joined"

# Join Org2
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel join -b /channel-artifacts/${CHANNEL_NAME}.block
echo "✅ Org2 peer joined"

# Update anchor peers
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel update -o orderer.example.com:7050 -c $CHANNEL_NAME -f /channel-artifacts/Org1MSPanchors.tx
echo "✅ Org1 anchor peer updated"

run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel update -o orderer.example.com:7050 -c $CHANNEL_NAME -f /channel-artifacts/Org2MSPanchors.tx
echo "✅ Org2 anchor peer updated"

# Verify channel
echo ""
echo "📋 Verifying channel membership:"
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer channel list

# ==========================================
# STEP 6: Package and install chaincode
# ==========================================
echo ""
echo "📦 Step 6: Packaging chaincode..."

# Prepare chaincode
rm -rf /tmp/chaincode
mkdir -p /tmp/chaincode
cp -r "$CHAINCODE_PATH"/* /tmp/chaincode/

# Ensure go.mod exists
if [ ! -f /tmp/chaincode/go.mod ]; then
    cat > /tmp/chaincode/go.mod << 'GOMOD'
module medrecords

go 1.21

require github.com/hyperledger/fabric-contract-api-go v1.2.1
GOMOD
fi

# Package chaincode
docker run --rm \
    -v /tmp/chaincode:/chaincode \
    -v "${SCRIPT_DIR}:/artifacts" \
    -w /chaincode \
    hyperledger/fabric-tools:2.5 \
    sh -c "cd /chaincode && GO111MODULE=on go mod tidy && peer lifecycle chaincode package /artifacts/${CHAINCODE_NAME}.tar.gz --path . --lang golang --label ${CHAINCODE_NAME}_${CHAINCODE_VERSION}"
echo "✅ Chaincode packaged"

# Install on Org1
echo "📥 Installing on Org1..."
run_fabric_tools \
    -v "${SCRIPT_DIR}:/artifacts" \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode install /artifacts/${CHAINCODE_NAME}.tar.gz
echo "✅ Installed on Org1"

# Install on Org2
echo "📥 Installing on Org2..."
run_fabric_tools \
    -v "${SCRIPT_DIR}:/artifacts" \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode install /artifacts/${CHAINCODE_NAME}.tar.gz
echo "✅ Installed on Org2"

# ==========================================
# STEP 7: Approve and commit chaincode
# ==========================================
echo ""
echo "✍️ Step 7: Approving and committing chaincode..."

# Get Package ID
PACKAGE_ID=$(run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode queryinstalled 2>&1 | grep "${CHAINCODE_NAME}_${CHAINCODE_VERSION}" | sed 's/Package ID: //' | sed 's/, Label:.*//')

echo "📋 Package ID: $PACKAGE_ID"

if [ -z "$PACKAGE_ID" ]; then
    echo "❌ Package ID not found!"
    exit 1
fi

# Approve for Org1
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode approveformyorg -o orderer.example.com:7050 --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --package-id "$PACKAGE_ID" --sequence 1
echo "✅ Approved by Org1"

# Approve for Org2
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org2MSP \
    -e CORE_PEER_ADDRESS=peer0.org2.example.com:9051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode approveformyorg -o orderer.example.com:7050 --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --package-id "$PACKAGE_ID" --sequence 1
echo "✅ Approved by Org2"

# Check commit readiness
echo ""
echo "📋 Checking commit readiness..."
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode checkcommitreadiness --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --sequence 1

# Commit
echo ""
echo "📝 Committing chaincode definition..."
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer lifecycle chaincode commit -o orderer.example.com:7050 --channelID $CHANNEL_NAME --name $CHAINCODE_NAME --version $CHAINCODE_VERSION --sequence 1 --peerAddresses peer0.org1.example.com:7051 --peerAddresses peer0.org2.example.com:9051
echo "✅ Chaincode committed"

# Wait for chaincode containers to start
echo ""
echo "⏳ Waiting for chaincode containers to initialize..."
sleep 10

# ==========================================
# STEP 8: Test chaincode
# ==========================================
echo ""
echo "🧪 Step 8: Testing chaincode with InitLedger..."
run_fabric_tools \
    -e CORE_PEER_LOCALMSPID=Org1MSP \
    -e CORE_PEER_ADDRESS=peer0.org1.example.com:7051 \
    -e CORE_PEER_TLS_ENABLED=false \
    -e CORE_PEER_MSPCONFIGPATH=/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp \
    hyperledger/fabric-tools:2.5 \
    peer chaincode invoke -o orderer.example.com:7050 -C $CHANNEL_NAME -n $CHAINCODE_NAME --peerAddresses peer0.org1.example.com:7051 --peerAddresses peer0.org2.example.com:9051 -c '{"function":"InitLedger","Args":[]}'
echo "✅ InitLedger invoked successfully"

echo ""
echo "============================================"
echo "🎉 MedChain Fabric Network Setup Complete!"
echo "============================================"
echo ""
echo "✅ Crypto materials generated"
echo "✅ Channel '$CHANNEL_NAME' created"
echo "✅ Peers joined and anchors updated"
echo "✅ Chaincode '$CHAINCODE_NAME' v$CHAINCODE_VERSION deployed"
echo "✅ InitLedger tested"
echo ""
echo "📋 Next steps:"
echo "  1. Setup wallet:  cd ../off-chain/api-gateway && rm -rf wallet && node enrollUser.js"
echo "  2. Start backend: npm start"
echo "  3. Start frontend: cd ../../legacy_prototype && npm run dev"
echo ""
