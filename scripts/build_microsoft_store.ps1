# Builds the Microsoft Store edition: one unsigned x64 MSIX. Microsoft signs it
# after the review. The website's Windows release
# (scripts/codemagic_build_windows_release.ps1) does not use this file.
#
# -Submission demands the real Partner Center identity and every client value.
# Without it the package is a test copy that Partner Center would refuse.
param(
    [string]$IdentityName = $env:MICROSOFT_STORE_IDENTITY_NAME,
    [string]$IdentityPublisher = $env:MICROSOFT_STORE_IDENTITY_PUBLISHER,
    [string]$PublisherDisplayName = $env:MICROSOFT_STORE_PUBLISHER_DISPLAY_NAME,
    [string]$Output = 'build\microsoft-store',
    [switch]$Submission
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo

function Invoke-Tool {
    param([Parameter(Mandatory)][string]$Tool, [Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
    & $Tool @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $Tool) failed with exit code $LASTEXITCODE" }
}

if ($Submission) {
    if (-not $IdentityName -or -not $IdentityPublisher -or -not $PublisherDisplayName) {
        throw 'A submission needs the three Product identity values from Partner Center.'
    }
} else {
    if (-not $IdentityName) { $IdentityName = 'ChessEver.StoreTest' }
    if (-not $IdentityPublisher) { $IdentityPublisher = 'CN=ChessEver Store Test' }
    if (-not $PublisherDisplayName) { $PublisherDisplayName = 'ChessEver Store Test' }
}

$versionLine = (Get-Content pubspec.yaml | Select-String '^version\s*:\s*(\d+\.\d+\.\d+)\+(\d+)' | Select-Object -First 1)
if (-not $versionLine) { throw 'pubspec.yaml has no x.y.z+build version' }
# The Store keeps the fourth number for itself.
$packageVersion = "$($versionLine.Matches[0].Groups[1].Value).0"

$defines = @('--dart-define=MICROSOFT_STORE=true', '--dart-define=CHESSEVER_SINGLE_INSTANCE_PORT=47685')
$always = @('SUPABASE_URL', 'SUPABASE_ANON_KEY', 'CHESSEVER_CLOUDFLARE_API_BASE')
$forSubmission = @('GOOGLE_DESKTOP_CLIENT_ID', 'GOOGLE_DESKTOP_CLIENT_SECRET', 'SENTRY_FLUTTER')
foreach ($name in $always + $forSubmission) {
    $value = [Environment]::GetEnvironmentVariable($name)
    if ($value) {
        $defines += "--dart-define=$name=$value"
    } elseif ($Submission -or $name -in $always) {
        throw "$name is required"
    } else {
        Write-Warning "$name is not set; this test copy works without it."
    }
}
$defines += '--dart-define=ANALYSIS_API_BASE=https://chessever-analysis.young-sun-69a8.workers.dev'

# The three slow, independent parts run side by side.
$engineCache = Join-Path $repo 'build\microsoft-store-downloads'
$engineStage = Join-Path $repo 'build\microsoft-store-engines'
if (Test-Path $engineStage) { Remove-Item $engineStage -Recurse -Force }
$engines = Start-Job -WorkingDirectory $repo -ScriptBlock {
    python scripts/prepare_microsoft_store_engines.py $using:engineStage $using:engineCache
    if ($LASTEXITCODE -ne 0) { throw 'preparing the engines failed' }
}
Invoke-Tool python scripts/ci/stage_onnxruntime.py windows

$env:CHESSEVER_MICROSOFT_STORE = '1'
Invoke-Tool flutter build windows --release @defines
Receive-Job $engines -Wait -AutoRemoveJob

$built = Join-Path $repo 'build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $built 'ChessEverStore.exe'))) { throw "ChessEverStore.exe is missing in $built" }

$Output = [IO.Path]::GetFullPath((Join-Path $repo $Output))
$stage = Join-Path $Output 'package'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Copy-Item (Join-Path $built '*') $stage -Recurse
Copy-Item $engineStage (Join-Path $stage 'engines') -Recurse
Get-ChildItem $stage -Recurse -File -Include '*.pdb', '*.lib', '*.exp' | Remove-Item -Force
# pubspec assets are shared by every platform; keep only this one's Stockfish.
foreach ($other in 'macos', 'linux') {
    $path = Join-Path $stage "data\flutter_assets\assets\engine\$other"
    if (Test-Path $path) { Remove-Item $path -Recurse -Force }
}
if (-not (Test-Path (Join-Path $stage 'data\flutter_assets\assets\engine\windows\stockfish.exe'))) {
    throw 'the Windows Stockfish is missing'
}

# Microsoft's C++ runtime goes in beside the program, so a fresh PC needs
# nothing else.
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products * -property installationPath
$runtime = Get-ChildItem (Join-Path $vs 'VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT') -Directory |
    Sort-Object { [version]$_.Parent.Parent.Name } | Select-Object -Last 1
if (-not $runtime) { throw 'the Visual C++ runtime files were not found' }
Copy-Item (Join-Path $runtime.FullName '*.dll') $stage -Force

$licenses = New-Item -ItemType Directory -Path (Join-Path $stage 'licenses')
Copy-Item LICENSE (Join-Path $licenses 'ChessEver-Stockfish-and-Lc0-GPL-3.0.txt')
Copy-Item licenses\*.txt $licenses
Copy-Item THIRD_PARTY_NOTICES.md (Join-Path $licenses 'Third-Party-Notices.md')

$manifest = [IO.File]::ReadAllText((Join-Path $repo 'windows\msix\AppxManifest.xml.in'))
foreach ($pair in @{
        '@IDENTITY_NAME@' = $IdentityName
        '@IDENTITY_PUBLISHER@' = $IdentityPublisher
        '@PUBLISHER_DISPLAY_NAME@' = $PublisherDisplayName
        '@VERSION@' = $packageVersion
    }.GetEnumerator()) {
    $manifest = $manifest.Replace($pair.Key, [Security.SecurityElement]::Escape($pair.Value))
}
[IO.File]::WriteAllText((Join-Path $stage 'AppxManifest.xml'), $manifest)
Copy-Item windows\msix\Assets (Join-Path $stage 'Assets') -Recurse

$sdk = Get-ChildItem (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin\10.*\x64\makeappx.exe') |
    Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
if (-not $sdk) { throw 'makeappx.exe was not found in the Windows SDK' }
$makepri = Join-Path $sdk.DirectoryName 'makepri.exe'
# Index the icons only; the app's own files are not Windows resources.
$priRoot = Join-Path $Output 'pri'
if (Test-Path $priRoot) { Remove-Item $priRoot -Recurse -Force }
New-Item -ItemType Directory $priRoot | Out-Null
Copy-Item (Join-Path $stage 'Assets') $priRoot -Recurse
$priConfig = Join-Path $Output 'priconfig.xml'
Invoke-Tool $makepri createconfig /cf $priConfig /dq en-US /pv 10.0.0 /o
Invoke-Tool $makepri new /pr $priRoot /cf $priConfig /mn (Join-Path $stage 'AppxManifest.xml') /of (Join-Path $stage 'resources.pri') /o

$msix = Join-Path $Output "ChessEver-$packageVersion-x64.msix"
Invoke-Tool $sdk.FullName pack /o /h SHA256 /d $stage /p $msix
Write-Host "Prepared $msix ($([math]::Round((Get-Item $msix).Length / 1MB)) MB)"
