#!/bin/bash
# ============================================
# MedChain Fabric Network Setup Script
# Using Docker for Fabric tools
# ============================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================"
echo "MedChain Fabric Network Setup"
echo "============================================"

echo ""
echo "Step 0: Fixing Docker network..."
docker-compose down -v --remove-orphans 2>/dev/null || true
docker network prune -f
echo "✅ Docker network cleaned"

echo ""
echo "Step 1: Creating configuration files..."

# Create crypto-config.yaml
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
echo "✅ crypto-config.yaml created"

# Create configtx.yaml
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
echo "✅ configtx.yaml created"

echo ""
echo "Step 2: Generating crypto materials using Docker..."
cd "$SCRIPT_DIR"

# Remove old crypto materials
rm -rf crypto-config
rm -rf channel-artifacts
mkdir -p channel-artifacts

# Use fabric-tools Docker image for cryptogen
docker run --rm -v "$SCRIPT_DIR:/work" -w /work hyperledger/fabric-tools:2.5 \
    cryptogen generate --config=./crypto-config.yaml --output=./crypto-config
echo "✅ Crypto materials generated"

echo ""
echo "Step 3: Generating genesis block..."
docker run --rm -v "$SCRIPT_DIR:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChainOrdererGenesis -channelID system-channel -outputBlock ./channel-artifacts/genesis.block
echo "✅ Genesis block created"

echo ""
echo "Step 4: Generating channel transaction..."
docker run --rm -v "$SCRIPT_DIR:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChannel -outputCreateChannelTx ./channel-artifacts/medchannel.tx -channelID medchannel
echo "✅ Channel TX created"

echo ""
echo "Step 5: Generating anchor peer updates..."
docker run --rm -v "$SCRIPT_DIR:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChannel -outputAnchorPeersUpdate ./channel-artifacts/Org1MSPanchors.tx -channelID medchannel -asOrg Org1MSP

docker run --rm -v "$SCRIPT_DIR:/work" -w /work \
    -e FABRIC_CFG_PATH=/work \
    hyperledger/fabric-tools:2.5 \
    configtxgen -profile MedChannel -outputAnchorPeersUpdate ./channel-artifacts/Org2MSPanchors.tx -channelID medchannel -asOrg Org2MSP
echo "✅ Anchor peer updates created"

echo ""
echo "Step 6: Starting Docker containers..."
docker-compose up -d

echo ""
echo "Step 7: Waiting for containers to start..."
sleep 10

echo ""
echo "============================================"
echo "✅ Fabric network artifacts generated!"
echo "============================================"
echo ""
docker ps --format "table {{.Names}}\t{{.Status}}"
echo ""
echo "Next: Run ./setup-channel.sh to create channel"
echo ""
