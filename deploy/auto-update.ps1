# Updates C:\sites\driftlight from the web-build branch when a new build exists.
# The branch is force-pushed on every build, so this uses fetch + reset (not `git pull`).
# Install as a scheduled task (every 15 min): see deploy/README.md.
$repo = "C:\sites\driftlight"
$before = git -C $repo rev-parse HEAD
git -C $repo fetch --depth 1 origin web-build 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { exit 1 }
$after = git -C $repo rev-parse FETCH_HEAD
if ($after -and $before -ne $after) {
  git -C $repo reset --hard FETCH_HEAD | Out-Null
  git -C $repo clean -fdx | Out-Null
  git -C $repo reflog expire --expire=now --all
  git -C $repo gc --prune=now --quiet
  "$(Get-Date -Format s) updated to $(Get-Content $repo\version.txt)" | Add-Content C:\sites\update-driftlight.log
}
