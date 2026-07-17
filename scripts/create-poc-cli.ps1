<#
.SYNOPSIS
Creates all core Azure resources for the approval-gated landing zone POC using Azure CLI.

.DESCRIPTION
Builds the resource group, storage account, approval table, Application Insights,
Function App plan, Function App, managed identity role assignment, and seeds demo tickets.

.PARAMETER Prefix
Resource naming prefix.

.PARAMETER Location
Azure region for deployment.
#>

param(
    [string]$Prefix = "naugdemo",
    [string]$Location = "uksouth"
)

$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

$subscriptionId = az account show --query id -o tsv
if (-not $subscriptionId) {
    throw "No active Azure subscription found. Run 'az login' and 'az account set' first."
}

$rg = "rg-$Prefix-poc-$Location-001"
$suffix = Get-Random -Minimum 10000 -Maximum 99999
$storage = ("st{0}{1}" -f $Prefix, $suffix).ToLower()
if ($storage.Length -gt 24) { $storage = $storage.Substring(0, 24) }

$appi = "appi-$Prefix-$Location-001"
$func = "func-$Prefix-$suffix"
$table = "ApprovalTickets"

Write-Host "Creating resource group: $rg"
az group create -n $rg -l $Location | Out-Null

Write-Host "Creating storage account: $storage"
az storage account create -g $rg -n $storage -l $Location --sku Standard_LRS --kind StorageV2 --allow-blob-public-access false --https-only true --min-tls-version TLS1_2 | Out-Null

$key = az storage account keys list -g $rg -n $storage --query "[0].value" -o tsv

Write-Host "Creating approval table: $table"
az storage table create --name $table --account-name $storage --account-key $key | Out-Null

Write-Host "Creating application insights: $appi"
az monitor app-insights component create -a $appi -g $rg -l $Location --kind web --application-type web | Out-Null

Write-Host "Creating function app: $func"
az functionapp create -g $rg -n $func --storage-account $storage --consumption-plan-location $Location --runtime python --runtime-version 3.11 --functions-version 4 --os-type Linux | Out-Null

$appInsightsConn = az monitor app-insights component show -a $appi -g $rg --query connectionString -o tsv

Write-Host "Configuring function app settings"
az functionapp config appsettings set -g $rg -n $func --settings APPROVAL_STORAGE_ACCOUNT_NAME=$storage APPROVAL_TABLE_NAME=$table APPLICATIONINSIGHTS_CONNECTION_STRING="$appInsightsConn" | Out-Null

Write-Host "Enabling managed identity"
az functionapp identity assign -g $rg -n $func | Out-Null
$principalId = az functionapp identity show -g $rg -n $func --query principalId -o tsv
$storageId = az storage account show -g $rg -n $storage --query id -o tsv

Write-Host "Assigning Storage Table Data Contributor role"
az role assignment create --assignee-object-id $principalId --assignee-principal-type ServicePrincipal --role "Storage Table Data Contributor" --scope $storageId | Out-Null

Write-Host "Seeding demo tickets"
az storage entity insert --table-name $table --account-name $storage --account-key $key --entity PartitionKey=naug-demo RowKey=INC-2026-0001 Status=Approved Scenario=baseline RequestedBy=demo@example.com ApprovedBy=demo@example.com ApprovedAtUtc=2026-07-17T20:00:00Z | Out-Null
az storage entity insert --table-name $table --account-name $storage --account-key $key --entity PartitionKey=naug-demo RowKey=INC-2026-0002 Status=Denied Scenario=ai RequestedBy=demo@example.com ApprovedBy=demo@example.com ApprovedAtUtc=2026-07-17T20:05:00Z | Out-Null
az storage entity insert --table-name $table --account-name $storage --account-key $key --entity PartitionKey=naug-demo RowKey=INC-2026-0003 Status=Pending Scenario=ai RequestedBy=demo@example.com | Out-Null

Write-Host ""
Write-Host "POC infrastructure created successfully."
Write-Host "Resource Group: $rg"
Write-Host "Function App:   $func"
Write-Host "Storage:        $storage"
Write-Host "Table:          $table"
