# Azure Approval-Gated Landing Zone POC

This repository contains a complete, shareable POC that demonstrates:

- A request-driven landing zone workflow
- Approval gating using Azure Table Storage
- A Serverless Agent (Azure Functions runtime) that validates approval and dispatches deployment
- Reproducible infrastructure creation with **Terraform** or **Azure CLI**
- Two **application landing zone** architecture variants (`baseline` and `ai`)

## Architecture

1. Request is submitted with `ticketId`, `partitionKey`, and `scenario`.
2. Serverless agent checks policy + approval status in `ApprovalTickets` table.
3. If ticket is `Approved`, agent dispatches `deploy-application-landingzone.yml` with extracted payload values.
4. If ticket is `Denied`, `Pending`, or missing, function blocks action.

## Application Landing Zone Variants

- `baseline`
  - Virtual network and workload subnet
  - Dedicated private endpoint subnet
  - NSG associated to workload subnet
  - Route table associated to workload subnet with `0.0.0.0/0` routed to firewall private IP
  - Private storage account (network access denied by default)
  - Key Vault (network access denied by default)
  - Private endpoints + private DNS zones for storage and Key Vault
  - ADev service principal created and scoped to the vended resource group
  - ADev service principal credentials stored in Key Vault for team pickup
- `ai`
  - Everything in `baseline`
  - Azure OpenAI resource
  - Private endpoint + private DNS zone for Azure OpenAI

## Repository Layout

- `infra/terraform` : Terraform IaC for resource creation
- `scripts` : Azure CLI/PowerShell setup and test scripts
- `src/function-app` : Python Azure Functions Serverless Agents source

## Prerequisites

- Azure CLI (`az`) logged into target tenant/subscription
- Terraform >= 1.6
- Azure Functions Core Tools v4
- Python 3.11+

## Option A: Deploy Infra with Terraform

```bash
cd infra/terraform
terraform init
terraform apply \
  -var="prefix=naugdemo" \
  -var="location=uksouth" \
  -var="architecture_type=baseline" \
  -var="vnet_cidr=10.20.0.0/16" \
  -var="workload_subnet_cidr=10.20.1.0/24" \
  -var="private_endpoint_subnet_cidr=10.20.2.0/24" \
  -var="firewall_private_ip=10.10.0.4"

# For AI application landing zone
terraform apply \
  -var="prefix=naugdemo" \
  -var="location=uksouth" \
  -var="architecture_type=ai" \
  -var="openai_location=swedencentral"
```

Capture outputs:

- `resource_group_name`
- `function_app_name`
- `approval_storage_account_name`
- `adev_service_principal_client_id`
- `adev_key_vault_secret_names`

For the ADev team, the Key Vault secret names are:

- `adev-sp-client-id`
- `adev-sp-client-secret`
- `adev-sp-tenant-id`
- `adev-sp-subscription-id`

Use those values together to sign in or configure your deployment tooling.

## Option B: Deploy Infra with CLI Script

```powershell
./scripts/create-poc-cli.ps1 -Prefix naugdemo -Location uksouth
```

## Deploy Function Code

After either Option A or B, publish function code:

```powershell
./scripts/deploy-function-code.ps1 -ResourceGroupName <rg-name> -FunctionAppName <function-app-name>
```

Configure these Function App settings so the agent can dispatch GitHub workflow runs:

- `GITHUB_OWNER` (for example: `TheAzureCorner`)
- `GITHUB_REPO` (for example: `naug-aivending-demo`)
- `GITHUB_WORKFLOW_FILE` (for example: `deploy-application-landingzone.yml`)
- `GITHUB_WORKFLOW_REF` (for example: `main`)
- `GITHUB_TOKEN` (token with permission to trigger workflows)

## Seed Demo Tickets

```powershell
./scripts/seed-approval-tickets.ps1 -ResourceGroupName <rg-name> -StorageAccountName <storage-name> -PartitionKey naug-demo
```

This seeds three tickets:

- `INC-2026-0001` => Approved
- `INC-2026-0002` => Denied
- `INC-2026-0003` => Pending

## Request Deployment

