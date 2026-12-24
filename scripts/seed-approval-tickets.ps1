<#
.SYNOPSIS
Seeds demo approval ticket records into Azure Table Storage.

.DESCRIPTION
Creates the ApprovalTickets table if needed and upserts sample approved,
denied, and pending ticket entities for demo execution paths.

.PARAMETER ResourceGroupName
Resource group containing the storage account.

.PARAMETER StorageAccountName
Storage account hosting the approval table.

.PARAMETER PartitionKey
Partition key used for seeded ticket entities.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [string]$StorageAccountName,

    [string]$PartitionKey = "naug-demo"
)

$ErrorActionPreference = "Stop"
$table = "ApprovalTickets"
$key = az storage account keys list -g $ResourceGroupName -n $StorageAccountName --query "[0].value" -o tsv

az storage table create --name $table --account-name $StorageAccountName --account-key $key | Out-Null

az storage entity upsert --table-name $table --account-name $StorageAccountName --account-key $key --entity PartitionKey=$PartitionKey RowKey=INC-2026-0001 Status=Approved Scenario=baseline RequestedBy=demo@example.com ApprovedBy=demo@example.com ApprovedAtUtc=2026-07-17T20:00:00Z | Out-Null
az storage entity upsert --table-name $table --account-name $StorageAccountName --account-key $key --entity PartitionKey=$PartitionKey RowKey=INC-2026-0002 Status=Denied Scenario=ai RequestedBy=demo@example.com ApprovedBy=demo@example.com ApprovedAtUtc=2026-07-17T20:05:00Z | Out-Null
az storage entity upsert --table-name $table --account-name $StorageAccountName --account-key $key --entity PartitionKey=$PartitionKey RowKey=INC-2026-0003 Status=Pending Scenario=ai RequestedBy=demo@example.com | Out-Null
az storage entity upsert --table-name $table --account-name $StorageAccountName --account-key $key --entity PartitionKey=$PartitionKey RowKey=INC-2026-0004 Status=Approved Scenario=ai RequestedBy=demo@example.com ApprovedBy=demo@example.com ApprovedAtUtc=2026-07-17T20:10:00Z | Out-Null

az storage entity query --table-name $table --account-name $StorageAccountName --account-key $key --filter "PartitionKey eq '$PartitionKey'" -o table
