# UCU Map Kit: bring a set-up kit project up to date. Run it from the kit folder you want the project to use, with Unity closed.
#   powershell -NoProfile -ExecutionPolicy Bypass -File <new kit folder>\setup\update-project.ps1 -Project <kit project> [-Ucu <UCU install>]
#     [-Unity <Unity.exe>]   default: Unity Hub's Editor of the kit's version (mapkit-common.ps1)
#     [-Work <folder>]       default: <project>\..\mapkit-work (logs, and the decompile when -Ucu is given)
#     [-NoCompile]           skip the closing batch compile (the next Editor open compiles instead)
# Always (the kit's own part, what changes with a new kit folder): the packages the kit pins (add_packages.py), UCU's layer
# and tag table, Assets/csc.rsp, the kit copied into Packages/com.ucu.mapkit (old kit files removed), its Editor code into
# Assets/MapKit/Editor (install_editor_code.py), and the URP assets with their script GUIDs (urp-assets.py).
# With -Ucu (after UCU updates, or to move the project to another UCU install): the game code decompiled again from that
# install and brought in keeping every script's GUID (refresh_game_code.py), so scenes keep their components; the game
# database and third-party DLLs copied again; MapKitLoader built again against it; ProjectSettings/MapKitGameCode.json
# rewritten. Not repeated: setup's project-settings run (step 6: it would reset the project's name) and the retail
# folder. Your maps, extracted maps, moods and MapKitOutput's map folders are not touched. Ends with UPDATE OK or exit 1.
param([Parameter(Mandatory)][string]$Project, [string]$Ucu = '', [string]$Unity = '', [string]$Work = '', [switch]$NoCompile)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'mapkit-common.ps1')
if (-not $Unity) { $Unity = Get-MapKitUnityDefault }
$kit = Split-Path $PSScriptRoot -Parent
$Project = (Resolve-Path $Project).Path.TrimEnd('\')
$pkg = Join-Path $Project 'Packages\com.ucu.mapkit'
if (-not $Work) { $Work = Join-Path (Split-Path $Project -Parent) 'mapkit-work' }
$logs = Join-Path $Work 'logs'

# Checks: nothing is written until they pass.
if (-not (Test-Path (Join-Path $pkg 'package.json')) -or -not (Test-Path (Join-Path $Project 'Assets\HBS-Decompiled'))) { throw "$Project is not a set-up kit project (no Packages\com.ucu.mapkit or Assets\HBS-Decompiled). Make one with new-project.ps1 or setup-project.ps1." }
if ($kit.TrimEnd('\').StartsWith($Project + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "Run update-project.ps1 from a kit folder outside the project (not from $kit): copy the new kit somewhere else first." }
if ((Get-Content -Raw "$kit\package.json") -notmatch '"name":\s*"com\.ucu\.mapkit"') { throw "$kit is not the UCU Map Kit (package.json)." }
if (Test-MapKitProjectOpen $Project) { throw "Unity has $Project open. Close it and run this again." }
if ($Ucu) { Assert-MapKitSetupChecks -Ucu $Ucu -Unity $Unity -Project $Project -NoRetail }
elseif (-not (Test-Path $Unity) -and -not $NoCompile) { throw "Unity $MapKitUnityVersion is not at $Unity (pass -Unity <Unity.exe>, or -NoCompile)." }
$from = ''; try { $from = (Get-Content -Raw (Join-Path $pkg 'package.json') | ConvertFrom-Json).version } catch {}
$to = ''; try { $to = (Get-Content -Raw (Join-Path $kit 'package.json') | ConvertFrom-Json).version } catch {}
$pver = ''; try { $pver = ((Get-Content (Join-Path $Project 'ProjectSettings\ProjectVersion.txt') | Where-Object { $_ -match '^m_EditorVersion:' }) -split ':\s*')[1].Trim() } catch {}
"kit $from -> $to ($kit); project Unity $pver; kit Unity $MapKitUnityVersion"
if ($pver -and $pver -ne $MapKitUnityVersion) { "The project was last opened with Unity $pver. The compile below opens it with $MapKitUnityVersion, which upgrades it; open it with $MapKitUnityVersion from then on." }
New-Item -ItemType Directory -Force $logs | Out-Null
$py = Get-MapKitPython
if (-not $py) { throw 'Python 3 does not run (py -3 or python): install it, then run this again.' }
function Invoke-Py { & $py[0] @($py | Select-Object -Skip 1) @args; if ($LASTEXITCODE) { throw "$($args[0]) failed (exit $LASTEXITCODE)." } }
$steps = if ($Ucu) { 9 } else { 6 }

"== 1/$steps packages"
Invoke-Py (Join-Path $PSScriptRoot 'add_packages.py') $Project
"== 2/$steps layer and tag table, Assets/csc.rsp"
Copy-Item (Join-Path $PSScriptRoot 'ProjectSettings~\TagManager.asset') "$Project\ProjectSettings\TagManager.asset" -Force
[IO.File]::WriteAllText("$Project\Assets\csc.rsp", "-warnaserror-:0619`n-langversion:12.0`n")
"== 3/$steps the kit into Packages/com.ucu.mapkit (old kit files removed), its Editor code into Assets/MapKit/Editor"
robocopy $kit $pkg /MIR /XD __pycache__ obj .git /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copying the kit failed (robocopy $LASTEXITCODE)." }
"kit files=$((Get-ChildItem $pkg -Recurse -File).Count)"
Invoke-Py (Join-Path $PSScriptRoot 'install_editor_code.py') $Project $pkg
$n = 4
if ($Ucu) {
    "== $n/$steps game code from $Ucu (decompiled into $Work\refresh, then brought in keeping every script's GUID)"
    $stage = Join-Path $Work 'refresh'
    if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
    New-Item -ItemType Directory -Force "$stage\Assets" | Out-Null
    & (Join-Path $PSScriptRoot 'decompile.ps1') -Ucu $Ucu -Project $stage -Work $Work
    Invoke-Py (Join-Path $PSScriptRoot 'fix-artefacts.py') "$stage\Assets\HBS-Decompiled"
    Invoke-Py (Join-Path $PSScriptRoot 'block-ns.py') "$stage\Assets"
    Invoke-Py (Join-Path $PSScriptRoot 'refresh_game_code.py') "$stage\Assets" "$Project\Assets"
    Remove-Item -Recurse -Force $stage
    Write-MapKitGameCode -Project $Project -Ucu $Ucu -Kit $kit
    $n++
}
"== $n/$steps URP assets and renderer-feature script GUIDs"
& $py[0] @($py | Select-Object -Skip 1) (Join-Path $PSScriptRoot 'urp-assets.py') $Project $pkg
if ($LASTEXITCODE) {
    if ($Ucu) { throw "urp-assets.py failed (exit $LASTEXITCODE)." }
    throw "urp-assets.py failed (exit $LASTEXITCODE): this kit names a UCU renderer feature the project's game code lacks. Update UCU, then run this again with -Ucu `"<UCU install>`"."
}
$n++
if ($Ucu) {
    "== $n/$steps MapKitLoader"
    Invoke-MapKitLoaderBuild -Kit $kit -Ucu $Ucu -Project $Project -Log (Join-Path $logs 'update-loader.log')
    $n++
    "== $n/$steps loader in the UCU install"
    $inst = Join-Path $Ucu 'Mods\MapKitLoader'
    if (Test-Path (Join-Path $inst 'MapKitLoader.dll')) { "$inst holds an older build: Test Map in UCU replaces it with this one (the kit's scripts never write to the UCU install)." }
    else { "$inst has no loader; Test Map in UCU installs it." }
    $n++
}
"== $n/$steps compile"
if ($NoCompile) { 'skipped (-NoCompile): open the project in Unity; the Console should show no red lines.'; "UPDATE OK (not compiled): $Project"; exit 0 }
$log = Join-Path $logs 'update-compile.log'
$t0 = Get-Date
$p = Start-Process -FilePath $Unity -ArgumentList "-batchmode -quit -projectPath `"$Project`" -logFile `"$log`"" -PassThru -WindowStyle Hidden
$p.WaitForExit()
while (Test-MapKitProjectOpen $Project) { Start-Sleep 5 }
$errors = @(Select-String -Path $log -Pattern 'error CS\d+')
"unity exit=$($p.ExitCode) secs=$([int]((Get-Date) - $t0).TotalSeconds) errorCS=$($errors.Count)"
$errors | Select-Object -First 10 | ForEach-Object { $_.Line }
if ($p.ExitCode -ne 0 -or $errors.Count) { "UPDATE FAILED at the compile; see $log."; exit 1 }
"UPDATE OK: $Project (log $log)"
