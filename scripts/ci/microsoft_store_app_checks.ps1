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

# A chessever:// link reaches the open window. As Black, the bot moves first.
Start-Process 'chessever://play'
Start-Sleep 4
Get-Process stockfish, lc0 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  engine before the game: $($_.Path)" }
Press 922 480
Save-Picture '3-play'
Press 1738 602 1
$engine = Wait-Until { Get-Process stockfish -ErrorAction SilentlyContinue | Where-Object Path -like $inPackage | Select-Object -First 1 } 20
Check 'Play runs an engine from the package' ([bool]$engine) "$(if ($engine) { $engine.Path })"
Start-Sleep 8
Save-Picture '3b-bot-moved'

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

# Settings: no updates offered, and sign-in opens the provider in the browser.
Start-Process 'chessever://settings'
Start-Sleep 4
Save-Picture '4-settings'
