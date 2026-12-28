# install.ps1 - copy the AFC macros to the Duet's SD card (or a mounted copy of it) without touching your own files (K8-01).
# usage: .\install.ps1 -Target D:\            (the folder that contains sys\ and macros\)
#        .\install.ps1 -Target D:\ -DryRun    (only list what would be copied)
# sys\ -> <Target>\sys\, macros\ -> <Target>\macros\. Never overwritten: your settings and state
#   sys\AFC\*\AFC_user_vars.g, sys\AFC\Machine\Machine_user_vars.g, sys\AFC\AFC_Unit_Count.g, sys\AFC\Status\, sys\AFC\user\, spools\
# A changed file that exists is replaced after a copy of the old one with the extension .bak (one generation).
# After the first install, or after an update, run the macro "Create System Files" (All) on the printer.
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Target -PathType Container)) { throw "Target folder not found: $Target" }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

function Test-Keep([string]$rel) {
    $r = $rel -replace '\\', '/'
    return ($r -like 'sys/AFC/*/AFC_user_vars.g') -or ($r -eq 'sys/AFC/Machine/Machine_user_vars.g') -or ($r -eq 'sys/AFC/AFC_Unit_Count.g') -or
           ($r -like 'sys/AFC/Status/*') -or ($r -like 'sys/AFC/user/*') -or ($r -like 'spools/*')
}

$copied = 0; $same = 0; $kept = 0
foreach ($root in 'sys', 'macros') {
    $rootPath = Join-Path $here $root
    if (-not (Test-Path -LiteralPath $rootPath)) { continue }
    Get-ChildItem -LiteralPath $rootPath -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($here.Length).TrimStart('\', '/')
        $dst = Join-Path $Target $rel
        if ((Test-Keep $rel) -and (Test-Path -LiteralPath $dst)) { $kept++; return }
        if ((Test-Path -LiteralPath $dst) -and ((Get-FileHash -LiteralPath $_.FullName).Hash -eq (Get-FileHash -LiteralPath $dst).Hash)) { $same++; return }
        if ($DryRun) { Write-Host "would copy $rel"; $copied++; return }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
        if (Test-Path -LiteralPath $dst) { Copy-Item -LiteralPath $dst -Destination "$dst.bak" -Force }
        Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
        $copied++
    }
}
Write-Host "copied $copied, unchanged $same, kept $kept (your files)"
if (-not $DryRun) { Write-Host 'Next: run the macro Create System Files (All) on the printer.' }
