# Azure Container & Networking Infrastructure Lab

> ARM template deploying a production-grade container infrastructure on Azure — AKS with Azure CNI, ACR with managed identity auth, ACI in a private VNet, NSG rules, and Container Insights logging.

---

## Architecture

```
                        ┌─────────────────────────────────────────────┐
                        │         Resource Group: ash-container-lab    │
                        │                                               │
                        │  ┌──────────────────────────────────────┐   │
                        │  │     VNet: 10.0.0.0/16                │   │
                        │  │                                        │   │
                        │  │  ┌─────────────┐  ┌───────────────┐  │   │
                        │  │  │ AKS Subnet  │  │  ACI Subnet   │  │   │
                        │  │  │ 10.0.1.0/24 │  │ 10.0.2.0/24  │  │   │
                        │  │  │             │  │  (delegated)  │  │   │
                        │  │  │  ┌───────┐  │  │  ┌────────┐  │  │   │
                        │  │  │  │  AKS  │  │  │  │  ACI   │  │  │   │
                        │  │  │  │Cluster│  │  │  │Private │  │  │   │
                        │  │  │  └───┬───┘  │  │  └────────┘  │  │   │
                        │  │  │      │      │  └───────────────┘  │   │
                        │  │  │    NSG      │                      │   │
                        │  │  │  80/443 ✅  │                      │   │
                        │  │  │  else   ❌  │                      │   │
                        │  │  └─────────────┘                      │   │
                        │  └──────────────────────────────────────┘   │
                        │                                               │
                        │  ┌──────────┐  ┌───────────┐  ┌─────────┐  │
                        │  │   ACR    │  │  Managed  │  │  Log    │  │
                        │  │Standard  │  │ Identity  │  │Analytics│  │
                        │  │admin=off │  │ AcrPull   │  │Workspace│  │
                        │  └──────────┘  └───────────┘  └─────────┘  │
                        └─────────────────────────────────────────────┘
```

---

## What Gets Deployed

| Resource | SKU/Config | Purpose |
|---|---|---|
| Virtual Network | 10.0.0.0/16, 3 subnets | Private network backbone |
| NSG | Allow 80/443, Deny all | Perimeter security on AKS subnet |
| Azure Container Registry | Standard, admin disabled | Private image storage |
| User-Assigned Managed Identity | AcrPull role on ACR | Passwordless AKS → ACR auth |
| AKS Cluster | Azure CNI, 2x Standard_B2s | Kubernetes orchestration |
| ACI Container Group | Private IP only | Serverless containers in VNet |
| Log Analytics Workspace | PerGB2018, 30 day retention | Container Insights + monitoring |

---

## Key Design Decisions

### Azure CNI over Kubenet
Pods receive real VNet IP addresses rather than an overlay network. This enables:
- Direct pod-to-pod communication across subnets
- Pods reachable from on-prem or peered VNets
- Required when other Azure services need to reach pods directly

```
Kubenet:  Node gets VNet IP, pods get NAT'd overlay IPs
Azure CNI: Node AND pods all get real VNet IPs  ← used here
```

### Managed Identity over Service Principal
No passwords, no secret rotation, no credential leaks. AKS uses a user-assigned managed identity to authenticate against ACR via RBAC.

```
AKS kubelet → Managed Identity → AcrPull role → ACR
                                  (RBAC scope)
```

The role assignment in the template:
```json
"roleDefinitionId": "7f951dda-4ed3-4680-a7ca-43fe172d538d"  // AcrPull
"principalId": "[managed identity principal ID]"
"scope": "[ACR resource ID]"
```

### ACI Subnet Delegation
The ACI subnet has a service delegation to `Microsoft.ContainerInstance/containerGroups`. This means:
- ACI containers join the VNet and receive private IPs
- No public IP is assigned — containers are only reachable internally
- **This cannot be changed after deployment** — must be set at create time

### NSG Rules
```
Priority 100 → Allow HTTPS (443) inbound
Priority 110 → Allow HTTP  (80)  inbound
Priority 4096 → Deny all inbound  (explicit deny)
```

---

## CI/CD Pipeline Integration

This template is part of a broader CI/CD pipeline:

```
Local Machine
    │
    ├── git push
    │
    ▼
GitHub
    │
    ├── GitHub Actions triggered
    │   ├── docker build
    │   ├── docker push → ACR
    │   └── az aks update / kubectl apply
    │
    ▼
AKS pulls image from ACR
(via managed identity — no credentials in pipeline)
```

See `.github/workflows/` for the Actions pipeline config.

---

## Deploy

### Prerequisites
- Azure CLI installed and logged in
- Contributor role on target subscription
- Resource providers registered: `Microsoft.ContainerService`, `Microsoft.ContainerInstance`, `Microsoft.ContainerRegistry`

### Steps

```bash
# Clone the repo
git clone https://github.com/ashharhameed/azure-container-lab
cd azure-container-lab

# Deploy
chmod +x deploy.sh
./deploy.sh
```

Or manually:

```bash
az group create --name ash-container-lab --location eastus

az deployment group create \
  --resource-group ash-container-lab \
  --template-file azure-container-network.json \
  --parameters prefix=ash
```

### Connect to AKS

```bash
az aks get-credentials --resource-group ash-container-lab --name ash-aks
kubectl get nodes
```

### Push an Image to ACR

```bash
# Get ACR login server from deployment outputs
ACR=$(az deployment group show \
  --resource-group ash-container-lab \
  --name azure-container-network \
  --query "properties.outputs.acrLoginServer.value" -o tsv)

az acr login --name $ACR
docker build -t $ACR/myapp:v1 .
docker push $ACR/myapp:v1
```

---

## Cleanup

```bash
az group delete --name ash-container-lab --yes --no-wait
```

> ⚠️ AKS nodes (Standard_B2s × 2) cost ~$0.08/hr. Delete the resource group when done.

---

## AZ-104 Exam Concepts Covered

This lab covers the following AZ-104 objective areas:

| Concept | Where It Appears |
|---|---|
| Azure CNI vs Kubenet | AKS `networkProfile.networkPlugin` |
| NSG rules and priorities | `securityRules` array |
| Subnet delegation | ACI subnet `delegations` |
| User-assigned managed identity | `aksIdentityName` resource |
| RBAC role assignment at resource scope | `Microsoft.Authorization/roleAssignments` |
| AcrPull role | Role definition ID in variables |
| Container Insights / Log Analytics | `omsagent` addon profile |
| Private vs public ACI | `ipAddress.type: Private` |
| ACR SKUs | Standard (supports Tasks, webhooks) |
| ARM template outputs | `outputs` section |

---

## Files

```
├── azure-container-network.json   # ARM template
├── deploy.sh                      # Deploy + verify script
└── README.md
```

---

## Stack

![Azure](https://img.shields.io/badge/Azure-0078D4?style=flat&logo=microsoftazure&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?style=flat&logo=kubernetes&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-2496ED?style=flat&logo=docker&logoColor=white)
![ARM](https://img.shields.io/badge/ARM_Templates-0078D4?style=flat&logo=microsoftazure&logoColor=white)
