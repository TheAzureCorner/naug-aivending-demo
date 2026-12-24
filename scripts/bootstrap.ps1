#Requires -Version 7.2
<#
.SYNOPSIS
    🚀 Prepares Azure and GitHub for the AI subscription vending lab.

.DESCRIPTION
    Creates everything the vending pipeline needs that Terraform itself does not manage:
      - a storage account for Terraform state
      - a managed identity that GitHub Actions signs in as with OIDC (no secrets)
      - the GitHub variables the pipeline reads
    It also writes the storage account name into terraform/backend.tf.
    Safe to run again: anything that already exists is reused.

.EXAMPLE
    ./scripts/bootstrap.ps1

.EXAMPLE
    ./scripts/bootstrap.ps1 -BillingScope /providers/Microsoft.Billing/billingAccounts/<id>/billingProfiles/<id>/invoiceSections/<id>

.EXAMPLE
    ./scripts/bootstrap.ps1 -Remove
#>
[CmdletBinding()]
param(
    # GitHub repository as owner/name. Worked out from 'git remote' when omitted.
    [string] $GitHubRepo,

    # Azure region for the state storage and identity.
    [string] $Location = 'uksouth',

    # Billing scope for creating new subscriptions. Leave empty to deploy into the existing subscription only.
    [string] $BillingScope,

    # Skip the "are you sure?" prompt.
    [switch] $Force,

    # Delete everything this script created (destroy the landing zones first).
    [switch] $Remove
)

$ErrorActionPreference = 'Stop'

# -----------------------------------------------------------------------------
# 🎨 Helpers
# -----------------------------------------------------------------------------
function Write-Step ([string] $Text) { Write-Host "`n$Text" -ForegroundColor Cyan }
function Write-Done ([string] $Text) { Write-Host "   ✅ $Text" -ForegroundColor Green }
function Write-Note ([string] $Text) { Write-Host "   💡 $Text" -ForegroundColor DarkGray }
function Write-Warn ([string] $Text) { Write-Host "   ⚠️  $Text" -ForegroundColor Yellow }

function Invoke-Az {
    $output = az @args --only-show-errors
    if ($LASTEXITCODE -ne 0) { throw "Azure CLI command failed: az $($args -join ' ')" }
    $output
}

function Invoke-Gh {
    $output = gh @args
    if ($LASTEXITCODE -ne 0) { throw "GitHub CLI command failed: gh $($args -join ' ')" }
    $output
}

# -----------------------------------------------------------------------------
# 📛 Names
# -----------------------------------------------------------------------------
$repoRoot = Split-Path $PSScriptRoot -Parent
$backendFile = Join-Path $repoRoot 'terraform' 'backend.tf'
$stateRg = 'rg-tfstate-aivending'
$identityName = 'id-aivending-github'
$container = 'tfstate'
$lockName = 'lock-tfstate'

# Built-in role IDs the pipeline may hand out: Key Vault Secrets Officer and Contributor.
$delegableRoleIds = 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7, b24988ac-6180-42a0-ab88-20f7382dd24c'
$rbacCondition = "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$delegableRoleIds})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$delegableRoleIds}))"

Write-Host "`n🚀 AI subscription vending - bootstrap" -ForegroundColor Magenta

# -----------------------------------------------------------------------------
# 🔎 Pre-flight checks
# -----------------------------------------------------------------------------
Write-Step '🔎 Pre-flight checks'

foreach ($tool in 'az', 'git') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "'$tool' is not installed. See docs/setup.md." }
}

$account = az account show --only-show-errors -o json 2>$null | ConvertFrom-Json
if (-not $account) { throw "You are not signed in to Azure. Run 'az login' first." }
Write-Done "Azure: $($account.name)"

$useGh = [bool](Get-Command gh -ErrorAction SilentlyContinue)
if ($useGh) {
    gh auth status *> $null
    $useGh = $LASTEXITCODE -eq 0
}
if ($useGh) { Write-Done 'GitHub CLI: signed in' } else { Write-Warn "GitHub CLI not signed in - you'll get manual steps at the end." }

if (-not $GitHubRepo) {
    $remote = git -C $repoRoot remote get-url origin 2>$null
    if ($remote -match 'github\.com[:/](?<repo>[^/]+/[^/]+?)(\.git)?/?$') { $GitHubRepo = $Matches.repo }
    else { throw "Couldn't work out your GitHub repo. Run again with -GitHubRepo <owner>/<name>." }
}
# Federated credentials are case-sensitive, so use GitHub's exact spelling of the repo.
if ($useGh) { $GitHubRepo = Invoke-Gh repo view $GitHubRepo --json nameWithOwner --jq .nameWithOwner }
Write-Done "GitHub repo: $GitHubRepo"

