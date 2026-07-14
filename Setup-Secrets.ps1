# Run this once, interactively, yourself, on each machine (Windows PowerShell 5.1+ or pwsh
# on Mac/Linux). It:
#   1. Registers a local Microsoft.PowerShell.SecretStore vault, if one isn't already set up
#      for this account, and configures it for unattended access (no master password) so the
#      scheduled/cron job can run without anyone present to unlock it.
#   2. Prompts for and stores the Brevo API key in that vault.
#   3. Prompts for the from/to email addresses and writes them to config.json (kept out of
#      git via .gitignore -- this is per-person local config, not something to commit).
#
# Requires the Microsoft.PowerShell.SecretManagement and Microsoft.PowerShell.SecretStore
# modules. Install them first if needed:
#   Install-Module Microsoft.PowerShell.SecretManagement, Microsoft.PowerShell.SecretStore -Scope CurrentUser

$scriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $scriptDir 'config.json'
$vaultName  = 'HuggingNewsVault'

if (-not (Get-SecretVault -Name $vaultName -ErrorAction SilentlyContinue)) {
    Write-Host "Registering secret vault '$vaultName'..."
    Register-SecretVault -Name $vaultName -ModuleName Microsoft.PowerShell.SecretStore -DefaultVault

    Write-Host "The first time this vault is created, SecretStore requires a one-time password"
    Write-Host "before it will accept 'no password' going forward. Enter anything for it below --"
    Write-Host "it becomes irrelevant once we disable the password requirement in the next step."
    Set-SecretStoreConfiguration -Authentication None -Interaction None -Confirm:$false
}

$apiKeySecure = Read-Host -Prompt 'Paste the Brevo API key (starts with xkeysib-)' -AsSecureString
$apiKeyPlain = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto(
    [System.Runtime.InteropServices.Marshal]::SecureStringToGlobalAllocUnicode($apiKeySecure)
)
Set-Secret -Name BrevoApiKey -Secret $apiKeyPlain -Vault $vaultName
Write-Host "Saved Brevo API key to vault '$vaultName'."

$fromAddress = Read-Host -Prompt 'From address (the sender you verified in Brevo)'
$toAddress   = Read-Host -Prompt 'To address (where the daily digest should be sent)'

@{ fromAddress = $fromAddress; toAddress = $toAddress } | ConvertTo-Json | Set-Content -Path $configPath
Write-Host "Saved $configPath"
