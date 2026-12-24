[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [AllowEmptyString()]
  [string]$Name
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Name) -or $Name -cnotmatch '^[A-Za-z][A-Za-z0-9]*(?:_[A-Za-z0-9]+)*$') {
  [Console]::Error.WriteLine("mkext: invalid extension name '$Name'; use letters, digits and underscores, starting with a letter")
  exit 1
}

$root = Split-Path -Parent $PSScriptRoot
$target = Join-Path (Join-Path $root 'provisioners') $Name
if (Test-Path -LiteralPath $target) {
  [Console]::Error.WriteLine("mkext: extension already exists: $target")
  exit 1
}

$utf8 = New-Object System.Text.UTF8Encoding($false)
function Write-Utf8File {
  param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Content
  )
  $text = $Content.Replace("`r`n", "`n")
  if (-not $text.EndsWith("`n")) {
    $text += "`n"
  }
  [System.IO.File]::WriteAllText($Path, $text, $utf8)
}

New-Item -ItemType Directory -Force -Path $target | Out-Null

$script = @"
#!/usr/bin/env bash
set -euo pipefail

Name="@NAME@"

source /vagrant/include/devbox.env
require logging

log::info "Hello from `${Name} extension!"
"@
Write-Utf8File (Join-Path $target 'provision.sh') ($script.Replace('@NAME@', $Name))

Write-Output "Created $target"
