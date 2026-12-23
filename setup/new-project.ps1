# UCU Map Kit: make a kit project in one command. Checks the computer (the doctor's required checks), creates an empty Unity
# project in batch mode, waits for it, then runs setup-project.ps1 on it. Windows PowerShell 5.1; run it with Unity closed.
#   powershell -NoProfile -ExecutionPolicy Bypass -File <kit folder>\setup\new-project.ps1 -Project <new project folder> -Ucu <UCU install> -Retail <retail BATTLETECH install>
#     [-Unity <Unity.exe>]   default: Unity Hub's Editor of the kit's version (mapkit-common.ps1) under Program Files
#     [-Work <folder>] [-Name <name>] [-Company <name>]   passed to setup-project.ps1
#     [-CreateTimeoutMinutes <n>]   how long to wait for Unity to make the project (default 20)
# The project folder must not exist, or be empty. Name it after your map mod, for example C:\mk\mapKit_myMap: a short path
# matters (doctor.ps1, Path length). Unity must be signed in and licensed in Unity Hub first; batch mode cannot do that.
# Ends with SETUP OK (from setup-project.ps1) or a line that says what failed. Reads the UCU and retail installs, never writes to them.
param([Parameter(Mandatory)][string]$Project, [Parameter(Mandatory)][string]$Ucu, [Parameter(Mandatory)][string]$Retail,
      [string]$Unity = '', [string]$Work = '', [string]$Name = '', [string]$Company = '', [int]$CreateTimeoutMinutes = 20)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'mapkit-common.ps1')
if (-not $Unity) { $Unity = Get-MapKitUnityDefault }
$Project = [IO.Path]::GetFullPath($Project).TrimEnd('\')
$kit = Split-Path $PSScriptRoot -Parent
if ($kit.TrimEnd('\').StartsWith($Project + '\', [StringComparison]::OrdinalIgnoreCase) -or $Project.StartsWith($kit.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw "Keep the project and the kit folder apart: $Project and $kit are inside one another."
}
if ((Test-Path $Project) -and @(Get-ChildItem -Force $Project).Count) { throw "$Project already exists and is not empty. Pick a new folder (setup runs once, on a new project)." }

"== 1/3 checks (doctor.ps1's required checks)"
Assert-MapKitSetupChecks -Ucu $Ucu -Retail $Retail -Unity $Unity -Project $Project

"== 2/3 create the Unity $MapKitUnityVersion project $Project"
if (-not $Work) { $Work = Join-Path (Split-Path $Project -Parent) 'mapkit-work' }
New-Item -ItemType Directory -Force (Join-Path $Work 'logs') | Out-Null
$log = Join-Path $Work 'logs\new-project-create.log'
$t0 = Get-Date
$p = Start-Process -FilePath $Unity -ArgumentList "-batchmode -quit -createProject `"$Project`" -logFile `"$log`"" -PassThru -WindowStyle Hidden
# Unity can hand the work to another process and return at once (README, Setup step 2): wait for the manifest, then for
# every Unity process that has the project open to end.
$manifest = Join-Path $Project 'Packages\manifest.json'
$deadline = $t0.AddMinutes($CreateTimeoutMinutes)
while (-not (Test-Path $manifest) -and (Get-Date) -lt $deadline) {
    Start-Sleep 5
    if ($p.HasExited -and -not (Test-Path $manifest) -and -not (Test-MapKitProjectOpen $Project)) { Start-Sleep 10; break }
}
$p.WaitForExit()
while (Test-MapKitProjectOpen $Project) { if ((Get-Date) -gt $deadline) { break }; Start-Sleep 5 }
"unity exit=$($p.ExitCode) secs=$([int]((Get-Date) - $t0).TotalSeconds) log=$log"
if (-not (Test-Path $manifest)) {
    $hint = ''
    if ((Test-Path $log) -and (Select-String -Quiet -Path $log -Pattern 'licen[cs]e|sign in|entitlement' )) { $hint = ' The log mentions the licence: open Unity Hub, sign in and activate a licence (Unity Hub, Preferences, Licenses), then run this again on a new folder.' }
    throw "Unity did not make the project ($manifest is missing after $([int]((Get-Date) - $t0).TotalMinutes) minutes; Unity exit $($p.ExitCode)); see $log.$hint"
}

"== 3/3 setup-project.ps1"
$a = @{ Ucu = $Ucu; Retail = $Retail; Project = $Project; Unity = $Unity; Work = $Work }
if ($Name) { $a.Name = $Name }
if ($Company) { $a.Company = $Company }
& (Join-Path $PSScriptRoot 'setup-project.ps1') @a
