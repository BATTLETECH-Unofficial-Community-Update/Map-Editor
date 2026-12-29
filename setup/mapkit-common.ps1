# UCU Map Kit: what the setup scripts share. Dot-source it (. "$PSScriptRoot\mapkit-common.ps1"); it changes nothing.
# The versions the kit is built for live here and only here: doctor.ps1, new-project.ps1, update-project.ps1 and
# setup-project.ps1 read them. Windows PowerShell 5.1; ASCII only (5.1 reads a script without a BOM as ANSI).
# No check makes a network call or installs anything; each returns one line with the exact fix.

$MapKitUnityVersion = '7000.0.0b2'       # the Unity Editor the kit and UCU's Unity 7 line are built with
$MapKitUcuRelease   = '3.1.12-2B'        # the UCU release the kit's synced shaders and render settings come from (UCU-SYNC.tsv)
$MapKitIlspyVersion = '9.0.0.7889'       # fix-artefacts.py matches this decompiler's output
$MapKitDotnetSdkMin = 10                 # Loader~ and Mapkit Asset Manager target net10.0
$MapKitPythonPackages = @(               # to extract retail maps: import name, pip name, exact version or ''
    @('UnityPy', 'UnityPy', '1.25.0'), @('numpy', 'numpy', ''), @('imagecodecs', 'imagecodecs', ''),
    @('OpenEXR', 'OpenEXR', ''), @('PIL', 'Pillow', ''))
$MapKitSetupFreeGB   = 5                 # setup alone: 1.2 GB measured (project with Library 1.16 GB, work folder 0.04 GB;
                                         # new-project.ps1 on Unity 7000.0.0b2, 2026-12-23), with room for Unity's temp files
$MapKitExtractFreeGB = 30                # one retail map: its peak is up to 2.75 times its input (README, Disk space)

function Get-MapKitUnityDefault { Join-Path $env:ProgramFiles "Unity\Hub\Editor\$MapKitUnityVersion\Editor\Unity.exe" }

# A string the kit's Editor windows remembered for this Windows user (Unity's EditorPrefs, HKCU), or ''. The kit keeps the
# retail folder (UCU.MapKit.RetailInstall), the Asset Manager (UCU.MapKit.AssetManager) and the UCU install
# (UCU.MapKit.InstallFolder) there. Read with the registry API: Get-ItemProperty fails on the whole key when one of
# Unity's values does not convert.
function Get-MapKitEditorPref([string]$Name) {
    try {
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Unity Technologies\Unity Editor 5.x')
        if (-not $k) { return '' }
        $n = @($k.GetValueNames() | Where-Object { $_ -like "$($Name)_h*" }) | Select-Object -First 1
        if (-not $n) { return '' }
        $v = $k.GetValue($n)
        if ($v -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($v).TrimEnd([char]0) }
        return "$v"
    } catch { return '' }
}

function New-MapKitCheck([string]$Group, [string]$Name, [string]$Status, [string]$Detail, [string]$Fix = '') {
    # Status: ok, fail (stops what the group is for), warn (works, with a risk), skip (not checked, says why)
    [pscustomobject]@{ Group = $Group; Name = $Name; Status = $Status; Detail = $Detail; Fix = $Fix }
}

# Runs a program and returns its output lines, or nothing when it does not start or exits non-zero. Runs in the Windows
# folder: a global.json in the current folder (Unity 7 writes one into a project) pins an SDK and can make dotnet fail, and
# Python imports a stray .py from it (the temp folder is no better: one held an inspect.py that broke importlib.metadata).
function Invoke-MapKitQuiet([string]$Exe, [string[]]$Arguments) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    Push-Location $env:SystemRoot
    try {
        $out = & $Exe @Arguments 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) { return }
        return $out
    } catch { return } finally { Pop-Location; $ErrorActionPreference = $old }
}

