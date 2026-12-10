# TODO:
# - currently hardcodes Rider Path ($riderPath), use JetBrains Toolbox Shell Scripts
# - more testing

# 1. Calculate cores
$totalCores = [Environment]::ProcessorCount
$targetCores = [Math]::Max(1, $totalCores - 2)

# 2. Preserve existing VM options and append processor count
$riderPath = "$env:LOCALAPPDATA\Programs\Rider\bin"
$defaultVmFile = "$riderPath\rider64.exe.vmoptions"
$customVmFile  =
    Get-ChildItem "$env:APPDATA\JetBrains\Rider*\rider64.exe.vmoptions" -ErrorAction SilentlyContinue
    | Sort-Object LastWriteTime -Descending
    | Select-Object -First 1
$vmFile = "$env:TEMP\rider_dynamic.vmoptions"
$existingOptions = @()
if (Test-Path $defaultVmFile) {
    $existingOptions += "# default (from $defaultVmFile)"
    $existingOptions += Get-Content $defaultVmFile
}
if ($customVmFile) {
    $existingOptions += "# custom ($customVmFile)"
    $existingOptions += Get-Content $customVmFile.FullName
}
$existingOptions
| Where-Object { $_ -notmatch 'ActiveProcessorCount' }
| Set-Content -Encoding ascii $vmFile

# 3. Limit Rider's Java UI frontend, e.g. garbage collector and embedded
# chromium (jcef_helper) threads so IDE doesn't flood processor queue.
"# limit frontend cores" | Add-Content -Encoding ascii $vmFile
"-XX:ActiveProcessorCount=$targetCores" | Add-Content -Encoding ascii $vmFile
$env:RIDER_VM_OPTIONS = $vmFile

# 4. Limit .NET runtime (Rider.Backend, Roslyn, .NET SDK tools, NuGet)
# Note: DOTNET_PROCESSOR_COUNT expects a hexadecimal value in .NET 6+ 
$env:DOTNET_PROCESSOR_COUNT = "{0:x}" -f $targetCores

# 5. Limit MSBuild parallel worker nodes
$env:MSBUILDMAXCPUCOUNT = $targetCores

# 6. Launch Rider and apply an OS-level CPU Affinity Mask to the process tree
# This masks off cores 0 and 1, allowing Rider and all child processes (MSBuild, VBCSCompiler, NuGet)
# to run ONLY on cores 2 through (N - 1).
$affinityMask = ([int64]1 -shl $totalCores) - 4
$affinityHex  = "0x{0:X}" -f $affinityMask
$riderExe     = "$riderPath\rider64.exe"
Start-Process -FilePath "cmd.exe" -ArgumentList "/c start `"`" /affinity $affinityHex `"$riderExe`"" -WindowStyle Hidden

# race condition (I think)
# $process = Start-Process -FilePath "C:\Path\To\Rider\bin\rider64.exe" -PassThru
# # Calculate bitmask for cores 2..(totalCores - 1) -> e.g., for 16 cores: 0xFFFC (1111111111111100)
# # Using [int64] supports up to 64 logical processors
# $affinityMask = ([int64]1 -shl $totalCores) - 4
# $process.ProcessorAffinity = [IntPtr]$affinityMask
