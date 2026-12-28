# The reader's steps for scripts/ci/test_microsoft_store_package.ps1 -Scenario app.
# Dot-sourced: uses its functions and $app, $installed, $family.
$inPackage = "$($installed.InstallLocation)\*"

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
$handler = (New-Object -ComObject Shell.Application).NameSpace((Split-Path $pgn)).ParseName((Split-Path $pgn -Leaf)).Verbs() | ForEach-Object Name
Write-Host "  PGN verbs: $($handler -join ', ')"
Start-Process $pgn
Start-Sleep 5
Save-Picture '2-pgn'
Check 'a PGN goes to the window that is already open' (@(Get-Process ChessEverStore).Count -eq 1) 'picture 2-pgn'

# The app's own engine plays a move on the analysis board (Space). The move list
# marks the played move in teal; before it there is none. A running engine
# process alone proves nothing.
Start-Process 'chessever://analysis'
Start-Sleep 9
[void][Screen32]::SetForegroundWindow($app.MainWindowHandle)
Save-Picture '3-analysis'
$before = Measure-Colour '3-analysis' 1212 0 105 135
[Screen32]::Key(0x20, 0)
Start-Sleep 2
Save-Picture '3b-engine-moved'
$after = Measure-Colour '3b-engine-moved' 1212 0 105 135
Check 'the engine plays a move on the board' ($before -lt 20 -and $after -gt 200) "marked points before $before, after $after"
Start-Process 'chessever://play'
Start-Sleep 4
Save-Picture '3c-play'

# Settings: no updates offered, and sign-in opens the provider in the browser.
Start-Process 'chessever://settings'
Start-Sleep 4
[void][Screen32]::SetForegroundWindow($app.MainWindowHandle)
Save-Picture '4-settings'
Press 324 394
Save-Picture '5-account'

# "Sign in with Apple" opens the provider's page in the default browser. Edge's
# own welcome would cover that page on a new computer.
New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Force | Set-ItemProperty -Name HideFirstRunExperience -Value 1 -Type DWord
Press 840 268
$title = Wait-Until {
    Get-Process msedge, chrome, firefox -ErrorAction SilentlyContinue | Where-Object MainWindowTitle -match 'Apple' | Select-Object -First 1 -ExpandProperty MainWindowTitle
} 40
Start-Sleep 2
Save-Picture '6-sign-in'
Check 'sign-in opens the provider''s page in the browser' ([bool]$title) "window title: $title"
Get-Process msedge, chrome, firefox -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

# TEMP pictures and the way to the 3D board
[void][Screen32]::SetForegroundWindow($app.MainWindowHandle)
Press 324 142
Press 1193 200 2
[Screen32]::Key(0x31, 0x11); Start-Sleep 4
Press 685 410 9
Press 268 72 2
1..19 | ForEach-Object { Press 1822 970 0.15 }
Start-Sleep 9
Save-Picture 'raw-dark-game'
Start-Process 'chessever://analysis'; Start-Sleep 4
Press 1290 1014 2
Press 1234 932 14
Save-Picture 'raw-3d-board'

# The 3D board is a web view; its files must stay in the package's folder.
Check 'web view files stay in the package' (Test-Path "$private\LocalCache\WebView")

# Every engine must answer with a move, not only start. Windows starts the
# programs of a package only from inside it.
$inside = Join-Path $env:RUNNER_TEMP 'ask-engines.ps1'
$answers = Join-Path $env:RUNNER_TEMP 'engine-answers.txt'
@"
`$root = '$($installed.InstallLocation)'
foreach (`$bot in @(
    @('Stockfish', "`$root\data\flutter_assets\assets\engine\windows\stockfish.exe", '', 'go depth 12'),
    @('Leela', "`$root\engines\leela\lc0.exe", "--weights=```"`$root\engines\leela\weights.pb.gz```"", 'go nodes 20'))) {
  try {
    `$start = New-Object Diagnostics.ProcessStartInfo `$bot[1], `$bot[2]
    `$start.UseShellExecute = `$false; `$start.RedirectStandardInput = `$true; `$start.RedirectStandardOutput = `$true
    `$process = [Diagnostics.Process]::Start(`$start)
    'uci', 'isready', 'position startpos moves e2e4', `$bot[3] | ForEach-Object { `$process.StandardInput.WriteLine(`$_) }
    while (`$null -ne (`$line = `$process.StandardOutput.ReadLine())) { if (`$line -like 'bestmove*') { break } }
    `$process.Kill()
    Add-Content '$answers' "`$(`$bot[0]): `$line"
  } catch { Add-Content '$answers' "`$(`$bot[0]): `$_" }
}
Add-Content '$answers' 'done'
"@ | Set-Content $inside
Invoke-CommandInDesktopPackage -PackageFamilyName $family -AppId ChessEver -Command powershell.exe -Args "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $inside"
[void](Wait-Until { (Test-Path $answers) -and (Get-Content $answers) -contains 'done' } 45)
$said = if (Test-Path $answers) { @(Get-Content $answers) } else { @() }
foreach ($name in 'Stockfish', 'Leela') {
    $line = "$($said -like "${name}:*")"
    Check "$name answers with a move" ($line -match 'bestmove [a-h][1-8][a-h][1-8]') $line
}
Check 'the Maia model is in the package' ((Get-Item (Join-Path $installed.InstallLocation 'engines\maia\maia3_simplified.onnx')).Length -eq 45683686)