# Python 3 as setup runs it: the py launcher (py -3), else python. Returns @(exe, args...) or $null.
function Get-MapKitPython {
    foreach ($c in @(@('py', '-3'), @('python'))) {
        if (-not (Get-Command $c[0] -ErrorAction SilentlyContinue)) { continue }
        $v = Invoke-MapKitQuiet $c[0] (@($c | Select-Object -Skip 1) + '--version')
        if ($v -and ($v -join ' ') -match 'Python 3\.') { return , $c }
    }
    return $null
}

function Get-MapKitIlspy {
    $il = "$env:USERPROFILE\.dotnet\tools\ilspycmd.exe"
    if (Test-Path $il) { return $il }
    $c = Get-Command ilspycmd -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}

function Get-MapKitSha512([string]$Path) { (Get-FileHash -Algorithm SHA512 -LiteralPath $Path).Hash.ToLowerInvariant() }

# The UCU release whose Assembly-CSharp.dll this install carries (setup/ucu-releases.tsv), or '' for a build the kit does not know.
function Get-MapKitUcuRelease([string]$Ucu) {
    $dll = Join-Path $Ucu 'Managed\Assembly-CSharp.dll'
    if (-not (Test-Path $dll)) { return '' }
    $h = Get-MapKitSha512 $dll
    foreach ($l in Get-Content (Join-Path $PSScriptRoot 'ucu-releases.tsv')) {
        if ($l.StartsWith('#') -or $l.StartsWith('release')) { continue }
        $f = $l -split "`t"
        if ($f.Count -ge 2 -and $f[1].Trim() -eq $h) { return $f[0] }
    }
    return ''
}

function Get-MapKitExeVersion([string]$Exe) {
    if (-not (Test-Path $Exe)) { return '' }
    $v = (Get-Item -LiteralPath $Exe).VersionInfo.ProductVersion
    if ($v) { return ($v -split '[ _]')[0] } else { return '' }
}

# The folder a path is on, or the nearest folder above it that exists (for a project that is not made yet).
function Get-MapKitExistingParent([string]$Path) {
    $p = [IO.Path]::GetFullPath($Path)
    while ($p -and -not (Test-Path -LiteralPath $p)) { $p = Split-Path $p -Parent }
    return $p
}

