<#
.SYNOPSIS
Publishes the Azure Function app code for the POC.

.DESCRIPTION
Runs Azure Functions Core Tools publish command from the function source directory
using remote build.

.PARAMETER ResourceGroupName
Resource group containing the target Function App.

.PARAMETER FunctionAppName
Name of the target Function App.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [string]$FunctionAppName
)

$ErrorActionPreference = "Stop"

Push-Location "$PSScriptRoot\..\src\function-app"
try {
    func azure functionapp publish $FunctionAppName --python --build remote
}
finally {
    Pop-Location
}

Write-Host "Function code deployed to $FunctionAppName"
