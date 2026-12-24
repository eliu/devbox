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

$constant = (@($Name -split '_') | ForEach-Object {
  $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1).ToLowerInvariant()
}) -join ''

$scriptsDir = Join-Path $target 'scripts'
$gemsDir = Join-Path $target 'gems'
New-Item -ItemType Directory -Force -Path $scriptsDir | Out-Null
New-Item -ItemType Directory -Force -Path $gemsDir | Out-Null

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

$provision = @"
# frozen_string_literal: true

require_relative "gems/@NAME@_helper"

class @CONSTANT@
  @name = "@NAME@"
  @enabled = true

  def self.provision(config)
    config.vm.provision @name,
                        type: "shell",
                        path: @CONSTANT@Helper.script_path,
                        run: "never",
                        privileged: false
  end
end
"@
Write-Utf8File (Join-Path $target 'provision.rb') ($provision.Replace('@NAME@', $Name).Replace('@CONSTANT@', $constant))

$helper = @"
# frozen_string_literal: true

module @CONSTANT@Helper
  def self.script_path
    File.expand_path("../scripts/provision.sh", __dir__)
  end
end
"@
Write-Utf8File (Join-Path $gemsDir ($Name + '_helper.rb')) ($helper.Replace('@CONSTANT@', $constant))

$script = @"
#!/usr/bin/env bash
set -euo pipefail

Name="@NAME@"

source /vagrant/include/devbox.env
require logging

log::info "Hello from `${Name} extension!"
"@
Write-Utf8File (Join-Path $scriptsDir 'provision.sh') ($script.Replace('@NAME@', $Name))

Write-Output "Created $target"