# --- the checks setup needs (setup-project.ps1 and new-project.ps1 stop on any 'fail' here) ---
function Get-MapKitSetupChecks([string]$Ucu, [string]$Retail, [string]$Unity, [string]$Project, [switch]$NoRetail) {
    $g = 'setup'
    if (-not $Unity) { $Unity = Get-MapKitUnityDefault }

    # Unity Editor
    if (-not (Test-Path $Unity)) {
        New-MapKitCheck $g 'Unity Editor' 'fail' "Unity $MapKitUnityVersion is not at $Unity" "Install Unity $MapKitUnityVersion from Unity Hub (Installs, Install Editor), or pass -Unity `"<path to Unity.exe>`""
    } else {
        $v = Get-MapKitExeVersion $Unity
        if ($v -eq $MapKitUnityVersion) { New-MapKitCheck $g 'Unity Editor' 'ok' "$v at $Unity" }
        else { New-MapKitCheck $g 'Unity Editor' 'fail' "$Unity is Unity $v, not $MapKitUnityVersion" "Install Unity $MapKitUnityVersion from Unity Hub and pass its Unity.exe with -Unity" }
    }

    # UCU install, its release, and ModTek 5
    if (-not $Ucu) {
        New-MapKitCheck $g 'UCU install' 'fail' 'no UCU folder given' 'Pass -Ucu "<the folder with UCU''s BattleTech.exe>"'
    } elseif (-not (Test-Path (Join-Path $Ucu 'Managed\Assembly-CSharp.dll'))) {
        $why = if (-not (Test-Path -LiteralPath $Ucu)) { 'the folder does not exist' }
               elseif (Test-Path (Join-Path $Ucu 'BattleTech_Data\Managed\Assembly-CSharp.dll')) { 'that is a retail (Unity 2018) install, not UCU 3.x' }
               else { 'Managed\Assembly-CSharp.dll is missing beside BattleTech.exe' }
        New-MapKitCheck $g 'UCU install' 'fail' "$Ucu is not a UCU 3.x install: $why" 'Pass -Ucu with the folder UCU 3.x is installed in (it has Managed\Assembly-CSharp.dll beside BattleTech.exe)'
    } else {
        $pv = Get-MapKitExeVersion (Join-Path $Ucu 'BattleTech.exe')
        $rel = Get-MapKitUcuRelease $Ucu
        $name = if ($rel) { "UCU $rel" } else { 'a UCU build the kit does not know (setup/ucu-releases.tsv)' }
        if ($rel -eq $MapKitUcuRelease) { New-MapKitCheck $g 'UCU install' 'ok' "$name, the kit's target (player Unity $pv)" }
        elseif ($pv -and $pv -ne $MapKitUnityVersion) { New-MapKitCheck $g 'UCU install' 'warn' "$name, player Unity $pv; the kit is for Unity $MapKitUnityVersion and UCU $MapKitUcuRelease" "Update UCU with its launcher to $MapKitUcuRelease or later" }
        else { New-MapKitCheck $g 'UCU install' 'warn' "$name (player Unity $pv); the kit's shaders and render settings come from UCU $MapKitUcuRelease" "Setup works; a map is best tested in UCU $MapKitUcuRelease or later. Update UCU with its launcher" }
        $harmony = Join-Path $Ucu 'Mods\ModTek\lib\coreclr10\0Harmony.dll'
        if (-not (Test-Path $harmony)) { $harmony = Join-Path $Ucu 'Mods\ModTek\lib\0Harmony.dll' }
        if (-not (Test-Path $harmony)) {
            New-MapKitCheck $g 'ModTek 5' 'fail' "0Harmony.dll is missing under $Ucu\Mods\ModTek\lib" "Turn on Mod support in UCU's launcher (it installs UCU's ModTek 5 into $Ucu\Mods\ModTek). ModTek 4.x does not run on UCU 3.x"
        } else {
            $mv = ''
            try { $mv = (Get-Content -Raw (Join-Path $Ucu 'Mods\ModTek\mod.json') | ConvertFrom-Json).Version } catch {}
            if ($mv -and $mv -notmatch '^5\.') { New-MapKitCheck $g 'ModTek 5' 'fail' "Mods\ModTek is ModTek $mv" "Remove it and turn Mod support off and on in UCU's launcher, which installs UCU's ModTek 5" }
            else { New-MapKitCheck $g 'ModTek 5' 'ok' "ModTek $mv in $Ucu\Mods\ModTek" }
        }
    }

    # Retail install (update-project.ps1 does not need it)
    if ($NoRetail) {
    } elseif (-not $Retail) {
        New-MapKitCheck $g 'Retail BATTLETECH' 'fail' 'no retail folder given' 'Pass -Retail "<your Steam or GOG BATTLETECH folder>"'
    } elseif (-not (Test-Path (Join-Path $Retail 'BattleTech_Data\Managed\Assembly-CSharp.dll'))) {
        $why = if (Test-Path (Join-Path $Retail 'Managed\Assembly-CSharp.dll')) { 'that is a UCU install; the kit needs your untouched retail game' } else { 'BattleTech_Data\Managed\Assembly-CSharp.dll is missing' }
        New-MapKitCheck $g 'Retail BATTLETECH' 'fail' "$Retail is not a retail BATTLETECH install: $why" 'Pass -Retail with your Steam or GOG BATTLETECH folder (the one with BattleTech_Data)'
    } elseif ($Ucu -and ([IO.Path]::GetFullPath($Retail).TrimEnd('\') -ieq [IO.Path]::GetFullPath($Ucu).TrimEnd('\'))) {
        New-MapKitCheck $g 'Retail BATTLETECH' 'fail' 'the retail and UCU folders are the same folder' 'Pass the retail game with -Retail and UCU with -Ucu'
    } else {
        New-MapKitCheck $g 'Retail BATTLETECH' 'ok' "$Retail (player Unity $(Get-MapKitExeVersion (Join-Path $Retail 'BattleTech.exe')))"
    }

    # .NET SDK and the .NET 8 runtime
    if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        New-MapKitCheck $g '.NET SDK' 'fail' 'dotnet is not on PATH' "Install the .NET SDK $MapKitDotnetSdkMin or later from dotnet.microsoft.com, then open a new PowerShell window"
        New-MapKitCheck $g '.NET 8 runtime' 'fail' 'dotnet is not on PATH' 'Install the .NET 8 runtime (ilspycmd runs only on it) from dotnet.microsoft.com'
    } else {
        $sdks = @(Invoke-MapKitQuiet 'dotnet' @('--list-sdks') | ForEach-Object { ($_ -split ' ')[0] } | Where-Object { $_ })
        $good = @($sdks | Where-Object { [int](($_ -split '\.')[0]) -ge $MapKitDotnetSdkMin })
        if ($good.Count) { New-MapKitCheck $g '.NET SDK' 'ok' "SDK $($good[-1])" }
        else { New-MapKitCheck $g '.NET SDK' 'fail' "SDKs found: $(if ($sdks.Count) { $sdks -join ', ' } else { 'none' })" "Install the .NET SDK $MapKitDotnetSdkMin or later from dotnet.microsoft.com (setup builds MapKitLoader with it)" }
        $rts = @(Invoke-MapKitQuiet 'dotnet' @('--list-runtimes') | Where-Object { $_ -match '^Microsoft\.NETCore\.App ' } | ForEach-Object { ($_ -split ' ')[1] })
        $r8 = @($rts | Where-Object { $_ -match '^8\.' })
        if ($r8.Count) { New-MapKitCheck $g '.NET 8 runtime' 'ok' "Microsoft.NETCore.App $($r8[-1])" }
        else { New-MapKitCheck $g '.NET 8 runtime' 'fail' "runtimes found: $(if ($rts.Count) { $rts -join ', ' } else { 'none' })" 'Install the .NET 8 runtime from dotnet.microsoft.com: ilspycmd runs only on .NET 8, and a newer runtime does not replace it' }
    }

    # ilspycmd
    $il = Get-MapKitIlspy
    if (-not $il) {
        New-MapKitCheck $g 'ilspycmd' 'fail' 'not installed' "dotnet tool install -g ilspycmd --version $MapKitIlspyVersion"
    } else {
        $saved = $env:DOTNET_ROLL_FORWARD; Remove-Item Env:DOTNET_ROLL_FORWARD -ErrorAction SilentlyContinue
        $v = @(Invoke-MapKitQuiet $il @('--version'))
        if ($null -ne $saved) { $env:DOTNET_ROLL_FORWARD = $saved }
        if (-not $v.Count) { New-MapKitCheck $g 'ilspycmd' 'fail' "$il does not start" 'Install the .NET 8 runtime (ilspycmd runs only on it)' }
        elseif (($v -join ' ') -match ('ilspycmd: ' + [regex]::Escape($MapKitIlspyVersion))) { New-MapKitCheck $g 'ilspycmd' 'ok' $MapKitIlspyVersion }
        else { New-MapKitCheck $g 'ilspycmd' 'fail' "found $($v[0])" "dotnet tool update -g ilspycmd --version $MapKitIlspyVersion" }
    }

    # Python 3
    $py = Get-MapKitPython
    if ($py) { New-MapKitCheck $g 'Python 3' 'ok' "$((Invoke-MapKitQuiet $py[0] (@($py | Select-Object -Skip 1) + '--version')) -join ' ') ($($py -join ' '))" }
    else { New-MapKitCheck $g 'Python 3' 'fail' 'neither py -3 nor python runs Python 3' 'Install Python 3 from python.org (tick "Add python.exe to PATH" or keep the py launcher), then open a new PowerShell window' }

    # Disk and paths: the project's drive, or the drive the project will be made on
    if ($Project) {
        $at = Get-MapKitExistingParent $Project
        if ($at) {
            $free = [math]::Round((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($at))).AvailableFreeSpace / 1GB, 1)
            if ($free -lt $MapKitSetupFreeGB) { New-MapKitCheck $g 'Free disk space' 'fail' "$free GB free on $([IO.Path]::GetPathRoot($at)); setup needs about $MapKitSetupFreeGB GB" 'Free space on that drive, or put the project on another drive' }
            elseif ($free -lt $MapKitExtractFreeGB) { New-MapKitCheck $g 'Free disk space' 'warn' "$free GB free on $([IO.Path]::GetPathRoot($at)): enough for setup, tight for extracting a retail map (up to 2.75 times its input at its peak; each map adds 1 to 3 GB)" 'Free space before you extract retail maps' }
            else { New-MapKitCheck $g 'Free disk space' 'ok' "$free GB free on $([IO.Path]::GetPathRoot($at))" }
        }
        $full = [IO.Path]::GetFullPath($Project).TrimEnd('\')
        $lp = 0; try { $lp = [int](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -ErrorAction Stop).LongPathsEnabled } catch {}
        if ($lp -eq 1) { New-MapKitCheck $g 'Path length' 'ok' "long paths are on; project path $($full.Length) characters" }
        elseif ($full.Length -gt 30) { New-MapKitCheck $g 'Path length' 'warn' "project path is $($full.Length) characters and Windows long paths are off: extracting a map failed once on a 263-character path inside a 36-character project path" 'Use a shorter project path (30 characters or fewer, such as C:\mk\myMap), or, as administrator: Set-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem LongPathsEnabled 1' }
        else { New-MapKitCheck $g 'Path length' 'ok' "project path $($full.Length) characters (long paths are off; keep it this short)" }
        if ($full -match '\s') { New-MapKitCheck $g 'Project path' 'warn' "the project path has a space: $full" 'It works when every path is in double quotes; a path without spaces avoids the mistake' }
    }
}

# --- to extract retail maps (doctor.ps1 reports them as their own group; setup does not need them) ---
function Get-MapKitExtractChecks([string]$AssetManager) {
    $g = 'extract'
    $py = Get-MapKitPython
    if (-not $py) {
        New-MapKitCheck $g 'Python packages' 'fail' 'Python 3 does not run (see above)' 'Install Python 3 first'
    } else {
        # Sent on stdin: Windows PowerShell 5.1 drops the double quotes inside an argument it passes to a program. No -I:
        # pip --user installs into the user site, which -I hides, and the kit runs Python without it.
        $code = @(
            'import sys; sys.path[:] = [p for p in sys.path if p]',
            'import importlib.util as u, importlib.metadata as m',
            ('for imp, pip in [' + (($MapKitPythonPackages | ForEach-Object { "('$($_[0])', '$($_[1])')" }) -join ', ') + ']:'),
            '    v = ""',
            '    if u.find_spec(imp):',
            '        try: v = m.version(pip)',
            '        except Exception: v = "?"',
            '    print(pip + "=" + v)') -join "`n"
        $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        Push-Location $env:SystemRoot
        try { $rows = @($code | & $py[0] @(@($py | Select-Object -Skip 1) + @('-')) 2>$null) } catch { $rows = @() } finally { Pop-Location; $ErrorActionPreference = $old }
        $have = @{}; foreach ($r in @($rows)) { $kv = "$r" -split '=', 2; if ($kv.Count -eq 2) { $have[$kv[0]] = $kv[1] } }
        foreach ($p in $MapKitPythonPackages) {
            $pip = $p[1]; $want = $p[2]; $got = $have[$pip]
            $spec = if ($want) { "$pip==$want" } else { $pip }
            if (-not $got) { New-MapKitCheck $g "pip $pip" 'fail' 'not installed' "$($py -join ' ') -m pip install $spec" }
            elseif ($want -and $got -ne $want) { New-MapKitCheck $g "pip $pip" 'fail' "version $got, the kit's scripts are tested with $want" "$($py -join ' ') -m pip install $spec" }
            else { New-MapKitCheck $g "pip $pip" 'ok' $got }
        }
    }
    $git = @(Invoke-MapKitQuiet 'git' @('--version'))
    if ($git.Count) { New-MapKitCheck $g 'git' 'ok' "$($git[0]) (to build Mapkit Asset Manager)" }
    else { New-MapKitCheck $g 'git' 'fail' 'git is not on PATH; building Mapkit Asset Manager fetches AssetRipper''s source with it' 'Install Git for Windows (git-scm.com), then open a new PowerShell window' }
    if ($AssetManager) {
        if (Test-Path $AssetManager) { New-MapKitCheck $g 'Mapkit Asset Manager' 'ok' $AssetManager }
        else { New-MapKitCheck $g 'Mapkit Asset Manager' 'fail' "$AssetManager is missing" 'Build it: powershell -NoProfile -ExecutionPolicy Bypass -File "<kit>\assetripper-patches\build.ps1" -Src "<work folder>" -Out "<tool folder>"' }
    } else {
        New-MapKitCheck $g 'Mapkit Asset Manager' 'skip' 'not checked (pass -AssetManager "<tool folder>\AssetRipper.CLI.dll")' 'Build it once with assetripper-patches\build.ps1 (README, Extract a retail map)'
    }
}

