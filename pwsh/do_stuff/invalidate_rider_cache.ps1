# 1. Stop Rider and its background backend processes
Get-Process rider64, "Rider.Backend" -ErrorAction SilentlyContinue | Stop-Process -Force

# 2. Delete caches & ReSharper solution caches across installed Rider versions
$cacheDirs = @(
    "caches",                         # virtual file system cache
    "index",                          # IntelliJ frontend indices
    "LocalHistory",                   # local history
    "resharper-host\local\Transient"  # ReSharper host caches
)
$riderDirs = Get-ChildItem -Path "$env:LOCALAPPDATA\JetBrains" -Directory -Filter "Rider*"
foreach ($dir in $riderDirs) {
    foreach ($sub in $cacheDirs) {
        $fullPath = Join-Path $dir.FullName $sub
        if (Test-Path $fullPath) {
            Remove-Item -Path $fullPath -Recurse -Force
        }
    }
}

# 3. Wipe the entire local system cache directory for Rider
Remove-Item "$env:LOCALAPPDATA\JetBrains\Rider*" -Recurse -Force -ErrorAction SilentlyContinue

& $PSScriptRoot\free_memory.ps1
