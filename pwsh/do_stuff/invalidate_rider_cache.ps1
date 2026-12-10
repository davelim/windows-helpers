# 1. Stop Rider and its background backend processes
Get-Process rider64, "Rider.Backend" -ErrorAction SilentlyContinue | Stop-Process -Force

# 2. Delete caches & ReSharper solution caches across installed Rider versions
Get-ChildItem "$env:LOCALAPPDATA\JetBrains\Rider*" -Directory | ForEach-Object {
    Remove-Item "$($_.FullName)\caches" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$($_.FullName)\resharper-host\local\Transient" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$($_.FullName)\index" -Recurse -Force -ErrorAction SilentlyContinue
}

# 3. Wipe the entire local system cache directory for Rider
Remove-Item "$env:LOCALAPPDATA\JetBrains\Rider*" -Recurse -Force -ErrorAction SilentlyContinue

& $PSScriptRoot\free_memory.ps1