# --- optional: only urban maps need it ---
function Get-MapKitOptionalChecks {
    $g = 'optional'
    $ff = Invoke-MapKitQuiet 'ffmpeg' @('-hide_banner', '-encoders')
    $fp = Invoke-MapKitQuiet 'ffprobe' @('-version')
    if (-not $ff -or -not $fp) {
        New-MapKitCheck $g 'ffmpeg and ffprobe' 'warn' "$(if (-not $ff) { 'ffmpeg' } else { 'ffprobe' }) is not on PATH: urban maps' billboard videos are not converted" 'winget install Gyan.FFmpeg (a full build), then restart the Editor'
    } else {
        $enc = $ff -join "`n"
        $miss = @(@('libvpx', 'libvorbis') | Where-Object { $enc -notmatch "\b$_\b" })
        if ($miss.Count) { New-MapKitCheck $g 'ffmpeg and ffprobe' 'warn' "this ffmpeg has no $($miss -join ' or ')" 'Install a full build: winget install Gyan.FFmpeg' }
        else { New-MapKitCheck $g 'ffmpeg and ffprobe' 'ok' 'on PATH, with libvpx and libvorbis' }
    }
}

# Prints one line per check; returns nothing. Format: [ OK ], [FAIL], [WARN], [SKIP], then the fix on the same line.
function Write-MapKitChecks($Checks) {
    foreach ($c in $Checks) {
        $tag = switch ($c.Status) { 'ok' { '[ OK ]' } 'fail' { '[FAIL]' } 'warn' { '[WARN]' } default { '[SKIP]' } }
        $line = "$tag $($c.Name): $($c.Detail)"
        if ($c.Status -ne 'ok' -and $c.Fix) { $line += "  FIX: $($c.Fix)" }
        $line
    }
}

