# Scrapes today's top story list from huggingnews.com and emails it via the Brevo HTTPS API.
# (Raw SMTP is commonly blocked outbound on corporate networks, so this uses HTTPS instead.)
# Runs on Windows PowerShell 5.1+ or pwsh (Mac/Linux) alike.
#
# Requires one-time setup via Setup-Secrets.ps1 (creates config.json + stores the Brevo API
# key in a Microsoft.PowerShell.SecretStore vault).

$ErrorActionPreference = 'Stop'

$scriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $scriptDir 'config.json'
$logPath    = Join-Path $scriptDir 'digest.log'
$url        = 'https://huggingnews.com/'

function Write-Log([string]$msg) {
    "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg" | Add-Content -Path $logPath
}

try {
    if (-not (Test-Path $configPath)) {
        throw "Missing config.json - run Setup-Secrets.ps1 first."
    }
    $config      = Get-Content $configPath -Raw | ConvertFrom-Json
    $fromAddress = $config.fromAddress
    $toAddress   = $config.toAddress
    $apiKey      = Get-Secret -Name BrevoApiKey -Vault HuggingNewsVault -AsPlainText

    $headers = @{
        'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'
    }
    $response = Invoke-WebRequest -Uri $url -Headers $headers -UseBasicParsing
    $html = $response.Content

    # The most recent <section> block on the page is today's day-group.
    $dayMatch = [regex]::Match(
        $html,
        '<h2 class="day-date">(.*?)</h2>.*?<div class="day-stories">(.*?)</div></section>',
        [System.Text.RegularExpressions.RegexOptions]::Singleline
    )
    if (-not $dayMatch.Success) {
        throw 'Could not find a day section in the page markup - site layout may have changed.'
    }
    $dayLabel    = $dayMatch.Groups[1].Value
    $storiesHtml = $dayMatch.Groups[2].Value

    $storyMatches = [regex]::Matches(
        $storiesHtml,
        '<a class="story-row-link" href="([^"]+)".*?<div class="story-title">(.*?)</div>',
        [System.Text.RegularExpressions.RegexOptions]::Singleline
    )
    if ($storyMatches.Count -eq 0) {
        throw 'Found a day section but no stories inside it - site layout may have changed.'
    }

    $items = foreach ($m in $storyMatches) {
        $link     = $m.Groups[1].Value
        $titleRaw = $m.Groups[2].Value

        $title = $titleRaw `
            -replace '<span class="new-flag">.*?</span>', '' `
            -replace '<span class="prev-flag"[^>]*>.*?</span>', '' `
            -replace '<[^>]+>', ''
        $title = [System.Net.WebUtility]::HtmlDecode($title).Trim()
        if ([string]::IsNullOrWhiteSpace($title)) { continue }

        $fullUrl = if ($link.StartsWith('http')) { $link } else { "https://huggingnews.com$link" }
        [PSCustomObject]@{ Title = $title; Url = $fullUrl }
    }

    if (-not $items -or $items.Count -eq 0) {
        throw 'Parsed zero usable stories after cleanup - site layout may have changed.'
    }

    $bodyLines = $items | ForEach-Object { "- $($_.Title)`n  $($_.Url)" }
    $body = "HuggingNews - $dayLabel`n`n" + ($bodyLines -join "`n`n")

    $emailPayload = @{
        sender      = @{ email = $fromAddress }
        to          = @(@{ email = $toAddress })
        subject     = "HuggingNews digest - $dayLabel"
        textContent = $body
    } | ConvertTo-Json -Depth 4

    Invoke-RestMethod -Uri 'https://api.brevo.com/v3/smtp/email' -Method Post `
        -Headers @{ 'api-key' = $apiKey; 'Content-Type' = 'application/json' } `
        -Body $emailPayload | Out-Null

    Write-Log "OK - sent $($items.Count) stories for $dayLabel"
}
catch {
    Write-Log "ERROR - $($_.Exception.Message)"
    throw
}