```powershell
./scripts/request-landingzone.ps1 -FunctionBaseUrl https://<function-app>.azurewebsites.net -TicketId INC-2026-0001 -PartitionKey naug-demo -Scenario baseline -Architecture baseline

# AI architecture request
./scripts/request-landingzone.ps1 -FunctionBaseUrl https://<function-app>.azurewebsites.net -TicketId INC-2026-0001 -PartitionKey naug-demo -Scenario ai -Architecture ai

# If auth level is function, include function key
./scripts/request-landingzone.ps1 -FunctionBaseUrl https://<function-app>.azurewebsites.net -TicketId INC-2026-0001 -PartitionKey naug-demo -Scenario baseline -Architecture baseline -FunctionKey <function-key>

# Create a brand new subscription first, then deploy into it
./scripts/request-landingzone.ps1 -FunctionBaseUrl https://<function-app>.azurewebsites.net -TicketId INC-2026-0001 -PartitionKey naug-demo -Scenario baseline -Architecture baseline -CreateNewSubscription -SubscriptionDisplayName "naug-demo-lz-001" -BillingScope "/providers/Microsoft.Billing/billingAccounts/<billing-account>/billingProfiles/<profile>/invoiceSections/<section>" -FunctionKey <function-key>

# Create subscription + force app registration and Key Vault secrets
./scripts/request-landingzone.ps1 -FunctionBaseUrl https://<function-app>.azurewebsites.net -TicketId INC-2026-0001 -PartitionKey naug-demo -Scenario baseline -Architecture baseline -CreateNewSubscription -SubscriptionDisplayName "naug-demo-lz-001" -BillingScope "/providers/Microsoft.Billing/billingAccounts/<billing-account>/billingProfiles/<profile>/invoiceSections/<section>" -CreateAdevIdentity -FunctionKey <function-key>
```

Try all three ticket IDs to demonstrate approve/deny/pending behaviors and conditional workflow dispatch.
On success, the response includes `workflowDispatch.run.url` when the workflow run is discovered.

If `-CreateNewSubscription` is used, include both `-SubscriptionDisplayName` and `-BillingScope`.
For new subscriptions, app registration creation is automatically enabled and values are written to the vended Key Vault using these secret names:

- `adev-sp-client-id`
- `adev-sp-client-secret`
- `adev-sp-tenant-id`
- `adev-sp-subscription-id`

## Notes

- This POC intentionally uses a simple table-backed approval model to keep demo setup lightweight.
- For production, add stronger auth, audit trails, ticket expiry validation, and workflow dispatch controls.

## GitHub Deployment Pipeline

The repository includes [deploy-application-landingzone.yml](.github/workflows/deploy-application-landingzone.yml), which:

- Deploys the selected **application** landing zone architecture (`baseline` or `ai`)
- Uses Terraform from `infra/terraform`
- Authenticates to Azure with GitHub OIDC (`azure/login`)
- Pins the core deployment region to `uksouth`

Required repository secrets:

- `AZURE_CLIENT_ID`
- `AZURE_TENANT_ID`
- `AZURE_SUBSCRIPTION_ID`

### OIDC Troubleshooting (AADSTS700213)

If the workflow fails at `azure/login@v2` with `AADSTS700213`, the Entra app registration federated identity subject does not match GitHub's presented subject claim.

For this repository and branch, GitHub can present either of these subject formats:

- Legacy: `repo:TheAzureCorner/naug-aivending-demo:ref:refs/heads/main`
- Entity ID format: `repo:TheAzureCorner@223248162/naug-aivending-demo@1304246128:ref:refs/heads/main`

Create federated credentials for both formats:

```powershell
./scripts/configure-github-oidc.ps1 `
  -AppId <AZURE_CLIENT_ID> `
  -RepoOwner TheAzureCorner `
  -RepoName naug-aivending-demo `
  -Branch main `
  -OwnerId 223248162 `
  -RepoId 1304246128
```

Then re-run the failed workflow.

Note: the Node 20 deprecation message is informational here. Your failure is caused by OIDC subject mismatch, not the Node runtime warning.
