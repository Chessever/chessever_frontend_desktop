# The reader's steps for scripts/ci/test_microsoft_store_package.ps1 -Scenario app.
# Dot-sourced: uses its functions and $app, $installed, $appId.

# First start: Apple sign-in opens the provider's page in the default browser.
if (Press 'with Apple' 25) {
    $browser = Wait-Until {
        Get-CimInstance Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe' OR Name='firefox.exe'" |
            Where-Object { $_.CommandLine -match 'auth/v1/authorize|appleid\.apple\.com' } | Select-Object -First 1
    } 30
    Start-Sleep 6
    Save-Picture '1b-sign-in'
    Check 'the sign-in page opens in the browser' ([bool]$browser) "$(if ($browser) { $browser.Name })"
    Get-Process msedge, chrome, firefox -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
} else { Check 'the sign-in page opens in the browser' $false 'no Apple button on the first screen' }
[void][Screen32]::SetForegroundWindow($app.MainWindowHandle)
[void](Press 'Continue as guest' 10)
Start-Sleep 6
Save-Picture '1c-guest'
Save-Labels '1c-guest'

# A PGN opened from Explorer, while the app already runs.
$pgn = Join-Path $env:RUNNER_TEMP 'store-check.pgn'
@'
[Event "Store check"]
[Site "GitHub"]
[Date "2026.12.28"]
[Round "1"]
[White "Morphy, Paul"]
[Black "Duke Karl"]
[Result "1-0"]

1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7
8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7
14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8# 1-0
'@ | Set-Content $pgn -Encoding ascii
$before = @(Get-Process ChessEverStore).Count
Start-Process $pgn
Start-Sleep 8
Save-Picture '2-pgn'
Save-Labels '2-pgn'
Check 'a PGN opens in the running app' ([bool](Get-Labels | Where-Object { $_.Current.Name -match 'Morphy|store-check|Store check' }))
Check 'it hands over to the open window' (@(Get-Process ChessEverStore).Count -eq $before)

# A chessever:// link reaches the open window.
Start-Process 'chessever://play'
Start-Sleep 6
Save-Picture '3-play'
Save-Labels '3-play'

# Settings must not offer updates.
Start-Process 'chessever://settings'
Start-Sleep 5
Save-Picture '4-settings'
Save-Labels '4-settings'
$names = @(Get-Labels | ForEach-Object { $_.Current.Name })
Check 'settings open from a link' ([bool]($names -match 'Settings|Account|Board'))
Check 'settings show no updates' (-not ($names -match '^Updates?$|Check for updates'))
