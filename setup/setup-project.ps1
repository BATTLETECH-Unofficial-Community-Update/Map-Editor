# UCU Map Kit setup: turn a new, empty Unity 7000.0.0a23 project into a kit project (README "Setup"). Run it with Unity closed:
#   powershell -NoProfile -ExecutionPolicy Bypass -File <kit folder>\setup\setup-project.ps1 -Ucu <UCU install> -Retail <retail BATTLETECH install> -Project <Unity project>
#     [-Unity <Unity.exe>]   default: Unity Hub's 7000.0.0a23 under Program Files
#     [-Work <folder>]       default: <project>\..\mapkit-work (the decompiler's output and setup's logs; outside the project)
#     [-Name <name>]         the project's name in Unity Hub, and its productName; default: the project folder's name
#     [-Company <name>]      its companyName; default: UCU Map Kit
# Needs Python 3 (py -3 or python), the .NET SDK 10 or later and ilspycmd 9.0.0.7889, and a UCU install with ModTek v4 in Mods\ModTek.
# Reads the UCU and retail installs, never writes to them.
# Steps, each one stops setup when it fails: 1 packages (add_packages.py), 2 the game's layer and tag table, 3 Assets/csc.rsp,
# 4 game code (decompile.ps1, fix-artefacts.py, block-ns.py; a Unity 7 CoreCLR player keeps Assembly-CSharp.dll and its managed
# assemblies in <UCU>\Managed, beside BattleTech.exe, not under BattleTech_Data), 5 the URP assets and the decompiled renderer
# features' script GUIDs (urp-assets.py, from setup/URP~ and setup/urp-script-guids.tsv, synced from UCU's Unity 7 game project),
# 6 project settings in batch mode (MapKitSetup.cs: Linear, .NET Framework API level, unsafe code, the URP pipeline asset on
# GraphicsSettings and every quality level, standalone static batching off, raw mesh buffers, Windows graphics APIs D3D12 then
# D3D11, the retail folder for Extract Retail Maps, the project's name and company), 7 the kit itself into
# Packages/com.ucu.mapkit and its Editor code (Editor~) into Assets/MapKit/Editor, 8 the loader mod MapKitLoader built from Loader~ with dotnet into
# <project>\MapKitOutput\_loader\MapKitLoader (where Test Map in UCU builds it), 9 the first compile (gate: Unity exit 0 and no
# `error CS`). Ends with SETUP OK or exit 1.
param([Parameter(Mandatory)][string]$Ucu, [Parameter(Mandatory)][string]$Retail, [Parameter(Mandatory)][string]$Project,
      [string]$Unity = (Join-Path $env:ProgramFiles 'Unity\Hub\Editor\7000.0.0a23\Editor\Unity.exe'), [string]$Work = '',
      [string]$Name = '', [string]$Company = '')
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot -Parent
$Project = (Resolve-Path $Project).Path.TrimEnd('\')
if (-not $Work) { $Work = Join-Path (Split-Path $Project -Parent) 'mapkit-work' }
$logs = Join-Path $Work 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null

# Checks first: nothing is written until all of them pass.
if (-not (Test-Path "$Ucu\Managed\Assembly-CSharp.dll")) { throw "Not a UCU install: $Ucu\Managed\Assembly-CSharp.dll is missing (a Unity 7 CoreCLR player keeps its managed assemblies in Managed, beside BattleTech.exe)." }
if (-not (Test-Path "$Ucu\Mods\ModTek\lib\0Harmony.dll")) { throw "$Ucu has no Mods\ModTek ($Ucu\Mods\ModTek\lib\0Harmony.dll is missing; MapKitLoader is built against it). Install ModTek v4 into $Ucu\Mods\ModTek (the kit README, Prerequisites, says where to get it): the Mod support box in UCU's installer installs only Doorstop and UCU's bootstrap, not ModTek." }
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw "The .NET SDK (dotnet) is not on PATH: setup builds MapKitLoader with it." }
if (-not (Test-Path "$Retail\BattleTech_Data")) { throw "Not a BATTLETECH install: $Retail\BattleTech_Data is missing." }
if (-not (Test-Path "$Project\Packages\manifest.json")) { throw "Not a Unity project: $Project\Packages\manifest.json is missing. Create the project with Unity 7000.0.0a23 first." }
if (-not (Select-String -Quiet -SimpleMatch 'm_EditorVersion: 7000.0.0a23' "$Project\ProjectSettings\ProjectVersion.txt")) { throw "The project is not a Unity 7000.0.0a23 project ($Project\ProjectSettings\ProjectVersion.txt)." }
if ((Test-Path "$Project\Packages\com.ucu.mapkit") -or (Test-Path "$Project\Assets\HBS-Decompiled")) { throw "Setup runs once, on a new project: $Project already has the kit or the game code." }
if ($kit.TrimEnd('\').StartsWith($Project + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "Run setup from a kit folder outside the project, not from $kit." }
if ((Get-Content -Raw "$kit\package.json") -notmatch '"name":\s*"com\.ucu\.mapkit"') { throw "$kit is not the UCU Map Kit (package.json)." }
if (-not (Test-Path $Unity)) { throw "Unity 7000.0.0a23 is not at $Unity (pass -Unity <Unity.exe>)." }
$rx = [regex]::Escape($Project) + '(["\s\\]|$)'
function Test-ProjectOpen { @(Get-CimInstance Win32_Process -Filter "Name='Unity.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.Replace('/', '\') -match $rx }).Count -gt 0 }
if (Test-ProjectOpen) { throw "Unity has $Project open. Close it and run setup again." }
$py = if (Get-Command py -ErrorAction SilentlyContinue) { @('py', '-3') } else { @('python') }
function Invoke-Py { & $py[0] @($py | Select-Object -Skip 1) @args; if ($LASTEXITCODE) { throw "$($args[0]) failed (exit $LASTEXITCODE)." } }

# One blocking batch Unity run (the kit's batch-unity.ps1 without its repo lookup): waits until no Unity process holds the project.
function Invoke-Unity([string]$Log, [string]$Extra) {
    $a = "-batchmode -quit -projectPath `"$Project`" -logFile `"$Log`" $Extra"
    "start $(Get-Date -Format o): $Unity $a"
    $p = Start-Process -FilePath $Unity -ArgumentList $a -PassThru -WindowStyle Hidden
    $p.WaitForExit()
    while (Test-ProjectOpen) { Start-Sleep 5 }
    "end $(Get-Date -Format o) unityExit=$($p.ExitCode) logBytes=$((Get-Item $Log).Length)"
    $p.ExitCode
}

"== 1/9 packages"
Invoke-Py (Join-Path $PSScriptRoot 'add_packages.py') $Project
"== 2/9 layer and tag table (UCU's ProjectSettings/TagManager.asset: bundle prefabs and the template use retail's layers)"
Copy-Item (Join-Path $PSScriptRoot 'ProjectSettings~\TagManager.asset') "$Project\ProjectSettings\TagManager.asset" -Force
"== 3/9 Assets/csc.rsp"
[IO.File]::WriteAllText("$Project\Assets\csc.rsp", "-warnaserror-:0619`n-langversion:12.0`n")
"== 4/9 game code"
& (Join-Path $PSScriptRoot 'decompile.ps1') -Ucu $Ucu -Project $Project -Work $Work
Invoke-Py (Join-Path $PSScriptRoot 'fix-artefacts.py') "$Project\Assets\HBS-Decompiled"
Invoke-Py (Join-Path $PSScriptRoot 'block-ns.py') "$Project\Assets"
"== 5/9 URP assets and renderer-feature script GUIDs"
Invoke-Py (Join-Path $PSScriptRoot 'urp-assets.py') $Project $kit
"== 6/9 project settings"
$stage = "$Project\Assets\MapKitSetup"
New-Item -ItemType Directory -Force "$stage\Editor" | Out-Null
[IO.File]::WriteAllText("$stage\Editor\MapKitSetup.cs", "#define MAPKIT_SETUP`n" + [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'MapKitSetup.cs')))
$log = Join-Path $logs 'setup-6-settings.log'
$named = $(if ($Name) { " -mapkitName `"$Name`"" }) + $(if ($Company) { " -mapkitCompany `"$Company`"" })
try { $out = Invoke-Unity $log "-executeMethod MapKitSetup.ApplySettings -mapkitRetail `"$Retail`"$named" }
finally { Remove-Item -Recurse -Force $stage, "$stage.meta" -ErrorAction SilentlyContinue }
$out | Select-Object -SkipLast 1
$line = Select-String -Path $log -Pattern '^MAPKIT_SETUP ' | Select-Object -Last 1
if ($out[-1] -ne 0 -or -not $line -or $line.Line -notmatch 'pipeline=UCU_URP_Asset .*batching=off .*meshBufferTarget=Raw .*apis=Direct3D12,Direct3D11 .*hubName=\S') { throw "Project settings failed (Unity exit $($out[-1])); see $log." }
$line.Line
"== 7/9 the kit into Packages/com.ucu.mapkit, its Editor code into Assets/MapKit/Editor"
robocopy $kit "$Project\Packages\com.ucu.mapkit" /E /XD __pycache__ obj .git /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copying the kit failed (robocopy $LASTEXITCODE)." }
"kit files=$((Get-ChildItem "$Project\Packages\com.ucu.mapkit" -Recurse -File).Count)"
# Unity 7 compiles no package script outside an assembly definition, and the kit's code (which uses the game code in the
# predefined Assembly-CSharp) cannot have one: its C# ships in Editor~ and is copied where Unity compiles it.
Invoke-Py (Join-Path $PSScriptRoot 'install_editor_code.py') $Project "$Project\Packages\com.ucu.mapkit"
"== 8/9 MapKitLoader (the loader mod every kit map needs; built from Loader~ against this UCU install)"
$lw = "$Project\MapKitOutput\_loader"
if (Test-Path $lw) { Remove-Item -Recurse -Force $lw }
New-Item -ItemType Directory -Force "$lw\src" | Out-Null
Copy-Item (Join-Path $kit 'Loader~\*') "$lw\src" -Include *.cs, *.csproj, mod.json
$log = Join-Path $logs 'setup-8-loader.log'
& { $ErrorActionPreference = 'Continue'   # a native stderr line under Stop would end setup before the exit code is read
    dotnet build "$lw\src\MapKitLoader.csproj" -c Release -nologo "-p:ManagedDir=$Ucu\Managed" "-p:HarmonyDll=$Ucu\Mods\ModTek\lib\0Harmony.dll" -o "$lw\MapKitLoader" *> $log }
if ($LASTEXITCODE -or -not (Test-Path "$lw\MapKitLoader\MapKitLoader.dll")) { throw "Building MapKitLoader failed (dotnet exit $LASTEXITCODE); see $log." }
"MapKitLoader: $lw\MapKitLoader (MapKitLoader.dll sha256 $((Get-FileHash "$lw\MapKitLoader\MapKitLoader.dll").Hash))"
"== 9/9 first compile"
$log = Join-Path $logs 'setup-9-compile.log'
$out = Invoke-Unity $log ''
$out | Select-Object -SkipLast 1
$errors = @(Select-String -Path $log -Pattern 'error CS\d+')
"errorCS=$($errors.Count)"
$errors | Select-Object -First 10 | ForEach-Object { $_.Line }
if ($out[-1] -ne 0 -or $errors.Count) { "SETUP FAILED at the first compile; see $log."; exit 1 }
# The kit's code compiles into Assembly-CSharp-Editor; without that assembly the kit's menus do not exist (Unity 7 compiled
# nothing of the kit while its code sat in the package).
if (-not (Test-Path "$Project\Library\ScriptAssemblies\Assembly-CSharp-Editor.dll")) { "SETUP FAILED: the first compile built no Assembly-CSharp-Editor.dll (the kit's code); see $log."; exit 1 }
"SETUP OK: $Project (log $log)"
