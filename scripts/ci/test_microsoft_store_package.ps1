# Installs the test copy of the Microsoft Store package on a Windows runner and
# uses it like a reader would. Each scenario is its own job, so they run side
# by side. Pictures and logs go to -Results.
param(
    [Parameter(Mandatory)][ValidateSet('app', 'alongside', 'certification')][string]$Scenario,
    [Parameter(Mandatory)][string]$Package,
    [Parameter(Mandatory)][string]$Certificate,
    [string]$Results = 'store-test-results'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
New-Item -ItemType Directory -Force $Results | Out-Null
$Results = (Resolve-Path $Results).Path
$script:checks = [System.Collections.Generic.List[object]]::new()

function Check([string]$Name, [bool]$Passed, [string]$Detail = '') {
    $script:checks.Add([pscustomobject]@{ Check = $Name; Passed = $Passed; Detail = $Detail })
    Write-Host "$(if ($Passed) { 'PASS' } else { 'FAIL' })  $Name  $Detail"
}

function Wait-Until([scriptblock]$Condition, [int]$Seconds = 30) {
    $end = (Get-Date).AddSeconds($Seconds)
    do {
        $value = & $Condition
        if ($value) { return $value }
        Start-Sleep -Milliseconds 400
    } while ((Get-Date) -lt $end)
    return $null
}

# PowerShell 7 reaches the package commands only through Windows PowerShell.
Import-Module Appx -UseWindowsPowerShell -WarningAction SilentlyContinue
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Screen32 {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int a, b, c, d, e, f, g, h; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsW(ref DEVMODE mode, int flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);
  public static int Resize(int width, int height) {
    var mode = new DEVMODE(); mode.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    mode.dmFields = 0x80000 | 0x100000; mode.dmPelsWidth = width; mode.dmPelsHeight = height;
    return ChangeDisplaySettingsW(ref mode, 0); }
  public static void Click(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(120);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(4, 0, 0, 0, UIntPtr.Zero); }
}
'@

function Save-Picture([string]$Name) {
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $image = [System.Drawing.Bitmap]::new($bounds.Width, $bounds.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($image)
    try {
        $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
        $image.Save((Join-Path $Results "$Name.png"))
    } catch { Write-Warning "No picture ${Name}: $_" } finally { $graphics.Dispose(); $image.Dispose() }
}

function Get-StoreApp { Get-Process ChessEverStore -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1 }

function Get-Labels {
    # Flutter answers accessibility questions once somebody asks.
    $app = Get-StoreApp
    if (-not $app) { return @() }
    $root = [Windows.Automation.AutomationElement]::FromHandle($app.MainWindowHandle)
    @($root.FindAll('Descendants', [Windows.Automation.Condition]::TrueCondition) |
        Where-Object { $_.Current.Name -and -not $_.Current.BoundingRectangle.IsEmpty })
}

function Save-Labels([string]$Name) {
    Get-Labels | ForEach-Object {
        $box = $_.Current.BoundingRectangle
        '{0,5} {1,5} {2,5} {3,5}  {4}  {5}' -f [int]$box.X, [int]$box.Y, [int]$box.Width, [int]$box.Height, $_.Current.ControlType.ProgrammaticName, ($_.Current.Name -replace '\s+', ' ')
    } | Set-Content (Join-Path $Results "$Name.labels.txt")
}

function Press([string]$Pattern, [int]$Seconds = 20) {
    $found = Wait-Until { Get-Labels | Where-Object { $_.Current.Name -match $Pattern } | Select-Object -First 1 } $Seconds
    if (-not $found) { Write-Warning "Nothing named /$Pattern/ on the screen"; return $false }
    $box = $found.Current.BoundingRectangle
    [Screen32]::Click([int]($box.X + $box.Width / 2), [int]($box.Y + $box.Height / 2))
    Start-Sleep -Milliseconds 900
    return $true
}

function Install-Test {
    Import-Certificate -FilePath $Certificate -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
    Add-AppxPackage -Path $Package
    $installed = Get-AppxPackage | Where-Object Name -like '*StoreTest*' | Select-Object -First 1
    if (-not $installed) { throw 'the package did not install' }
    return $installed
}

function Finish {
    $script:checks | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $Results "$Scenario.json")
    $script:checks | Format-Table -AutoSize | Out-String -Width 220 | Tee-Object -Append -FilePath (Join-Path $Results "$Scenario.txt") | Write-Host
    $failed = @($script:checks | Where-Object { -not $_.Passed })
    if ($failed.Count) { Write-Host "::error::$($failed.Count) check(s) failed: $($failed.Check -join '; ')"; exit 1 }
}

Write-Host "Screen: $([Screen32]::Resize(1920, 1080))"

if ($Scenario -eq 'certification') {
    $kit = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\App Certification Kit\appcert.exe'
    if (-not (Test-Path $kit)) { throw 'The Windows App Certification Kit is not on this runner.' }
    Import-Certificate -FilePath $Certificate -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
    $report = Join-Path $Results 'certification.xml'
    & $kit reset | Out-Null
    & $kit test -appxpackagepath (Resolve-Path $Package).Path -reportoutputpath $report | Tee-Object (Join-Path $Results 'certification.log') | Select-Object -Last 40
    if (-not (Test-Path $report)) { throw 'The certification kit wrote no report.' }
    $xml = [xml](Get-Content $report -Raw)
    foreach ($test in $xml.SelectNodes('//TEST')) {
        $outcome = $test.SelectSingleNode('RESULT').InnerText.Trim()
        $optional = $test.GetAttribute('OPTIONAL') -eq 'TRUE'
        $messages = @($test.SelectNodes('.//MESSAGE') | ForEach-Object { $_.GetAttribute('TEXT') }) | Select-Object -First 6
        Check "$($test.GetAttribute('NAME'))$(if ($optional) { ' (optional)' })" ($outcome -ne 'FAIL' -or $optional) "$outcome $($messages -join ' | ')"
    }
    Write-Host "Overall: $($xml.REPORT.OVERALL_RESULT)"
    Finish
    return
}

$roaming = Join-Path $env:APPDATA 'ChessEver'
if ($Scenario -eq 'alongside') {
    # The website's own installer first, as an existing reader has it.
    $setup = Join-Path $env:RUNNER_TEMP 'Chessever-Setup.exe'
    curl.exe --fail --silent --show-error --location --output $setup https://chessever.com/updates/desktop/downloads/Chessever-Setup.exe
    if ($LASTEXITCODE -ne 0) { throw 'the website installer could not be downloaded' }
    Start-Process $setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/CHESSEVER_RELAUNCH=0' -Wait
    $website = Join-Path $env:LOCALAPPDATA 'Programs\ChessEver\Chessever.exe'
    Start-Process $website
    $first = Wait-Until { Get-Process Chessever -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0 } 60
    Check 'website edition starts' ([bool]$first)
    Start-Sleep 8
}

$installed = Install-Test
$family = $installed.PackageFamilyName
$appId = "$family!ChessEver"
$private = Join-Path $env:LOCALAPPDATA "Packages\$family"
Check 'package installs' $true "$($installed.PackageFullName)"

# Through the shell, the way the Start menu does it.
$clock = [Diagnostics.Stopwatch]::StartNew()
Start-Process explorer.exe "shell:AppsFolder\$appId"
$app = Wait-Until { Get-StoreApp } 60
Check 'app starts' ([bool]$app) "window after $([math]::Round($clock.Elapsed.TotalSeconds, 1)) s"
if (-not $app) { Save-Picture 'no-window'; Finish; return }
Check 'runs from the package' ($app.Path -like "$($installed.InstallLocation)*") $app.Path
[void][Screen32]::ShowWindow($app.MainWindowHandle, 3)
[void][Screen32]::SetForegroundWindow($app.MainWindowHandle)
Start-Sleep 10
Save-Picture '1-start'
Save-Labels '1-start'

$data = Join-Path $private 'LocalCache\Roaming\ChessEver\ChessEver Store'
$databases = Wait-Until { Get-ChildItem $data -Filter '*.db*' -ErrorAction SilentlyContinue } 20
Check 'data lands in the package''s own folder' ([bool]$databases) (@($databases | ForEach-Object Name) -join ', ')
Check 'nothing written to the real AppData' (-not (Test-Path (Join-Path $roaming 'ChessEver Store')))

if ($Scenario -eq 'alongside') {
    $site = Get-Process Chessever -ErrorAction SilentlyContinue
    Check 'both editions run at once' ([bool]$site -and [bool](Get-StoreApp))
    $ports = Get-NetTCPConnection -State Listen -LocalAddress 127.0.0.1 -ErrorAction SilentlyContinue | Where-Object LocalPort -in 47683, 47685
    $owners = @($ports | ForEach-Object { "$($_.LocalPort)=$((Get-Process -Id $_.OwningProcess).ProcessName)" }) -join ', '
    Check 'each edition owns its own hand-over port' (@($ports).Count -eq 2) $owners
    $shared = Join-Path $private 'LocalCache\Roaming\ChessEver\ChessEver'
    Check 'the website edition''s data is not touched' (-not (Test-Path $shared))
    Save-Picture '2-both'
} else {
    . (Join-Path $PSScriptRoot 'microsoft_store_app_checks.ps1')
}

Get-Process ChessEverStore -ErrorAction SilentlyContinue | ForEach-Object { [void]$_.CloseMainWindow() }
$closed = Wait-Until { -not (Get-Process ChessEverStore -ErrorAction SilentlyContinue) } 25
Check 'closes by itself' ([bool]$closed)
Check 'no engine left running' (-not (Get-Process stockfish, lc0 -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$($installed.InstallLocation)*" }))
Get-Process ChessEverStore -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-AppxPackage $installed.PackageFullName
[void](Wait-Until { -not (Test-Path $private) } 20)
Check 'uninstall removes the program' (-not (Get-AppxPackage | Where-Object PackageFamilyName -eq $family) -and -not (Test-Path (Join-Path $installed.InstallLocation 'ChessEverStore.exe')))
Check 'uninstall removes its data' (-not (Test-Path $private))
Check 'nothing left in the real AppData' (-not (Test-Path (Join-Path $roaming 'ChessEver Store')) -and -not (Test-Path (Join-Path $env:LOCALAPPDATA 'webview_all_windows\ChessEverStore')))
if ($Scenario -eq 'alongside') {
    Check 'the website edition still runs' ([bool](Get-Process Chessever -ErrorAction SilentlyContinue))
    $link = (Get-ItemProperty 'HKCU:\Software\Classes\chessever\shell\open\command' -ErrorAction SilentlyContinue).'(default)'
    Check 'its links still belong to it' ($link -like '*Chessever.exe*') $link
}
Finish
