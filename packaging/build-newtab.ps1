# Builds the CalmSaver New Tab extension into dist\CalmSaver-NewTab.
# The scenes, engine and clock come from the app, so there is only one copy of them in the repo.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$web = Join-Path $root 'src\CalmSaver\Web'
$source = Join-Path $root 'src\NewTab'
$out = Join-Path $root 'dist\CalmSaver-NewTab'

$html = Get-Content (Join-Path $source 'newtab.html') -Raw
$sceneMenu = [regex]::Match($html, '(?s)<select name="scene">.*?</select>').Value
$listed = [regex]::Matches($sceneMenu, 'value="([^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne 'random' }
$existing = (Get-ChildItem (Join-Path $web 'scenes') -Directory).Name
if (Compare-Object $listed $existing) { throw 'The scene menu in newtab.html does not match the scenes folder.' }

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory $out | Out-Null
Copy-Item (Join-Path $source '*') $out -Recurse
Copy-Item (Join-Path $web 'scenes'), (Join-Path $web 'shared') $out -Recurse
Copy-Item (Join-Path $root 'LICENSE') $out
Write-Output "Built $out"