# setup-project.ps1 and new-project.ps1: every required check, printed; throws when one fails, before anything is written.
function Assert-MapKitSetupChecks([string]$Ucu, [string]$Retail, [string]$Unity, [string]$Project, [switch]$NoRetail) {
    $checks = @(Get-MapKitSetupChecks -Ucu $Ucu -Retail $Retail -Unity $Unity -Project $Project -NoRetail:$NoRetail)
    Write-MapKitChecks $checks | Write-Host
    $bad = @($checks | Where-Object { $_.Status -eq 'fail' })
    if ($bad.Count) { throw "$($bad.Count) required check(s) failed: $(($bad | ForEach-Object { $_.Name }) -join ', '). Fix them (each FIX above) and run again; nothing was written." }
}

# The game code a project was set up with (ProjectSettings/MapKitGameCode.json), or $null for a project set up before the
# kit recorded it.
function Read-MapKitGameCode([string]$Project) {
    $f = Join-Path $Project 'ProjectSettings\MapKitGameCode.json'
    if (-not (Test-Path $f)) { return $null }
    try { return Get-Content -Raw $f | ConvertFrom-Json } catch { return $null }
}

function Write-MapKitGameCode([string]$Project, [string]$Ucu, [string]$Kit) {
    $kitVersion = ''; try { $kitVersion = (Get-Content -Raw (Join-Path $Kit 'package.json') | ConvertFrom-Json).version } catch {}
    $o = [ordered]@{
        ucuInstall = $Ucu
        ucuRelease = (Get-MapKitUcuRelease $Ucu)
        ucuPlayerUnity = (Get-MapKitExeVersion (Join-Path $Ucu 'BattleTech.exe'))
        assemblyCSharpSha512 = (Get-MapKitSha512 (Join-Path $Ucu 'Managed\Assembly-CSharp.dll'))
        ilspycmd = $MapKitIlspyVersion
        kitVersion = $kitVersion
        decompiledUtc = (Get-Date).ToUniversalTime().ToString('o')
    }
    [IO.File]::WriteAllText((Join-Path $Project 'ProjectSettings\MapKitGameCode.json'), ($o | ConvertTo-Json) + "`n")
}