if ($BillingScope -and $BillingScope -notmatch '^/providers/Microsoft\.Billing/billingAccounts/[^/]+/(billingProfiles/[^/]+(/invoiceSections/[^/]+)?|enrollmentAccounts/[^/]+)$') {
    throw 'BillingScope must look like /providers/Microsoft.Billing/billingAccounts/<id>/billingProfiles/<id>/invoiceSections/<id> or .../enrollmentAccounts/<id>.'
}

# Storage account names are global, so derive a unique but repeatable one from the subscription ID.
$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($account.id)))
$stateSa = 'stvend' + $hash.Substring(0, 12).ToLower()

Write-Host ''
Write-Host "   Subscription : $($account.name) ($($account.id))"
Write-Host "   GitHub repo  : $GitHubRepo"
Write-Host "   Location     : $Location"
Write-Host "   State storage: $stateRg / $stateSa"
Write-Host "   Billing scope: $(if ($BillingScope) { $BillingScope } else { '(none - existing subscription only)' })"

if (-not $Force) {
    $action = if ($Remove) { 'DELETE the lab setup' } else { 'Create or update the lab setup' }
    if ((Read-Host "`n   👉 $action? (y/N)") -notmatch '^(y|yes)$') {
        Write-Host '   👋 Nothing changed.'
        return
    }
}

# -----------------------------------------------------------------------------
# 🧹 Remove mode
# -----------------------------------------------------------------------------
if ($Remove) {
    Write-Step '🧹 Removing the lab setup'
    Write-Warn 'Destroy every vended landing zone first, or Terraform loses track of them when the state goes.'

    $principalId = az identity show -n $identityName -g $stateRg --query principalId -o tsv --only-show-errors 2>$null
    if ($principalId) {
        $assignmentIds = Invoke-Az role assignment list --scope "/subscriptions/$($account.id)" --query "[?principalId=='$principalId'].id" -o tsv
        foreach ($id in $assignmentIds) { Invoke-Az role assignment delete --ids $id }
        Write-Done 'Subscription access removed'
    }

    if ((Invoke-Az group exists -n $stateRg) -eq 'true') {
        az lock delete --name $lockName -g $stateRg --only-show-errors 2>$null
        Invoke-Az group delete -n $stateRg --yes
        Write-Done "Deleted $stateRg (state storage + identity)"
    }

    $backend = Get-Content $backendFile -Raw
    Set-Content $backendFile ($backend -replace '(storage_account_name\s*=\s*)"[^"]*"', '${1}"REPLACE_ME"') -NoNewline
    Write-Done 'terraform/backend.tf reset to REPLACE_ME'

    if ($useGh) {
        foreach ($name in 'AZURE_CLIENT_ID', 'AZURE_TENANT_ID', 'AZURE_SUBSCRIPTION_ID', 'AZURE_BILLING_SCOPE') { gh variable delete $name --repo $GitHubRepo 2>$null }
        Write-Done 'GitHub variables removed'
    }

    Write-Note 'Subscriptions created by the pipeline are not touched - cancel them separately if you no longer need them.'
    Write-Host "`n🎉 All cleaned up!`n" -ForegroundColor Magenta
    return
}

# -----------------------------------------------------------------------------
# 📦 Resource providers
# -----------------------------------------------------------------------------
Write-Step '📦 Registering Azure resource providers'
foreach ($namespace in 'Microsoft.Storage', 'Microsoft.ManagedIdentity') {
    Invoke-Az provider register --namespace $namespace --wait
}
Write-Done 'Storage, ManagedIdentity (Terraform registers the landing zone providers itself)'

# -----------------------------------------------------------------------------
# 🗄️ Terraform state storage
# -----------------------------------------------------------------------------
Write-Step '🗄️  Creating Terraform state storage'
Invoke-Az group create -n $stateRg -l $Location -o none

# Private, HTTPS-only, and no storage keys: only Microsoft Entra ID sign-ins can read the state.
Invoke-Az storage account create -n $stateSa -g $stateRg -l $Location `
    --sku Standard_LRS --kind StorageV2 --https-only true --min-tls-version TLS1_2 `
    --allow-blob-public-access false --allow-shared-key-access false -o none

if ((Invoke-Az storage container-rm exists --storage-account $stateSa -g $stateRg -n $container --query exists -o tsv) -ne 'true') {
    Invoke-Az storage container-rm create --storage-account $stateSa -g $stateRg -n $container -o none
}

