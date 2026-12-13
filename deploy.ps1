<#
.SYNOPSIS
    Copies AloiseAuras into the WoW Forever AddOns folder.

.DESCRIPTION
    Copies every addon file from this repository (the .toc, Lua files and any
    other files the addon ships) to <AddOns>\AloiseAuras, skipping repository-only
    files (.git, .vscode, *.ps1, *.md). Only files that differ are copied, and
    each one is listed. Files in the installed copy that no longer exist here
    are reported; pass -Clean to delete them.

.PARAMETER AddOnsPath
    The AddOns folder. Defaults to the WoW Forever install.

.PARAMETER Clean
    Delete installed files that are not in this repository.

.EXAMPLE
    .\deploy.ps1

.EXAMPLE
    .\deploy.ps1 -Clean -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$AddOnsPath = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns',
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'

$source = $PSScriptRoot
$target = Join-Path $AddOnsPath 'AloiseAuras'

if (-not (Test-Path -LiteralPath $AddOnsPath)) {
    throw "AddOns folder not found: $AddOnsPath"
}
if (-not (Test-Path -LiteralPath (Join-Path $source 'AloiseAuras.toc'))) {
    throw "AloiseAuras.toc not found next to this script: $source"
}

$excludeDirs = @('.git', '.vscode', '.github')
$excludeExtensions = @('.ps1', '.md')

function Get-AddonFiles([string]$root) {
    Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object {
        $rel = $_.FullName.Substring($root.Length).TrimStart('\')
        $top = $rel.Split('\')[0]
        ($excludeDirs -notcontains $top) -and ($excludeExtensions -notcontains $_.Extension.ToLower())
    } | ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\') }
}

# Hashed with .NET: under -WhatIf, Get-FileHash returns nothing, which made
# every file compare as unchanged.
$sha = [System.Security.Cryptography.SHA256]::Create()
function Get-Hash([string]$path) {
    [System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($path)))
}

$files = @(Get-AddonFiles $source)
$copied = 0
$unchanged = 0

foreach ($rel in $files) {
    $from = Join-Path $source $rel
    $to = Join-Path $target $rel
    if ((Test-Path -LiteralPath $to) -and ((Get-Hash $from) -eq (Get-Hash $to))) {
        $unchanged++
        continue
    }
    if ($PSCmdlet.ShouldProcess($to, "Copy $rel")) {
        New-Item -ItemType Directory -Force -Path (Split-Path $to -Parent) | Out-Null
        Copy-Item -LiteralPath $from -Destination $to -Force
        Write-Host "  copied  $rel" -ForegroundColor Green
        $copied++
    }
}

# Installed files that no longer exist in the repository.
$stale = @()
if (Test-Path -LiteralPath $target) {
    $known = @{}
    foreach ($rel in $files) { $known[$rel.ToLower()] = $true }
    $stale = @(Get-AddonFiles $target | Where-Object { -not $known.ContainsKey($_.ToLower()) })
}
foreach ($rel in $stale) {
    $path = Join-Path $target $rel
    if ($Clean) {
        if ($PSCmdlet.ShouldProcess($path, 'Delete')) {
            Remove-Item -LiteralPath $path -Force
            Write-Host "  deleted $rel" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  extra   $rel (not in repo; run with -Clean to delete)" -ForegroundColor Yellow
    }
}

Write-Host ("AloiseAuras deployed to {0}: {1} copied, {2} unchanged{3}." -f $target, $copied, $unchanged,
    $(if ($stale.Count -gt 0 -and -not $Clean) { ", $($stale.Count) extra" } else { '' }))
if ($copied -gt 0) { Write-Host 'Type /reload in game to load the changes.' }
