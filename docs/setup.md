# ⚙️ Setup

The lab has two halves: the **vending pipeline** (GitHub Actions + Terraform) and the **decision engine** (an Azure Function that checks tickets). One script sets up the first, two scripts set up the second, then you're ready for the fun part: **turning an approved ticket into a landing zone**.

---

## ✅ Before you start

- You're **Owner** on an Azure subscription (the script creates role assignments).
- You've forked the repo and cloned your fork.
- You have **PowerShell 7**, **Azure CLI**, **GitHub CLI** and **Git** - or you're using [Azure Cloud Shell](https://shell.azure.com) in PowerShell mode.
- To publish the Function: [Azure Functions Core Tools v4](https://learn.microsoft.com/azure/azure-functions/functions-run-local).

---

## ▶️ Run it

From the root of your clone:

```powershell
az login          # sign in to Azure
gh auth login     # sign in to GitHub
./scripts/bootstrap.ps1
```

The script shows the subscription and repo it's about to use and asks before it changes anything. When it finishes, commit the updated backend:

```powershell
git add terraform/backend.tf
git commit -m "Point Terraform at remote state"
git push
```

> [!TIP]
> Re-running the script is safe. Anything that already exists is reused, so if something fails part-way, fix it and run it again.

### 🎛️ Options

| Option | What it does |
| --- | --- |
| `-Location uksouth` | Use a different Azure region for the state account and pipeline identity (the landing zone location is an independent request option) |
| `-GitHubRepo owner/name` | Set the repo if it can't be worked out from `git remote` |
| `-BillingScope <scope>` | Enable **new subscription** vending. MCA: `/providers/Microsoft.Billing/billingAccounts/<id>/billingProfiles/<id>/invoiceSections/<id>`. EA: `.../billingAccounts/<id>/enrollmentAccounts/<id>` |
| `-Force` | Skip the "are you sure?" prompt |
| `-Remove` | Delete everything the script created |

---

## 🔍 What just happened?

<details>
<summary><b>Click to see everything the script set up, and why</b></summary>

| Created | Why |
| --- | --- |
| `Microsoft.Storage` and `Microsoft.ManagedIdentity` providers registered | Needed for the state and identity. Terraform registers the landing zone's own providers |
| Resource group `rg-tfstate-aivending` with storage account `stvend<12 hex>` and a `tfstate` container | Terraform's **state** - its memory of what it built. One file per subscription and prefix |
| Storage hardening: no public blob access, HTTPS only, TLS 1.2, **storage keys disabled**, versioning, 30-day soft delete, delete lock | Only Microsoft Entra ID sign-ins can read the state, and mistakes can be rolled back |
| Managed identity `id-aivending-github` | The "user" GitHub Actions signs in to Azure as |
| Federated credential `repo:<owner>/<repo>:ref:refs/heads/main` | **OIDC**: Azure trusts short-lived tokens from *your repo's `main` branch only*. No passwords anywhere |
| **Contributor** on the subscription | Lets the pipeline build landing zones |
| **Role Based Access Control Administrator** with a condition | Lets the pipeline grant **only** Key Vault Secrets Officer and Contributor - nothing else |
| **Storage Blob Data Contributor** on the `tfstate` container | Read and write state |
| `storage_account_name` set in `terraform/backend.tf` | Points Terraform at your state |
| GitHub variables `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` (and `AZURE_BILLING_SCOPE`) | Tell the pipeline which identity, tenant, subscription and billing scope to use. These are IDs, not secrets |

Want to read the commands? [scripts/bootstrap.ps1](../scripts/bootstrap.ps1) has a comment on every block.

</details>

---

## ✋ Manual steps

Only an administrator can grant these, so the script prints them rather than doing them. Skip any you don't need.

| You want to | Grant `id-aivending-github` | Where |
| --- | --- | --- |
| Vend **new subscriptions** | **Azure subscription creator** (MCA) or **Enrollment account subscription creator** (EA) | The billing scope you passed to `-BillingScope` - [Microsoft guide](https://learn.microsoft.com/azure/cost-management-billing/manage/create-subscription) |
| Use `-CreateAdevIdentity` | Microsoft Graph application permission **Application.ReadWrite.OwnedBy**, with admin consent | Microsoft Entra ID → Enterprise applications |

> [!NOTE]
> A subscription created by the pipeline gives the creating identity Owner on it, so the pipeline can deploy there straight away. Permissions on a brand-new subscription can take a few minutes to appear.

---

## 🧠 Deploy the decision engine

The approval Function is a **separate control plane** that lives in your existing subscription.

### 1. Create the Function and ticket table

```powershell
./scripts/create-poc-cli.ps1 -Prefix naugdemo -Location uksouth
```

| Created | Why |
| --- | --- |
| Resource group `rg-<prefix>-poc-<location>-001` | Holds the decision engine |
| Storage account with an `ApprovalTickets` table | The "ITSM system" - one row per ticket |
| Application Insights | Function logs and traces |
| Linux Python 3.11 Function App on a Consumption plan | Runs the approval check |
| System-assigned identity with **Storage Table Data Contributor** | The Function reads tickets without keys |
| Four demo tickets | `INC-2026-0001` to `INC-2026-0004` - see the [walkthrough](../README.md#-walkthrough) |

> [!NOTE]
> The script uses a storage account key once, to create and seed the table. The Function itself only uses its managed identity.

### 2. Publish the code

```powershell
./scripts/deploy-function-code.ps1 -ResourceGroupName <rg> -FunctionAppName <func>
```

### 3. Connect it to GitHub

Create a [fine-grained personal access token](https://github.com/settings/personal-access-tokens/new) for **this repo only** with **Actions: Read and write**, then:

```powershell
$token = Read-Host 'GitHub token' -MaskInput
az functionapp config appsettings set -g <rg> -n <func> --settings `
  GITHUB_OWNER=<owner> GITHUB_REPO=<repo> `
  GITHUB_WORKFLOW_FILE=deploy-application-landingzone.yml GITHUB_WORKFLOW_REF=main `
  "GITHUB_TOKEN=$token" -o none
```

| Setting | Why |
| --- | --- |
| `GITHUB_OWNER`, `GITHUB_REPO` | Which repo to dispatch to |
| `GITHUB_WORKFLOW_FILE` | The vending workflow |
| `GITHUB_WORKFLOW_REF` | Must be `main` - it's the only branch Azure trusts |
| `GITHUB_TOKEN` | Lets the Function start the workflow. Give it an expiry date and rotate it |

> [!TIP]
> Outside a lab, keep the token in Key Vault and use a [Key Vault reference](https://learn.microsoft.com/azure/app-service/app-service-key-vault-references) instead of a plain app setting.

### 4. Get the Function key

```powershell
az functionapp function keys list -g <rg> -n <func> --function-name landingzone_request --query default -o tsv
```

Pass it to `request-landingzone.ps1` with `-FunctionKey`. Don't commit it.

### 🔁 Reseed the tickets

```powershell
./scripts/seed-approval-tickets.ps1 -ResourceGroupName <rg> -StorageAccountName <storage> -PartitionKey naug-demo
```

### 💻 Run the Function locally

Copy [local.settings.sample.json](../src/function-app/local.settings.sample.json) to `local.settings.json` (it's git-ignored), fill in the values and run `func start` from `src/function-app`. You'll need **Storage Table Data Reader** on the ticket table for your own account.

---

## 🙋 No GitHub CLI?

The script still sets up Azure and prints the values you need. Add them in your repo under **Settings → Secrets and variables → Actions → Variables**: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` and, if you vend subscriptions, `AZURE_BILLING_SCOPE`.

---

## 🚚 Coming from the old layout?

Earlier versions of this repo used `infra/terraform`, local state, Key Vault access policies and the `TF_STATE_*` variables. If you have landing zones built that way:

1. **Don't** point the new backend at them and apply - Terraform would try to build everything again.
2. Back up the old state, then migrate it to the key `<subscription-id>/<prefix>.tfstate`:

   ```powershell
   terraform -chdir=terraform init -migrate-state -backend-config="key=<subscription-id>/<prefix>.tfstate"
   ```

3. Plan and read it carefully. The `moved` blocks in [identity.tf](../terraform/identity.tf) handle the renamed Key Vault secrets. Expect these **in-place** changes:

| Change | Watch out |
| --- | --- |
| Key Vault switches to **RBAC** | Changing an existing vault's permission model needs **Owner** or **User Access Administrator**; old access policies stop working |
| **Purge protection** turned on | It can **never** be turned off again |
| Storage keys turned off on the app storage account | Anything using keys will break |
| `decision_engine` resources removed from Terraform | If you created them with Terraform, `terraform state rm` them first, or the plan will delete them |

Lost the old state? Import the existing resources with [`import` blocks](https://developer.hashicorp.com/terraform/language/import) before applying.

---

## 🧹 Clean up

1. Clean up each landing zone - see **Clean up** in the [readme walkthrough](../README.md#-walkthrough).
2. Delete the decision engine: `az group delete -n rg-<prefix>-poc-<location>-001 --yes`.
3. Remove the setup:

```powershell
./scripts/bootstrap.ps1 -Remove
```

> [!WARNING]
> Do steps 1 and 2 first. `-Remove` deletes the state, so Terraform would no longer know about anything still running.

---

## 🆘 Troubleshooting

| Problem | Fix |
| --- | --- |
| `You are not signed in to Azure` | Run `az login` (in Cloud Shell you already are) |
| `AuthorizationFailed` while granting access | You need **Owner** (or User Access Administrator) on the subscription |
| `AADSTS700213` in the pipeline | The repo name changed, or the run isn't on `main`. Re-run the script and check `GITHUB_WORKFLOW_REF` |
| Pipeline `AuthorizationFailed` right after setup | Azure permissions can take a few minutes - re-run the job |
| `BillingScope must look like...` | Copy the full scope from **Cost Management + Billing** - no `<placeholders>` |
| Subscription alias never returns an ID | Check the billing role from [manual steps](#-manual-steps). Re-run with the **same** alias name |
| ADev identity: `Authorization_RequestDenied` | Grant **Application.ReadWrite.OwnedBy** with admin consent |
| Function returns `401` | Wrong or missing `-FunctionKey` |
| Function says rejected for an approved ticket | Check the partition key (`naug-demo`) and that scenario matches architecture |
| Function says accepted, but no run appears | Check the `GITHUB_*` settings and the token's repo access and expiry |
| Function can't read tickets | Wait for the **Storage Table Data Contributor** assignment to propagate, then restart the app |
| Script blocked on Windows | Run `Unblock-File ./scripts/*.ps1`, or use `pwsh -ExecutionPolicy Bypass -File <script>` |

---

All set? Head back to the [readme](../README.md#-walkthrough) and vend your first landing zone.
