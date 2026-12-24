# 🔬 Pipeline deep dive

This guide walks through [.github/workflows/deploy-application-landingzone.yml](../.github/workflows/deploy-application-landingzone.yml) block by block. Open them side by side.

---

## 🗺️ The big picture

There's one job and one trigger. The approval happens **before** the pipeline starts - in the Function - so the pipeline plans and applies in one go.

| | Vend job |
| --- | --- |
| **Started by** | The approval Function (or a person with write access) via `workflow_dispatch` |
| **Runs on** | `main` only - it's the only branch Azure trusts |
| **Waits for approval?** | No - the ticket was the approval |
| **Changes Azure?** | Yes |

How GitHub signs in to Azure without a password:

```mermaid
sequenceDiagram
    autonumber
    participant FA as Approval Function
    participant GH as GitHub Actions
    participant Entra as Microsoft Entra ID
    participant Azure

    FA->>GH: Dispatch workflow on main
    GH->>Entra: Signed token for repo X, branch main
    Entra->>Entra: Matches the federated credential?
    Entra-->>GH: Short-lived Azure access token
    GH->>Azure: Create subscription, terraform plan / apply
```

No password or client secret exists anywhere. The token lasts minutes and only works from `main` of your repo.

---

## 🚧 Demo boundaries

> [!IMPORTANT]
> Read this before you show the lab to anyone.

| Boundary | Why it matters | Production answer |
| --- | --- | --- |
| Anyone with **write** access can run the workflow directly and type any ticket values | The Function's approval check is skipped | A GitHub environment with required reviewers, or a signed approval the workflow verifies |
| The Function key is a shared secret | Whoever has it can ask for landing zones | Microsoft Entra ID authentication on the Function |
| Tickets live in a table you can edit | Approval is only as strong as the table's RBAC | A real ITSM system (ServiceNow, Jira) as the source of truth |
| "Accepted" means GitHub queued the run | The deployment can still fail | Report back by polling the run or with a callback |
| No firewall, peering or DNS forwarding | The landing zone isn't connected to a hub | Azure Landing Zones hub networking |

---

## 1️⃣ Trigger - when does it run?

```yaml
on:
  workflow_dispatch:
    inputs:
      prefix:
        description: Name prefix (4-12 lowercase alphanumeric)
        required: true
        type: string
      # ...17 more inputs
```

| Input group | Inputs |
| --- | --- |
| Landing zone | `prefix`, `architecture`, `openai_location`, `create_adev_identity` |
| Network | `vnet_cidr`, `workload_subnet_cidr`, `private_endpoint_subnet_cidr`, `firewall_private_ip` |
| Ticket (become tags) | `ticket_id`, `ticket_status`, `ticket_partition_key`, `ticket_scenario`, `approved_by`, `approved_at_utc`, `budget_amount` |
| Subscription | `create_new_subscription`, `subscription_display_name`, `subscription_alias_name` |

`workflow_dispatch` allows up to 25 inputs. The Function fills ticket values from the approved ticket, not from the request.

---

## 2️⃣ Permissions - least privilege

```yaml
permissions:
  contents: read # read the code
  id-token: write # sign in to Azure with OIDC
```

Listing permissions turns everything else **off**. `id-token: write` doesn't let the job write to your repo - it only lets it ask for a sign-in token.

---

## 3️⃣ Shared settings

```yaml
env:
  TF_VERSION: "1.17.3"
  TF_INPUT: false

jobs:
  deploy:
    concurrency: vend-${{ inputs.prefix }}
    env:
      ARM_USE_OIDC: true
      ARM_USE_AZUREAD: true
      ARM_CLIENT_ID: ${{ vars.AZURE_CLIENT_ID }}
      INPUT_PREFIX: ${{ inputs.prefix }}
      # ...
    defaults:
      run:
        shell: bash
        working-directory: terraform
```

| Setting | Why |
| --- | --- |
| `TF_VERSION` | One place to pin Terraform, matching `required_version` in [terraform.tf](../terraform/terraform.tf) |
| `TF_INPUT: false` | Terraform fails instead of hanging on a prompt |
| `concurrency` | Two runs for the same landing zone never overlap |
| `ARM_USE_OIDC` | Terraform signs in with the GitHub token, not a secret |
| `ARM_USE_AZUREAD` | Terraform reads state with Entra ID, so storage keys can stay off |
| `vars.*` | The Azure IDs are variables, not secrets - they aren't sensitive |
| `INPUT_*` | 🛡️ Inputs reach scripts as environment variables, never as `${{ }}` inside `run:`. That stops **script injection** through a crafted input |

---

## 4️⃣ The steps

