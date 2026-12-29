# Direct CLI wrapper for the UCU Map Kit (runs any offline KitTool or live Unity EditorTool without MCP setup).
#   mapkit-cli.ps1 -List
#   mapkit-cli.ps1 -Status [-Project <path>] [-Ucu <path>] [-Kit <path>]
#   mapkit-cli.ps1 -Tool <name> [-Json '<object>' | -JsonFile <path>] [-Project <path>] [-Ucu <path>] [-Kit <path>] [-Pretty]
# Writes the JSON payload BOM-less to a temp file so PowerShell never mangles quotes.
# stdout carries JSON only; stderr gets one `MAPKIT_CLI tool=... ok=... ms=...` line.
param(
    [string]$Tool,
    [string]$Json,
    [string]$JsonFile,
    [string]$Project,
    [string]$Ucu,
    [string]$Retail,
    [string]$Kit,
    [switch]$List,
    [switch]$Status,
    [switch]$Pretty
)

$ErrorActionPreference = 'Stop'
$sw = [Diagnostics.Stopwatch]::StartNew()

function Fail-Cli([string]$label, [string]$message, [int]$code = 2) {
    $payload = @{ ok = $false; error = $message } | ConvertTo-Json -Compress
    [Console]::Out.WriteLine($payload)
    [Console]::Error.WriteLine("MAPKIT_CLI tool=$label ok=false ms=$($sw.ElapsedMilliseconds)")
    exit $code
}

$dll = Join-Path $PSScriptRoot 'MapKitMcp\bin\Release\net10.0\MapKitMcp.dll'
if (-not (Test-Path -LiteralPath $dll)) {
    Fail-Cli 'cli' "MapKitMcp.dll not built at $dll. Run Mcp~\install.ps1 or dotnet build Mcp~\MapKitMcp -c Release."
}

$modes = @($List.IsPresent, $Status.IsPresent, (-not [string]::IsNullOrWhiteSpace($Tool))) | Where-Object { $_ }
if ($modes.Count -eq 0) {
    Fail-Cli 'cli' 'Specify one of -List, -Status, or -Tool <name>.'
}
if ($modes.Count -gt 1) {
    Fail-Cli 'cli' 'Pass only one of -List, -Status, or -Tool <name>.'
}
if ($Json -and $JsonFile) {
    $errLabel = if ($Tool) { $Tool } else { 'cli' }
    Fail-Cli $errLabel 'Pass either -Json or -JsonFile, not both.'
}

$cliArgs = @($dll)
if ($List) {
    $cliArgs += 'list'
    $label = 'list'
} elseif ($Status) {
    $cliArgs += 'status'
    $label = 'status'
} else {
    $cliArgs += 'call'
    $cliArgs += $Tool
    $label = $Tool
}

if ($Project) { $cliArgs += '--project'; $cliArgs += $Project }
if ($Ucu)     { $cliArgs += '--ucu';     $cliArgs += $Ucu }
if ($Retail)  { $cliArgs += '--retail';  $cliArgs += $Retail }
if ($Kit)     { $cliArgs += '--kit';     $cliArgs += $Kit }
if ($Pretty)  { $cliArgs += '--pretty' }

$tmp = $null
try {
    if (-not $List -and -not $Status) {
        if ($JsonFile) {
            if (-not (Test-Path -LiteralPath $JsonFile)) { Fail-Cli $label "JsonFile not found: $JsonFile" 1 }
            $Json = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $JsonFile).Path)
        }
        if (-not $Json -or -not $Json.Trim()) { $Json = '{}' }
        $tmp = Join-Path $env:TEMP ("mapkit-cli-" + [Guid]::NewGuid().ToString('N') + ".json")
        [IO.File]::WriteAllText($tmp, $Json, (New-Object System.Text.UTF8Encoding($false)))
        $cliArgs += '--file'
        $cliArgs += $tmp
    }

    # Native stderr under Stop can throw NativeCommandError in Windows PowerShell 5.1 when stderr is redirected.
    & {
        $ErrorActionPreference = 'Continue'
        & dotnet @cliArgs
    }
    $rc = $LASTEXITCODE
    [Console]::Error.WriteLine("MAPKIT_CLI tool=$label ok=$(($rc -eq 0).ToString().ToLower()) ms=$($sw.ElapsedMilliseconds)")
    exit $rc
}
finally {
    if ($tmp -and (Test-Path -LiteralPath $tmp)) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}
