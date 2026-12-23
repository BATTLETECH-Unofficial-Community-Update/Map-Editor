# UCU Map Kit doctor: checks this computer for everything the kit needs, one line per check with the exact fix.
# Read-only: it writes nothing, installs nothing and makes no network call. Windows PowerShell 5.1.
#   powershell -NoProfile -ExecutionPolicy Bypass -File <kit folder>\setup\doctor.ps1 [-Ucu <UCU install>] [-Retail <retail BATTLETECH install>]
#     -Ucu, -Retail and -AssetManager default to what the kit's Editor windows last remembered on this computer, if anything
#     [-Project <Unity project>]       a project to be made (new-project.ps1) or one already set up; for disk space and path
#                                      length, and for a set-up project, whether its game code and loader match the UCU install
#     [-Unity <Unity.exe>]             default: Unity Hub's Editor of the kit's version under Program Files
#     [-AssetManager <AssetRipper.CLI.dll>]   the Mapkit Asset Manager you built, to check it is there
# Groups: "setup" (required: setup-project.ps1 runs the same checks and stops on a failure), "to extract retail maps",
# "optional" (ffmpeg, urban maps only) and "this project". Exit 0: nothing failed. Exit 1: a setup check failed.
# Exit 2: setup can run, but a check of another group failed (extraction, or the project needs update-project.ps1).
param([string]$Ucu = '', [string]$Retail = '', [string]$Project = '', [string]$Unity = '', [string]$AssetManager = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'mapkit-common.ps1')
$kit = Split-Path $PSScriptRoot -Parent
if (-not $Unity) { $Unity = Get-MapKitUnityDefault }
$remembered = @()
if (-not $Ucu) { $Ucu = Get-MapKitEditorPref 'UCU.MapKit.InstallFolder'; if ($Ucu) { $remembered += "UCU $Ucu" } }
if (-not $Retail) { $Retail = Get-MapKitEditorPref 'UCU.MapKit.RetailInstall'; if ($Retail) { $remembered += "retail $Retail" } }
if (-not $AssetManager) { $AssetManager = Get-MapKitEditorPref 'UCU.MapKit.AssetManager'; if ($AssetManager) { $remembered += "Asset Manager $AssetManager" } }
"UCU Map Kit doctor: kit $kit, for Unity $MapKitUnityVersion and UCU $MapKitUcuRelease"
if ($remembered.Count) { "Using what the kit's Editor windows remembered on this computer: $($remembered -join '; ')" }

$setup = @(Get-MapKitSetupChecks -Ucu $Ucu -Retail $Retail -Unity $Unity -Project $Project)
$extract = @(Get-MapKitExtractChecks -AssetManager $AssetManager)
$optional = @(Get-MapKitOptionalChecks)