| Step | Command | Why |
| --- | --- | --- |
| 📥 Checkout | `actions/checkout@v7` | Get the code |
| 🔧 Set up Terraform | `hashicorp/setup-terraform@v4` | Exact version; wrapper off so `terraform output -raw` is clean |
| 🔎 Check inputs and backend | Regex + `grep REPLACE_ME` | Fail fast on a bad prefix or a missing bootstrap |
| 🔐 Sign in to Azure (OIDC) | `azure/login@v3` | Azure CLI session for the subscription and tagging steps |
| 🧾 Resolve target subscription | `az account alias create` | Reuses or creates the subscription, then points Terraform at it |
| 🌐 Allow this runner through the Key Vault firewall | `api.ipify.org` | Hosted runners have no private network path, so the runner's IP is added to the vault's allow-list |
| 🏗️ Init | `terraform init -backend-config="key=..."` | One state file per `<subscription-id>/<prefix>` |
| 📋 Plan | `terraform plan -out=tfplan` | Saves the exact plan |
| 📝 Show plan in summary | `terraform show` | The plan appears on the run page |
| 🚀 Apply | `terraform apply tfplan` | Applies **exactly** what was planned |
| 🏷️ Tag the subscription | `az tag update --operation merge` | Ticket details on the subscription, not just the resource group |
| 💷 Add a budget alert | `az consumption budget` | Emails the approver at 90% actual and 100% forecast spend |
| 📊 Show outputs | `terraform output` | Resource names and a portal link in the summary |

### 🧾 Creating a subscription

```bash
az account alias create \
  --name "$alias_name" \
  --billing-scope "$billing_scope" \
  --display-name "$subscription_display_name" \
  --workload Production
```

| Detail | Why |
| --- | --- |
| Alias name | The **idempotency key**. Same alias, same subscription - so retries don't create duplicates |
| `alias show` first | Reuses a subscription from an earlier, half-finished run |
| Polls up to 10 minutes | Subscription creation is asynchronous |
| Writes `ARM_SUBSCRIPTION_ID` to `$GITHUB_ENV` | Every later step targets the new subscription |

### 🔑 Why a Key Vault firewall hole?

Terraform writes the ADev secrets to Key Vault over its **data plane**, and GitHub-hosted runners sit on the public internet. The run adds its own `/32` to `key_vault_allowed_ip_ranges` for the duration of the plan. Next run, a different IP replaces it. A self-hosted runner inside the VNet removes the need for this.

---

## 5️⃣ Reading the plan

| Symbol | Meaning |
| --- | --- |
| `+` | Create |
| `~` | Update in place |
| `-/+` | **Replace** - destroy then create. Look twice: data can be lost |
| `-` | Destroy |

The first run for a prefix shows only `+`. Run the same request again and you should see **no changes** - that's idempotency.

---

## 🧠 Terraform ideas you'll meet

| Idea | In one line |
| --- | --- |
| **State** | Terraform's memory of what it built. Stored in Azure and locked during a run |
| **Partial backend config** | `backend.tf` holds the account; the key is passed at `init`, so one config serves many landing zones |
| **Lock file** | `.terraform.lock.hcl` pins exact provider versions - commit it |
| **`count` / `for_each`** | `count` switches the AI and ADev resources on or off; `for_each` writes four secrets from one block |
| **`moved` blocks** | Rename a resource in code without destroying it in Azure |
| **Variable validation** | Bad prefixes, CIDRs and IPs are rejected at plan time |
| **`time_offset` / `time_sleep`** | A fixed secret expiry date, and a pause while new RBAC roles take effect |

---

## 🏆 Challenges

### 🥉 Bronze

- Vend the same ticket twice and confirm the second plan shows **no changes**.
- Add `-Budget 50` to a request and find the budget under **Cost Management** on the subscription.
- Add a `costCentre` tag in [locals.tf](../terraform/locals.tf) and spot it in the plan.

### 🥈 Silver

- Add a GitHub **environment** with required reviewers to the job and update the federated credential subject to `repo:<owner>/<repo>:environment:<name>`. Now even direct runs need approval.
- Write a [`terraform test`](https://developer.hashicorp.com/terraform/language/tests) with `mock_provider` that checks the `ai` profile creates exactly one OpenAI account.
- Add a CI workflow that runs `terraform fmt -check`, `validate` and TFLint on pull requests.

### 🥇 Gold

- Swap the landing zone for the [Azure Verified Modules subscription vending module](https://registry.terraform.io/modules/Azure/avm-ptn-alz-sub-vending/azure/latest).
- Replace the ADev client secret with a **federated credential**, so no secret exists at all.
- **Pin actions to commit SHAs** instead of tags. Dependabot will still keep them up to date.
- Replace the Function key with Microsoft Entra ID authentication on the Function.

---

## 📚 Further reading

- [Microsoft - Subscription vending](https://learn.microsoft.com/azure/architecture/landing-zones/subscription-vending)
- [Microsoft - Create subscriptions programmatically](https://learn.microsoft.com/azure/cost-management-billing/manage/programmatically-create-subscription)
- [Microsoft - Connect GitHub Actions to Azure with OIDC](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect)
- [HashiCorp - Terraform style guide](https://developer.hashicorp.com/terraform/language/style)
- [HashiCorp - azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm)
- [GitHub - Security hardening: script injection](https://docs.github.com/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions#understanding-the-risk-of-script-injections)
