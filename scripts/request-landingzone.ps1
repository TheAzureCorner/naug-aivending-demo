<#
.SYNOPSIS
Sends a landing zone request payload from CLI to the serverless agent endpoint.

.DESCRIPTION
Sends an HTTP POST request to the deployed Function serverless agent endpoint.
If approval checks pass, the agent dispatches the GitHub deployment workflow.

.PARAMETER FunctionBaseUrl
Base URL for the deployed Function App (without route path).

.PARAMETER TicketId
Approval ticket RowKey to evaluate.

.PARAMETER PartitionKey
Approval ticket PartitionKey to evaluate.

.PARAMETER Scenario
Scenario value sent in the request payload.

.PARAMETER Architecture
Application landing zone architecture requested for deployment.

.PARAMETER Prefix
Naming prefix passed to the deployment workflow.

.PARAMETER OpenAiLocation
Azure OpenAI region input passed to the deployment workflow.

.PARAMETER VnetCidr
VNet CIDR passed to the deployment workflow.

.PARAMETER WorkloadSubnetCidr
Workload subnet CIDR passed to the deployment workflow.

.PARAMETER PrivateEndpointSubnetCidr
Private endpoint subnet CIDR passed to the deployment workflow.

.PARAMETER FirewallPrivateIp
Firewall private IP passed to the deployment workflow.

.PARAMETER Budget
Monthly budget amount in GBP passed to the deployment workflow.

.PARAMETER CreateAdevIdentity
When provided, creates an Entra app registration and stores values in the vended Key Vault.

.PARAMETER CreateNewSubscription
When provided, the workflow creates a new subscription before deploying.

.PARAMETER SubscriptionDisplayName
Display name used for the new subscription.

.PARAMETER SubscriptionAliasName
Optional alias name for subscription vending.

.PARAMETER BillingScope
Billing scope used when creating a new subscription alias.

.PARAMETER FunctionKey
Function key used when endpoint auth level is set to function.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$FunctionBaseUrl,

    [Parameter(Mandatory = $true)]
    [string]$TicketId,

    [string]$PartitionKey = "naug-demo",
    [ValidateSet("baseline", "ai")]
    [string]$Scenario = "baseline",
    [ValidateSet("baseline", "ai")]
    [string]$Architecture = "baseline",
    [string]$Prefix = "naugdemo",
    [string]$OpenAiLocation = "swedencentral",
    [string]$VnetCidr = "10.20.0.0/16",
    [string]$WorkloadSubnetCidr = "10.20.1.0/24",
    [string]$PrivateEndpointSubnetCidr = "10.20.2.0/24",
    [string]$FirewallPrivateIp = "10.10.0.4",
    [string]$Budget = "",
    [switch]$CreateAdevIdentity,
    [switch]$CreateNewSubscription,
    [string]$SubscriptionDisplayName = "",
    [string]$SubscriptionAliasName = "",
    [string]$BillingScope = "",
    [string]$FunctionKey
)

$ErrorActionPreference = "Stop"

$uri = "$FunctionBaseUrl/api/agent/landingzone-request"
$payload = @{
    ticketId                  = $TicketId
    partitionKey              = $PartitionKey
    scenario                  = $Scenario
    architecture              = $Architecture
    prefix                    = $Prefix
    openaiLocation            = $OpenAiLocation
    vnetCidr                  = $VnetCidr
    workloadSubnetCidr        = $WorkloadSubnetCidr
    privateEndpointSubnetCidr = $PrivateEndpointSubnetCidr
    firewallPrivateIp         = $FirewallPrivateIp
    budget                    = $Budget
    createAdevIdentity        = [bool]$CreateAdevIdentity
    createNewSubscription     = [bool]$CreateNewSubscription
    subscriptionDisplayName   = $SubscriptionDisplayName
    subscriptionAliasName     = $SubscriptionAliasName
    billingScope              = $BillingScope
} | ConvertTo-Json

$headers = @{}
if ($FunctionKey) {
    $headers["x-functions-key"] = $FunctionKey
}

$response = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -ContentType "application/json" -Body $payload
$response | ConvertTo-Json -Depth 10