# A project that is already set up: does what it was built from still match?
$proj = @()
if ($Project -and (Test-Path (Join-Path $Project 'Packages\com.ucu.mapkit\package.json'))) {
    $g = 'project'
    $pv = ''; try { $pv = (Get-Content -Raw (Join-Path $Project 'Packages\com.ucu.mapkit\package.json') | ConvertFrom-Json).version } catch {}
    $kv = ''; try { $kv = (Get-Content -Raw (Join-Path $kit 'package.json') | ConvertFrom-Json).version } catch {}
    $same = $false
    try { $same = (Get-MapKitSha512 (Join-Path $Project 'Packages\com.ucu.mapkit\setup\mapkit-common.ps1')) -eq (Get-MapKitSha512 (Join-Path $PSScriptRoot 'mapkit-common.ps1')) } catch {}
    if ($same) { $proj += New-MapKitCheck $g 'Kit in the project' 'ok' "kit $pv, the same as this kit folder" }
    else { $proj += New-MapKitCheck $g 'Kit in the project' 'warn' "the project holds kit $pv; this kit folder is $kv and differs" "To move the project to this kit: powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\update-project.ps1`" -Project `"$Project`"" }
    $pver = ''
    try { $pver = ((Get-Content (Join-Path $Project 'ProjectSettings\ProjectVersion.txt') | Where-Object { $_ -match '^m_EditorVersion:' }) -split ':\s*')[1].Trim() } catch {}
    if ($pver -eq $MapKitUnityVersion) { $proj += New-MapKitCheck $g 'Project Unity version' 'ok' $pver }
    else { $proj += New-MapKitCheck $g 'Project Unity version' 'fail' "the project was last opened with Unity $pver; this kit is for $MapKitUnityVersion" "Open the project once with Unity $MapKitUnityVersion (Unity Hub upgrades it), then run update-project.ps1 -Ucu" }
    $gc = Read-MapKitGameCode $Project
    if ($Ucu -and (Test-Path (Join-Path $Ucu 'Managed\Assembly-CSharp.dll'))) {
        $now = Get-MapKitSha512 (Join-Path $Ucu 'Managed\Assembly-CSharp.dll')
        $rel = Get-MapKitUcuRelease $Ucu
        $fix = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\update-project.ps1`" -Project `"$Project`" -Ucu `"$Ucu`""
        if (-not $gc) { $proj += New-MapKitCheck $g 'Game code' 'warn' 'the project does not record which UCU build its game code came from (set up before the kit kept ProjectSettings\MapKitGameCode.json)' "If UCU has updated since setup: $fix" }
        elseif ($gc.assemblyCSharpSha512 -eq $now) { $proj += New-MapKitCheck $g 'Game code' 'ok' "decompiled from this install's game code ($(if ($gc.ucuRelease) { "UCU $($gc.ucuRelease)" } else { 'an unknown build' }))" }
        else { $proj += New-MapKitCheck $g 'Game code' 'fail' "decompiled from $(if ($gc.ucuRelease) { "UCU $($gc.ucuRelease)" } else { 'another UCU build' }); this install is $(if ($rel) { "UCU $rel" } else { 'another build' })" "UCU has updated: $fix" }
    }
    $loaderDll = Join-Path $Project 'MapKitOutput\_loader\MapKitLoader\mod.json'
    $want = ''; try { $want = (Get-Content -Raw (Join-Path $kit 'Loader~\mod.json') | ConvertFrom-Json).Version } catch {}
    $have = ''; try { $have = (Get-Content -Raw $loaderDll | ConvertFrom-Json).Version } catch {}
    if (-not $have) { $proj += New-MapKitCheck $g 'MapKitLoader' 'warn' "not built in $Project\MapKitOutput\_loader" 'Test Map in UCU builds it; or update-project.ps1 -Ucu builds it' }
    elseif ($have -ne $want) { $proj += New-MapKitCheck $g 'MapKitLoader' 'warn' "the project's build is $have; this kit's Loader~ is $want" 'update-project.ps1 -Ucu builds it again (Test Map in UCU also rebuilds an older one)' }
    else { $proj += New-MapKitCheck $g 'MapKitLoader' 'ok' "$have built in MapKitOutput\_loader" }
}

''
'Setup (required)'
Write-MapKitChecks $setup
''
'To extract retail maps (Extract Retail Maps..., which New Map from Template needs for a biome)'
Write-MapKitChecks $extract
''
'Optional'
Write-MapKitChecks $optional
if ($proj.Count) { ''; "This project ($Project)"; Write-MapKitChecks $proj }
''
$failSetup = @($setup | Where-Object { $_.Status -eq 'fail' }).Count
$failOther = @(($extract + $proj) | Where-Object { $_.Status -eq 'fail' }).Count
if ($failSetup) { "DOCTOR: $failSetup setup check(s) failed. Setup will refuse to run until they are fixed."; exit 1 }
if ($failOther) { "DOCTOR: setup can run; $failOther other check(s) failed (see FIX)."; exit 2 }
"DOCTOR OK"
exit 0
