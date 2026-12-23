# UCU Map Kit: builds the kit's MCP server (Mcp~/MapKitMcp) and prints how to add it to Claude Code and Claude Desktop.
# It edits no client's settings and writes nothing outside Mcp~/MapKitMcp/bin and obj. Documentation~/mcp.md explains it.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File <kit>\Mcp~\install.ps1 -Project <kit project> -Ucu <UCU install> [-Retail <retail install>]
#
# Needs the .NET 10 SDK (the kit's setup needs it too). The first build restores the server's NuGet packages, which needs
# the network once; nothing after that does.
param(
    [string]$Project,
    [string]$Ucu,
    [string]$Retail,
    [switch]$Test
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$csproj = Join-Path $here 'MapKitMcp\MapKitMcp.csproj'

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw 'dotnet is not on PATH. Install the .NET 10 SDK (https://dotnet.microsoft.com/download), then run this again.' }
$sdks = & dotnet --list-sdks
if (-not ($sdks | Where-Object { $_ -match '^(\d+)\.' -and [int]$Matches[1] -ge 10 })) { throw ".NET 10 SDK not found (dotnet --list-sdks: $($sdks -join '; ')). Install it, then run this again." }

foreach ($p in @(@('Project', $Project), @('Ucu', $Ucu), @('Retail', $Retail))) {
    if ($p[1] -and -not (Test-Path -LiteralPath $p[1] -PathType Container)) { throw "-$($p[0]) $($p[1]) is not a folder." }
}
if ($Project -and -not (Test-Path -LiteralPath (Join-Path $Project 'Assets'))) { throw "-Project $Project has no Assets folder: give the Unity project the kit is set up in." }
if ($Ucu -and -not (Test-Path -LiteralPath (Join-Path $Ucu 'BattleTech.exe'))) { Write-Warning "-Ucu $Ucu has no BattleTech.exe; the server will say so too." }

"== Building the MCP server"
& dotnet build $csproj -c Release -nologo -v quiet
if ($LASTEXITCODE -ne 0) { throw "dotnet build failed (exit $LASTEXITCODE)." }
$dll = Join-Path $here 'MapKitMcp\bin\Release\net10.0\MapKitMcp.dll'
if (-not (Test-Path -LiteralPath $dll)) { throw "The build reported success but $dll is missing." }
$version = (& dotnet $dll --version) -join ''
"built $dll ($version)"

if ($Test) {
    "== Running its tests"
    & dotnet test (Join-Path $here 'MapKitMcp.Tests\MapKitMcp.Tests.csproj') -c Release -nologo
    if ($LASTEXITCODE -ne 0) { throw "dotnet test failed (exit $LASTEXITCODE)." }
}

$serverArgs = @($dll)
if ($Project) { $serverArgs += @('--project', (Resolve-Path -LiteralPath $Project).Path) }
if ($Ucu) { $serverArgs += @('--ucu', (Resolve-Path -LiteralPath $Ucu).Path) }
if ($Retail) { $serverArgs += @('--retail', (Resolve-Path -LiteralPath $Retail).Path) }

""
"== Claude Code: run this once (add --scope user to have it in every folder)"
""
'claude mcp add mapkit -- dotnet ' + (($serverArgs | ForEach-Object { '"' + $_ + '"' }) -join ' ')
""
"== Claude Desktop: Settings > Developer > Edit Config, add this inside claude_desktop_config.json (keep what is there), save, restart"
""
$desktop = [ordered]@{ mcpServers = [ordered]@{ mapkit = [ordered]@{ command = 'dotnet'; args = $serverArgs } } }
$desktop | ConvertTo-Json -Depth 5
""
if (-not $Project) { "No -Project given: the server looks for the project it is installed in (Packages\com.ucu.mapkit), else asks for --project." }
"Then ask the assistant to run the doctor tool. Documentation~/mcp.md has the rest, and how to turn on the Editor bridge."
