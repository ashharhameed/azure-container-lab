#!/bin/bash
# ─────────────────────────────────────────────────
# Azure Container + Networking Lab Deploy Script
# AZ-104 Study Lab — Ash Hameed
# ─────────────────────────────────────────────────

set -e  # exit on any error

# ── CONFIG ────────────────────────────────────────
RESOURCE_GROUP="ash-container-lab"
LOCATION="eastus"
PREFIX="ash"
TEMPLATE="azure-container-network.json"

# ── 1. LOGIN & SET SUB ────────────────────────────
echo ">>> Logging into Azure..."
az login
# az account set --subscription "YOUR_SUB_ID"  # uncomment if multiple subs

# ── 2. CREATE RESOURCE GROUP ──────────────────────
echo ">>> Creating resource group..."
az group create \
  --name $RESOURCE_GROUP \
  --location $LOCATION

# ── 3. VALIDATE TEMPLATE BEFORE DEPLOYING ─────────
# AZ-104 tip: always validate first, saves time
echo ">>> Validating ARM template..."
az deployment group validate \
  --resource-group $RESOURCE_GROUP \
  --template-file $TEMPLATE \
  --parameters prefix=$PREFIX

# ── 4. DEPLOY ─────────────────────────────────────
echo ">>> Deploying (this takes ~10 min for AKS)..."
az deployment group create \
  --resource-group $RESOURCE_GROUP \
  --template-file $TEMPLATE \
  --parameters prefix=$PREFIX \
  --verbose

# ── 5. GET OUTPUTS ────────────────────────────────
echo ">>> Getting deployment outputs..."
ACR_SERVER=$(az deployment group show \
  --resource-group $RESOURCE_GROUP \
  --name azure-container-network \
  --query "properties.outputs.acrLoginServer.value" -o tsv)

AKS_NAME=$(az deployment group show \
  --resource-group $RESOURCE_GROUP \
  --name azure-container-network \
  --query "properties.outputs.aksName.value" -o tsv)

echo "ACR Login Server: $ACR_SERVER"
echo "AKS Cluster Name: $AKS_NAME"

# ── 6. CONNECT KUBECTL TO AKS ─────────────────────
echo ">>> Getting AKS credentials..."
az aks get-credentials \
  --resource-group $RESOURCE_GROUP \
  --name $AKS_NAME

# ── 7. VERIFY NODES ARE UP ────────────────────────
echo ">>> Checking nodes..."
kubectl get nodes

# ── 8. TEST ACR PUSH (optional) ───────────────────
# Uncomment to push a test image and verify AcrPull works
#
# echo ">>> Testing ACR push..."
# az acr login --name $ACR_SERVER
# docker pull nginx
# docker tag nginx $ACR_SERVER/nginx:test
# docker push $ACR_SERVER/nginx:test
#
# kubectl run test-pull \
#   --image=$ACR_SERVER/nginx:test \
#   --restart=Never
# kubectl get pod test-pull
# If STATUS = Running, your managed identity + AcrPull is working

# ── 9. VERIFY ACI IS IN VNET ──────────────────────
echo ">>> Checking ACI private IP..."
az container show \
  --resource-group $RESOURCE_GROUP \
  --name "${PREFIX}-aci" \
  --query "ipAddress" -o table

# ── CLEANUP (comment out to keep resources) ───────
# echo ">>> Cleaning up..."
# az group delete --name $RESOURCE_GROUP --yes --no-wait

echo ""
echo "✅ Lab complete!"
echo "   ACR:  $ACR_SERVER"
echo "   AKS:  $AKS_NAME"
echo "   RG:   $RESOURCE_GROUP"
echo ""
echo "Next steps:"
echo "  1. Push a real image to ACR and deploy it to AKS"
echo "  2. Check Container Insights in Azure Portal"
echo "  3. Verify NSG rules are blocking unexpected traffic"
echo "  4. Look at the ACI private IP — can't reach it from internet"
