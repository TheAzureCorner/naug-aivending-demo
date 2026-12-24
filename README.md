# 🚀 AI Subscription Vending

[![Vend Application Landing Zone](https://github.com/TheAzureCorner/naug-aivending-demo/actions/workflows/deploy-application-landingzone.yml/badge.svg)](https://github.com/TheAzureCorner/naug-aivending-demo/actions/workflows/deploy-application-landingzone.yml)
![Terraform](https://img.shields.io/badge/Terraform-1.17-7B42BC?logo=terraform&logoColor=white)
![AzureRM](https://img.shields.io/badge/azurerm-5.x-0078D4?logo=microsoftazure&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-OIDC-2088FF?logo=githubactions&logoColor=white)

Turn an approved ticket into a ready-to-use application landing zone - optionally in a brand-new subscription - in minutes rather than days. **An Azure Function checks the approval, GitHub Actions does the vending, and Terraform builds a governed, private-by-default foundation that application teams can inherit and build on.**

This lab demonstrates a small, practical **AI-ready subscription vending** pattern:

- **Foundation layer:** governance tags, a subscription budget, networking, private connectivity, storage and secrets.
- **Application inheritance layer:** an optional application identity and a private application storage account.
- **AI inheritance layer:** an optional Azure OpenAI account with Microsoft Entra ID authentication, no API key and no model deployment.
- **Day-one hand-off:** product teams receive the resource group, networking, Key Vault, storage and AI endpoints needed to start building, with approval and deployment decisions retained as evidence.

The AI profile is infrastructure for an AI workload, not a deployed model or finished application. Teams can then add an application, model deployment, agent runtime, evaluation pipeline and observability in the inherited landing zone.

> [!IMPORTANT]
> This is a **demo**, not a vending platform. Anyone who can run the workflow directly can skip the approval check. Keep the repo, the Function key and the approval table locked down. See [demo boundaries](docs/pipeline.md#-demo-boundaries).

---

## 🎯 What you'll learn

- **Subscription vending** - create a subscription from code with an Azure subscription alias
- **Approval-gated automation** - a Function only starts the pipeline for approved tickets
- **OIDC sign-in** - GitHub Actions reaches Azure with no stored passwords
- **Private by design** - storage and Azure OpenAI have public access disabled; private endpoints and private DNS support private connectivity
- **Governance on day one** - ticket tags and a budget alert on every vended subscription
- **AI-ready inheritance** - a private Azure OpenAI foundation is ready for product teams to extend

---

## 🏗️ What gets deployed

```mermaid
flowchart LR
    Requester[Requester] -->|Ticket and inputs| Function[Approval Function]
    Function -->|Lookup| Tickets[(Approval tickets)]
    Function -->|Approved only| Actions[GitHub Actions]
    Actions -->|OIDC| Subscription{Existing or new subscription}
    Subscription --> Terraform[Terraform plan and apply]

    subgraph LandingZone[Vended landing zone]
        Network[VNet, subnets, NSG and route table]
        Storage[Private storage account]
        KeyVault[Key Vault with RBAC]
        OpenAI[Azure OpenAI account]
        Identity[Optional application identity]
    end

    Terraform --> LandingZone
    Actions --> Governance[Subscription tags and budget]
```

| Profile | Resources inherited by the product team |
| --- | --- |
| `baseline` | Resource group, VNet, workload and private endpoint subnets, NSG, route table, private storage account, Key Vault, private endpoints and private DNS zones |
| `ai` | Everything in `baseline`, plus a Microsoft Entra ID-only Azure OpenAI account with a private endpoint and private DNS zone. No model is deployed |

The storage account and Azure OpenAI account disable public network access. The Key Vault public endpoint is restricted to the GitHub-hosted runner IP while Terraform writes the optional application identity secrets, and private connectivity is provided by the private endpoint. The default route sends internet-bound traffic to `10.10.0.4`, a hub firewall IP that this lab does not create. Bring your own hub network, peering and DNS forwarding for production traffic.

The optional **ADev identity** is an app registration with Contributor on the resource group. Its secret lasts 90 days, lives in Key Vault and also in Terraform state - prefer workload identity federation outside a demo.

---

## 🔄 How a request flows

```mermaid
flowchart LR
    Request[Approved ticket request] --> Check{Status approved and scenario matches?}
    Check -->|No| Reject[Reject request]
    Check -->|Yes| Dispatch[Dispatch workflow]
    Dispatch --> Resolve{Existing or new subscription}
    Resolve --> Apply[Terraform plan and apply]
    Apply --> Govern[Tag subscription and create budget]
```

- The Function answers as soon as GitHub **accepts** the run - that's not the same as a successful deployment. Watch the run in **Actions**.
- New subscriptions, permissions and AI quota can all take time to settle. "Within a day" is the goal, not a guarantee.
- Curious how each block works? Read the [pipeline deep dive](docs/pipeline.md).

---

## 💷 What it costs

| Resource | Approx. price |
| --- | --- |
| Private endpoints (2 for `baseline`, 3 for `ai`) | Charged per hour each, plus data processed - see [Private Link pricing](https://azure.microsoft.com/pricing/details/private-link/) |
| Private DNS zones (2 for `baseline`, 3 for `ai`) | £0.38 / zone / month |
| Key Vault (Standard) | £0.023 per 10,000 operations |
| Storage account, VNet, NSG, route table | Pennies while empty |
| Azure OpenAI account (no model deployed) | Nothing until you deploy a model and use it |
| Approval Function (Consumption plan) | Usually inside the free grant |

> [!WARNING]
> Private endpoints charge every hour they exist, and a new subscription stays on your bill until you cancel it. **Clean up at the end of every session** (step 6️⃣ below).

---

## ✅ Prerequisites

| You need | Get it |
| --- | --- |
| Azure subscription where you're **Owner** | Hosts the approval Function, Terraform state and (by default) the landing zones |
| GitHub account | Fork this repo |
| PowerShell 7, Azure CLI, GitHub CLI, Git | Windows: `winget install Microsoft.PowerShell Microsoft.AzureCLI GitHub.cli Git.Git` <br> macOS: `brew install powershell azure-cli gh git` |
| Azure Functions Core Tools v4 | Only to publish the approval Function - [install guide](https://learn.microsoft.com/azure/azure-functions/functions-run-local) |
| *Optional:* billing access | To vend **new** subscriptions - an MCA invoice section or EA enrolment account |

---

## ⚡ Quick start

### 1. Clone your fork

```powershell
git clone https://github.com/<you>/naug-aivending-demo.git
cd naug-aivending-demo
```

### 2. Run the setup script

```powershell
az login
gh auth login
./scripts/bootstrap.ps1
git add terraform/backend.tf; git commit -m "Point Terraform at remote state"; git push
```

It creates the Terraform state storage, the pipeline's managed identity with OIDC trust, and the GitHub variables. Add `-BillingScope <scope>` to vend new subscriptions. See [docs/setup.md](docs/setup.md).

### 3. Deploy the approval Function

```powershell
./scripts/create-poc-cli.ps1
./scripts/deploy-function-code.ps1 -ResourceGroupName <rg> -FunctionAppName <func>
```

Then add the GitHub settings to the Function - see [Deploy the decision engine](docs/setup.md#-deploy-the-decision-engine).

---

## 🧭 Walkthrough

The setup script seeds four demo tickets:

| Ticket | Status | Scenario |
| --- | --- | --- |
| `INC-2026-0001` | ✅ Approved | `baseline` |
| `INC-2026-0002` | ❌ Denied | `baseline` |
| `INC-2026-0003` | ⏳ Pending | `baseline` |
| `INC-2026-0004` | ✅ Approved | `ai` |

### 1️⃣ Vend a baseline landing zone

```powershell
$url = 'https://<func>.azurewebsites.net'
$key = Read-Host 'Function key' -MaskInput
./scripts/request-landingzone.ps1 -FunctionBaseUrl $url -FunctionKey $key `
  -TicketId INC-2026-0001 -Scenario baseline -Architecture baseline
```

1. The response says the dispatch was **accepted**.
2. Open **Actions** → **🏗️ Vend Application Landing Zone** and watch the run.
3. The run summary shows the Terraform plan, then the deployed outputs.

### 2️⃣ Watch the approval gate say no

Try `INC-2026-0002` (denied), `INC-2026-0003` (pending), a ticket that doesn't exist, or `INC-2026-0001` with `-Scenario ai -Architecture ai`. Each is rejected and **no workflow starts**.

### 3️⃣ Vend an AI landing zone

```powershell
./scripts/request-landingzone.ps1 -FunctionBaseUrl $url -FunctionKey $key `
  -TicketId INC-2026-0004 -Scenario ai -Architecture ai -Prefix naugai `
  -Location uksouth -OpenAiLocation swedencentral
```

Use a different `-Prefix` for each landing zone - the prefix names the resources **and** the state file.

### 4️⃣ Vend a new subscription

Needs `-BillingScope` at setup and the billing role from [setup](docs/setup.md#-manual-steps).

```powershell
./scripts/request-landingzone.ps1 -FunctionBaseUrl $url -FunctionKey $key `
  -TicketId INC-2026-0001 -Scenario baseline -Architecture baseline `
  -CreateNewSubscription -SubscriptionDisplayName 'demo-app-001' -SubscriptionAliasName 'demo-app-001'
```

> [!CAUTION]
> Always give a stable `-SubscriptionAliasName`. Re-running with the same alias reuses the subscription; without one, every retry can create **another** subscription.

### 5️⃣ Break things on purpose

| Try this | What catches it |
| --- | --- |
| `-Prefix Demo_1` | **🔎 Check inputs** - lowercase letters and digits only, 4-12 characters |
| `-Scenario baseline -Architecture ai` | The Function - the ticket's scenario must match the architecture |
| Overlapping `-WorkloadSubnetCidr` outside the VNet | Azure rejects the subnet during **🚀 Apply** |
| Run the workflow before committing `backend.tf` | **🔎 Check inputs** - `REPLACE_ME` still in the backend |

### 6️⃣ Clean up

Each landing zone is a resource group plus a state file. The quickest clean-up:

```powershell
az group delete -n <resource-group-from-run-summary> --yes
```

Then:

1. Delete the state blob `<subscription-id>/<prefix>.tfstate` from the `tfstate` container.
2. If you used `-CreateAdevIdentity`, delete the app registration in Microsoft Entra ID (deleting the resource group doesn't).
3. If you vended a subscription, cancel it: `az account subscription cancel --id <subscription-id>`.
4. Finished for good? Delete the Function's resource group and run `./scripts/bootstrap.ps1 -Remove`.

> [!NOTE]
> Key Vaults have **purge protection**, so a deleted vault stays soft-deleted for 7 days. The names are random, so it won't block your next run.

---

## 📁 Repository layout

```text
.
├── .github/
│   ├── workflows/deploy-application-landingzone.yml   the vending pipeline
│   └── dependabot.yml                                 keeps versions up to date
├── docs/
│   ├── setup.md                 setup, the approval Function and state migration
│   └── pipeline.md              the pipeline, block by block
├── scripts/
│   ├── bootstrap.ps1            one-off Azure + GitHub setup
│   ├── create-poc-cli.ps1       creates the approval Function and ticket table
│   ├── deploy-function-code.ps1 publishes the Function code
│   ├── seed-approval-tickets.ps1 (re)seeds the demo tickets
│   └── request-landingzone.ps1  sends a request to the Function
├── src/function-app/            approval check + workflow dispatch (Python)
├── terraform/
│   ├── terraform.tf             Terraform + provider versions
│   ├── backend.tf               where state lives
│   ├── main.tf, locals.tf       resource group, naming and tags
│   ├── network.tf               VNet, subnets, NSG, route table
│   ├── storage.tf, keyvault.tf  private storage and Key Vault
│   ├── ai.tf                    Azure OpenAI (ai profile)
│   ├── identity.tf              optional ADev identity
│   ├── variables.tf, outputs.tf
│   ├── .terraform.lock.hcl      exact provider versions (commit it!)
│   └── .tflint.hcl              lint rules
├── tests/                       unit tests for the approval logic
└── README.md
```

<details>
<summary><b>🛡️ Best practices used in this lab</b></summary>

| Practice | Where |
| --- | --- |
| OIDC sign-in - no Azure secrets stored in GitHub | [workflow](.github/workflows/deploy-application-landingzone.yml), [bootstrap.ps1](scripts/bootstrap.ps1) |
| Federated credential trusts `main` only | [bootstrap.ps1](scripts/bootstrap.ps1) |
| Pipeline can only hand out two roles (ABAC-conditioned RBAC Administrator) | [bootstrap.ps1](scripts/bootstrap.ps1) |
| Remote state with Entra ID auth, no storage keys, versioning and a delete lock | [backend.tf](terraform/backend.tf), [bootstrap.ps1](scripts/bootstrap.ps1) |
| One state file per subscription and prefix | [workflow](.github/workflows/deploy-application-landingzone.yml) |
| Saved plan applied, so what you see is what you get | [workflow](.github/workflows/deploy-application-landingzone.yml) |
| Inputs passed through `env:`, never `${{ }}` inside scripts | [workflow](.github/workflows/deploy-application-landingzone.yml) |
| Public access off; Entra ID only on storage, Key Vault and OpenAI | [storage.tf](terraform/storage.tf), [keyvault.tf](terraform/keyvault.tf), [ai.tf](terraform/ai.tf) |
| Key Vault RBAC, purge protection and expiring secrets | [keyvault.tf](terraform/keyvault.tf), [identity.tf](terraform/identity.tf) |
| No default outbound access on subnets | [network.tf](terraform/network.tf) |
| Input validation on prefix, CIDRs and IPs | [variables.tf](terraform/variables.tf) |
| Pinned versions, lock file and Dependabot | [terraform.tf](terraform/terraform.tf), [dependabot.yml](.github/dependabot.yml) |

Sources: [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style) · [HashiCorp azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm) · [Microsoft: OIDC for GitHub](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect) · [Microsoft: subscription vending](https://learn.microsoft.com/azure/architecture/landing-zones/subscription-vending)

</details>

<details>
<summary><b>🆘 Troubleshooting</b></summary>

| Problem | Fix |
| --- | --- |
| `REPLACE_ME` error on **🔎 Check inputs** | Run `./scripts/bootstrap.ps1` and commit `terraform/backend.tf` |
| `AADSTS700213` sign-in error | Repo name or branch doesn't match the identity - re-run the setup script, and run from `main` |
| `AuthorizationFailed` | New permissions can take a few minutes - re-run the job |
| Key Vault secret `403` | The 90-second wait for role propagation wasn't enough - re-run the job |
| `Error acquiring the state lock` | Another run for the same prefix is busy - wait for it to finish |
| Subscription alias times out | Check the billing role and scope; the alias may still finish, so re-run with the **same** alias name |
| Azure OpenAI `InsufficientQuota` / region error | Pick an `-OpenAiLocation` where your subscription has OpenAI access |
| Function says accepted but no run appears | Check the Function's `GITHUB_*` settings and token permissions |
| Dependabot pull requests | Nothing runs on pull requests in this lab - review and merge as usual |

More in [setup troubleshooting](docs/setup.md#-troubleshooting).

</details>

---

## 🏆 Next steps

Try the Bronze, Silver and Gold challenges at the end of the [pipeline deep dive](docs/pipeline.md#-challenges).

> [!NOTE]
> This is a learning lab. For production, look at the [Azure Verified Modules subscription vending module](https://registry.terraform.io/modules/Azure/avm-ptn-alz-sub-vending/azure/latest), a real ITSM approval with a signed hand-off, an environment approval gate in GitHub, hub networking with a real firewall, and Azure Policy guardrails on the vended subscriptions.

The AI profile gives product teams a private Azure OpenAI foundation to extend with a model deployment, application configuration, prompt evaluation and application telemetry. It does not create a model, API key or application endpoint. Use private connectivity and Microsoft Entra ID roles as the hand-off boundary.

After vending, a team can inherit:

1. The resource group and tags that identify ticket, approver and scenario.
2. The VNet and private endpoint subnet for workloads and private services.
3. Storage and Key Vault resources for application data and secrets.
4. The optional application identity or its 90-day credentials.
5. The private Azure OpenAI endpoint for an AI workload, ready for a later model deployment and role assignments.

For a production inheritance flow, add workload-specific Terraform modules or pipelines, model deployment approval, policy assignments, private DNS from a central hub and monitoring. The demo intentionally provides the infrastructure baseline rather than fabricating application code or models.