# Versioning and soft delete let you roll back a broken or deleted state file.
Invoke-Az storage account blob-service-properties update --account-name $stateSa -g $stateRg `
    --enable-versioning true `
    --enable-delete-retention true --delete-retention-days 30 `
    --enable-container-delete-retention true --container-delete-retention-days 30 -o none

Invoke-Az lock create --name $lockName -g $stateRg --lock-type CanNotDelete -o none
Write-Done "$stateSa (versioning, soft delete, delete lock)"

# -----------------------------------------------------------------------------
# 🪪 Pipeline identity + OIDC trust
# -----------------------------------------------------------------------------
Write-Step '🪪 Creating the pipeline identity'
$identity = Invoke-Az identity create -n $identityName -g $stateRg -l $Location -o json | ConvertFrom-Json
Write-Done $identityName

# The vending workflow only ever runs from main, so that's the only place Azure trusts.
$subject = "repo:${GitHubRepo}:ref:refs/heads/main"
Invoke-Az identity federated-credential create --identity-name $identityName -g $stateRg -n 'github-main' `
    --issuer 'https://token.actions.githubusercontent.com' --audiences 'api://AzureADTokenExchange' `
    --subject $subject -o none
Write-Done "Trusts $subject"

# -----------------------------------------------------------------------------
# 🔐 Permissions
# -----------------------------------------------------------------------------
Write-Step '🔐 Granting access'
$subscriptionScope = "/subscriptions/$($account.id)"
$stateScope = (Invoke-Az storage account show -n $stateSa -g $stateRg --query id -o tsv) + "/blobServices/default/containers/$container"
$grants = @(
    @{ Role = 'Contributor'; Scope = $subscriptionScope }
    @{ Role = 'Role Based Access Control Administrator'; Scope = $subscriptionScope; Condition = $rbacCondition }
    @{ Role = 'Storage Blob Data Contributor'; Scope = $stateScope }
)
foreach ($grant in $grants) {
    $existing = Invoke-Az role assignment list --scope $grant.Scope --role $grant.Role --query "[?principalId=='$($identity.principalId)'].id" -o tsv
    if ($existing) {
        Write-Note "$($grant.Role) already granted"
        continue
    }
    $extra = if ($grant.Condition) { @('--condition', $grant.Condition, '--condition-version', '2.0') } else { @() }
    Invoke-Az role assignment create --assignee-object-id $identity.principalId --assignee-principal-type ServicePrincipal `
        --role $grant.Role --scope $grant.Scope @extra -o none
    Write-Done $grant.Role
}
Write-Note 'RBAC Administrator is limited to handing out Key Vault Secrets Officer and Contributor.'

# -----------------------------------------------------------------------------
# ✏️ Point Terraform at the state storage
# -----------------------------------------------------------------------------
Write-Step '✏️  Updating terraform/backend.tf'
$backend = Get-Content $backendFile -Raw
$updated = $backend -replace '(storage_account_name\s*=\s*)"[^"]*"', ('${1}"' + $stateSa + '"')
if ($updated -ne $backend) {
    Set-Content $backendFile $updated -NoNewline
    Write-Done "storage_account_name = `"$stateSa`""
}
else {
    Write-Note 'Already up to date'
}

# -----------------------------------------------------------------------------
# 😺 GitHub configuration
# -----------------------------------------------------------------------------
Write-Step '😺 Configuring GitHub'
$variables = [ordered]@{
    AZURE_CLIENT_ID       = $identity.clientId
    AZURE_TENANT_ID       = $account.tenantId
    AZURE_SUBSCRIPTION_ID = $account.id
}
if ($BillingScope) { $variables.AZURE_BILLING_SCOPE = $BillingScope }

if (-not $useGh) {
    Write-Warn 'Add these in GitHub yourself (see "No GitHub CLI?" in docs/setup.md):'
    foreach ($name in $variables.Keys) { Write-Host "      Variable  $name = $($variables[$name])" }
}
else {
    foreach ($name in $variables.Keys) { Invoke-Gh variable set $name --repo $GitHubRepo --body $variables[$name] | Out-Null }
    Write-Done "Variables: $($variables.Keys -join ', ')"
}

# -----------------------------------------------------------------------------
# ✋ Things only an administrator can grant
# -----------------------------------------------------------------------------
Write-Step '✋ Manual steps (only if you need them)'
if ($BillingScope) {
    Write-Warn "To vend new subscriptions, give $identityName (client ID $($identity.clientId)) a subscription-creator role on the billing scope."
    Write-Note 'MCA: Azure subscription creator on the invoice section. EA: Enrollment account subscription creator.'
}
Write-Note "Optional ADev identity: grant $identityName the Microsoft Graph application permission Application.ReadWrite.OwnedBy."

# -----------------------------------------------------------------------------
# 🎉 Done
# -----------------------------------------------------------------------------
Write-Host "`n🎉 All set! Give Azure a couple of minutes to apply the new permissions, then:`n" -ForegroundColor Magenta
Write-Host '   git add terraform/backend.tf'
Write-Host '   git commit -m "Point Terraform at remote state"'
Write-Host '   git push'
Write-Host "`n   🧠 Next, deploy the approval Function: see 'Deploy the decision engine' in docs/setup.md.`n"
