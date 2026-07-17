<#
.SYNOPSIS
Configures GitHub Actions OIDC federated identity credentials on an Entra app registration.

.DESCRIPTION
Creates federated credentials for branch-based workflow runs so azure/login@v2 can use OIDC.
Supports both subject formats:
- Legacy: repo:owner/repo:ref:refs/heads/branch
- Entity ID format: repo:owner@ownerId/repo@repoId:ref:refs/heads/branch

.PARAMETER AppId
The Entra app registration identifier used by GitHub secret AZURE_CLIENT_ID.

.PARAMETER RepoOwner
GitHub repository owner (for example: TheAzureCorner).

.PARAMETER RepoName
GitHub repository name (for example: naug-aivending-demo).

.PARAMETER Branch
Git branch for workflow runs. Defaults to main.

.PARAMETER OwnerId
Optional numeric GitHub owner ID used by newer subject claim format.

.PARAMETER RepoId
Optional numeric GitHub repository ID used by newer subject claim format.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$AppId,

    [Parameter(Mandatory = $true)]
    [string]$RepoOwner,

    [Parameter(Mandatory = $true)]
    [string]$RepoName,

    [string]$Branch = "main",

    [string]$OwnerId,

    [string]$RepoId
)

$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

function Add-FederatedCredentialIfMissing {
    param(
        [Parameter(Mandatory = $true)]
        [string]$AppId,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $true)]
        [string]$Subject
    )

    $existing = az ad app federated-credential list --id $AppId -o json | ConvertFrom-Json
    if ($existing | Where-Object { $_.subject -eq $Subject }) {
        Write-Host "Federated credential already exists for subject: $Subject"
        return
    }

    # Ensure unique display name if the caller runs this multiple times.
    $existingNames = @($existing | ForEach-Object { $_.name })
    $resolvedName = $Name
    $counter = 1
    while ($existingNames -contains $resolvedName) {
        $counter += 1
        $resolvedName = "$Name-$counter"
    }

    $payload = @{
        name      = $resolvedName
        issuer    = "https://token.actions.githubusercontent.com"
        subject   = $Subject
        audiences = @("api://AzureADTokenExchange")
    } | ConvertTo-Json -Depth 5

    $tmp = Join-Path $env:TEMP ("fic-{0}.json" -f ([Guid]::NewGuid().ToString("N")))
    try {
        Set-Content -Path $tmp -Value $payload -Encoding utf8
        az ad app federated-credential create --id $AppId --parameters @$tmp | Out-Null
        Write-Host "Created federated credential '$resolvedName' for subject: $Subject"
    }
    finally {
        if (Test-Path $tmp) {
            Remove-Item $tmp -Force
        }
    }
}

$legacySubject = "repo:${RepoOwner}/${RepoName}:ref:refs/heads/${Branch}"
Add-FederatedCredentialIfMissing -AppId $AppId -Name "gh-$Branch-legacy" -Subject $legacySubject

if ($OwnerId -and $RepoId) {
    $entitySubject = "repo:${RepoOwner}@${OwnerId}/${RepoName}@${RepoId}:ref:refs/heads/${Branch}"
    Add-FederatedCredentialIfMissing -AppId $AppId -Name "gh-$Branch-entity" -Subject $entitySubject
}
else {
    Write-Host "OwnerId/RepoId not provided; skipped entity-ID subject creation."
}

Write-Host ""
Write-Host "Done. Ensure repo secrets are set: AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID"
