# HuggingNews daily digest

Scrapes today's story list from https://huggingnews.com/ and emails it daily.
(Source tip for the site: shared in the vibecoders Slack channel.)

Works on Windows (Windows PowerShell 5.1+) and Mac/Linux (`pwsh`, PowerShell 7+).

## Files

- `Send-HuggingNewsDigest.ps1` — scrapes the page, builds the email body, sends via Brevo's HTTPS API. This is the script the scheduled job runs.
- `Setup-Secrets.ps1` — run once, by hand, on each machine. Registers a local secret vault, stores your Brevo API key in it, and writes `config.json` with your from/to addresses.
- `config.example.json` — template `config.json` should follow. `config.json` itself is gitignored since it's per-person.
- `com.huggingnews.digest.plist.example` — launchd template for scheduling on Mac.
- `digest.log` — one line per run, `OK` or `ERROR`. Check here first if a morning email doesn't show up.

## One-time setup

**Prerequisites:**
- Windows: nothing extra — Windows PowerShell 5.1 (built in) is enough.
- Mac/Linux: install PowerShell 7 first (`brew install powershell`), then run everything below with `pwsh` instead of `powershell.exe`.
- Both: `Install-Module Microsoft.PowerShell.SecretManagement, Microsoft.PowerShell.SecretStore -Scope CurrentUser`

**Brevo account (shared step, one signup covers whichever address you send from):**
1. Sign up at brevo.com (free plan: 300 emails/day, no trial expiration).
2. **Settings → Senders & IP → Add a Sender** — verify the address you're sending *from* (e.g. `minnie.mouse@gmail.com`). Brevo emails a confirmation link to that inbox; click it.
3. **Settings → SMTP & API → API Keys tab** (not the SMTP tab — see gotcha below) → **Generate a new API key** → copy it (shown once, starts with `xkeysib-`).

**Local setup:**
```powershell
cd huggingnews-digest
Setup-Secrets.ps1
```
This will:
- Register a local `HuggingNewsVault` secret vault if one doesn't exist yet, and configure it for unattended access (no master password) — necessary so the daily scheduled job can run with nobody there to unlock it. The very first time the vault is created, it'll ask you to enter *some* password before it can be reconfigured to need none going forward — anything works there, it's discarded immediately after.
- Prompt for the Brevo API key and store it in the vault.
- Prompt for your from/to addresses and write them to `config.json`.

Test it manually:
```powershell
powershell -ExecutionPolicy Bypass -File .\Send-HuggingNewsDigest.ps1   # Windows
pwsh -File ./Send-HuggingNewsDigest.ps1                                  # Mac/Linux
```

## Scheduling

**Windows (Task Scheduler):**
```powershell
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-ExecutionPolicy Bypass -File "<full path to>\Send-HuggingNewsDigest.ps1"'
$trigger = New-ScheduledTaskTrigger -Daily -At 7:00AM
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable
Register-ScheduledTask -TaskName "HuggingNewsDigest" -Action $action -Trigger $trigger -Settings $settings -Description "Scrapes huggingnews.com daily and emails a story digest"
```
`-StartWhenAvailable` means a missed run (laptop asleep at 7 AM) fires as soon as the machine's back online instead of skipping the day.

**Mac (launchd):**
```bash
cp com.huggingnews.digest.plist.example ~/Library/LaunchAgents/com.huggingnews.digest.plist
# edit that copy: fill in your username and the output of `which pwsh`
launchctl load ~/Library/LaunchAgents/com.huggingnews.digest.plist
```

## Gotchas (why it's built this way)

- **Why not Gmail SMTP?** Raw SMTP (port 587) is blocked outbound on corporate networks fairly often — the TCP connection opens but the STARTTLS/AUTH handshake hangs forever. Any fix has to go over HTTPS instead of SMTP, which is why this uses an email API rather than `Send-MailMessage`.
- **Why not SendGrid?** Its free tier is only a 60-day trial now, not permanently free — it'd silently stop working two months in. Brevo's free tier (300 emails/day) has no expiration.
- **Brevo has two different keys that look similar** — an "SMTP key" (for raw SMTP auth, which is exactly what's blocked above) and a separate "API key" under the **API Keys** tab (for the HTTPS REST API, prefixed `xkeysib-`). Grabbing the SMTP key by mistake gives a `401 Unauthorized` / "Key not found" error from the API.
- **Why a secret vault instead of a plain credential file?** The original version used Windows' DPAPI (`Export-Clixml`) to encrypt the API key, which only works on Windows. `Microsoft.PowerShell.SecretManagement` + `Microsoft.PowerShell.SecretStore` do the same job (encrypted at rest, unlocked without a password prompt for unattended runs) on Windows, Mac, and Linux alike, so the same script works everywhere.
- **Why does `config.json` hold the email addresses instead of them being hardcoded?** This repo is public — hardcoding a real personal address in a committed script would publish it. `config.json` is gitignored and generated locally by `Setup-Secrets.ps1`, so each person's real addresses stay off GitHub; `config.example.json` shows the shape.
- **Why might the digest need to go to a personal address instead of a work one?** Sending from a personal Gmail address through a third-party relay (Brevo) fails SPF/DKIM alignment for the `gmail.com` domain. Some corporate mail security (Microsoft 365, in one case observed) silently quarantines it — not in Junk, just gone — rather than flag it as spam in the normal way. If your work digest never arrives and isn't in spam either, try pointing `toAddress` at a personal inbox instead of fighting your company's mail filtering for a personal automation.
