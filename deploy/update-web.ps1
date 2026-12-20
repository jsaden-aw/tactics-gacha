# Installs or updates the Driftlight web build on this Windows machine.
# Needs Git for Windows (https://git-scm.com/download/win). First run asks you to sign in to
# GitHub (the repo is private); after that it runs unattended.
#
#   powershell -ExecutionPolicy Bypass -File update-web.ps1 -Target C:\sites\driftlight
#
param(
    [string]$Target = "C:\sites\driftlight",
    [string]$Repo = "https://github.com/jsaden-aw/tactics-gacha.git"
)
$ErrorActionPreference = "Stop"
if (-not (Test-Path (Join-Path $Target ".git"))) {
    git clone --depth 1 --branch web-build $Repo $Target
} else {
    git -C $Target fetch --depth 1 origin web-build
    git -C $Target reset --hard origin/web-build
    git -C $Target clean -fdx
}
Write-Host ("Deployed build: " + (Get-Content (Join-Path $Target "version.txt")))