# True while a Unity process has this project open.
function Test-MapKitProjectOpen([string]$Project) {
    $rx = [regex]::Escape($Project.TrimEnd('\')) + '(["\s\\]|$)'
    @(Get-CimInstance Win32_Process -Filter "Name='Unity.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.Replace('/', '\') -match $rx }).Count -gt 0
}

# Builds MapKitLoader from <kit>\Loader~ with dotnet against this UCU install's Managed folder and ModTek's Harmony, into
# <project>\MapKitOutput\_loader\MapKitLoader (setup step 8, update-project.ps1 -Ucu). Throws on failure; returns the line to print.
function Invoke-MapKitLoaderBuild([string]$Kit, [string]$Ucu, [string]$Project, [string]$Log) {
    $lw = Join-Path $Project 'MapKitOutput\_loader'
    if (Test-Path $lw) { Remove-Item -Recurse -Force $lw }
    New-Item -ItemType Directory -Force "$lw\src" | Out-Null
    Copy-Item (Join-Path $Kit 'Loader~\*') "$lw\src" -Include *.cs, *.csproj, mod.json
    $harmony = Join-Path $Ucu 'Mods\ModTek\lib\coreclr10\0Harmony.dll'
    if (-not (Test-Path $harmony)) { $harmony = Join-Path $Ucu 'Mods\ModTek\lib\0Harmony.dll' }
    & { $ErrorActionPreference = 'Continue'   # a native stderr line under Stop would end the script before the exit code is read
        dotnet build "$lw\src\MapKitLoader.csproj" -c Release -nologo "-p:ManagedDir=$Ucu\Managed" "-p:HarmonyDll=$harmony" -o "$lw\MapKitLoader" *> $Log }
    if ($LASTEXITCODE -or -not (Test-Path "$lw\MapKitLoader\MapKitLoader.dll")) { throw "Building MapKitLoader failed (dotnet exit $LASTEXITCODE); see $Log." }
    "MapKitLoader: $lw\MapKitLoader (MapKitLoader.dll sha256 $((Get-FileHash "$lw\MapKitLoader\MapKitLoader.dll").Hash))"
}
