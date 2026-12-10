<#
.SYNOPSIS
    Quick diagnosis of a "slow but Task Manager looks fine" Windows workstation.

.DESCRIPTION
    Collects the same evidence used to diagnose CPU thermal throttling on this machine:
      1. CPU identity and clock speed
      2. Key performance counters (real CPU time vs. "utility", run queue, memory, disk)
      3. Top processes by accumulated CPU time
      4. CPU temperature and per-core performance (throttling check)
      5. Windows power plan and firmware-throttling events in the System event log
      6. A short summary that flags likely problems

    Read-only: the script changes nothing on the system.
    No admin rights are needed, but some counters and events have more detail when you run as admin.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File C:\Users\dave.lim\it_stuff\Diagnose-Performance.ps1

.EXAMPLE
    # Also save the output to a text file
    .\Diagnose-Performance.ps1 | Tee-Object -FilePath .\perf-report.txt
#>

[CmdletBinding()]
param(
    # Number of samples to take for the performance counters, and the seconds between them.
    [int]$Samples = 3,
    [int]$IntervalSeconds = 2
)

# Helper that prints a section header so the output is easy to scan.
function Write-Section([string]$Title) {
    Write-Output ""
    Write-Output ("=" * 78)
    Write-Output " $Title"
    Write-Output ("=" * 78)
}

# The summary at the end collects findings here.
$findings = New-Object System.Collections.Generic.List[string]

# ---------------------------------------------------------------------------
# 1. CPU identity and clock speed
# ---------------------------------------------------------------------------
# Win32_Processor reports the CPU model, core counts and clock speeds.
#   MaxClockSpeed     = rated base clock in MHz
#   CurrentClockSpeed = often just repeats the base clock on modern CPUs, so don't
#                       rely on it. Section 4 shows the real effective speed.
#   LoadPercentage    = average CPU load. 100 means the CPU is saturated.
Write-Section "1. CPU information"
$cpu = Get-CimInstance Win32_Processor |
    Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, CurrentClockSpeed, LoadPercentage
$cpu | Format-List | Out-String | Write-Output

# Model of the machine, which helps when looking up BIOS and cooling guidance.
Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model | Format-List | Out-String | Write-Output

# Last boot time. A long uptime can point to leaks, and a recent reboot rules them out.
Write-Output ("Last boot: {0}" -f (Get-CimInstance Win32_OperatingSystem).LastBootUpTime)

# ---------------------------------------------------------------------------
# 2. Key performance counters
# ---------------------------------------------------------------------------
# These counters show the problem better than Task Manager's default view:
#
#   % Processor Time        - share of time the CPU is busy. Near 100 means saturated.
#   % Processor Utility     - busy time scaled by current clock speed vs. base clock.
#                             Task Manager shows this value. If the CPU is throttled,
#                             Utility can read about 20% while the CPU is actually at 100%.
#   % Processor Performance - current clock speed as a % of base clock.
#                             100 = base speed, >100 = turbo, well below 100 = throttled.
#   % DPC / % Interrupt Time - time spent servicing hardware/drivers. Sustained
#                             values over ~5-10% can mean a misbehaving driver or device.
#   Processor Queue Length  - threads waiting for a CPU. More than ~2x the logical
#                             processor count means work is backing up.
#   Available MBytes / % Committed Bytes In Use / Pages/sec - memory pressure.
#   Avg. Disk sec/Read|Write - disk latency in seconds. Above ~0.020 (20 ms) is slow.
#   Current Disk Queue Length - I/Os waiting for the disk.
Write-Section "2. Performance counters ($Samples samples, ${IntervalSeconds}s apart)"
$counterPaths = @(
    '\Processor Information(_Total)\% Processor Performance',
    '\Processor Information(_Total)\% Processor Utility',
    '\Processor(_Total)\% Processor Time',
    '\Processor(_Total)\% DPC Time',
    '\Processor(_Total)\% Interrupt Time',
    '\System\Processor Queue Length',
    '\Memory\Available MBytes',
    '\Memory\% Committed Bytes In Use',
    '\Memory\Pages/sec',
    '\PhysicalDisk(_Total)\Avg. Disk sec/Read',
    '\PhysicalDisk(_Total)\Avg. Disk sec/Write',
    '\PhysicalDisk(_Total)\Current Disk Queue Length'
)

# Keep every sample so averages can be calculated for the summary.
$allSamples = @()
Get-Counter -Counter $counterPaths -SampleInterval $IntervalSeconds -MaxSamples $Samples -ErrorAction SilentlyContinue |
    ForEach-Object {
        foreach ($s in $_.CounterSamples) {
            Write-Output ("{0,-70} {1,12:N3}" -f $s.Path, $s.CookedValue)
            $allSamples += $s
        }
        Write-Output "---"
    }

# Average one counter across all samples. The match is on the end of the counter path.
function Get-Avg([string]$PathSuffix) {
    $vals = $allSamples | Where-Object { $_.Path -like "*$PathSuffix" } | ForEach-Object CookedValue
    if ($vals) { ($vals | Measure-Object -Average).Average } else { $null }
}

$avgTime  = Get-Avg '\% processor time'
$avgUtil  = Get-Avg '\% processor utility'
$avgPerf  = Get-Avg '\% processor performance'
$avgIntr  = Get-Avg '\% interrupt time'
$avgDpc   = Get-Avg '\% dpc time'
$avgQueue = Get-Avg '\processor queue length'
$avgAvail = Get-Avg '\available mbytes'
$avgRead  = Get-Avg '\avg. disk sec/read'
$avgWrite = Get-Avg '\avg. disk sec/write'

# ---------------------------------------------------------------------------
# 3. Top processes by CPU time
# ---------------------------------------------------------------------------
# CPUs is the total CPU-seconds each process has used since it started, so it
# shows which processes have done the most work rather than current usage.
# WS_MB = working set (RAM in use). High Handles/Threads can point to leaks.
Write-Section "3. Top 20 processes by accumulated CPU seconds"
Get-Process |
    Sort-Object CPU -Descending |
    Select-Object -First 20 Name, Id,
        @{ n = 'CPUs';    e = { [int]$_.CPU } },
        @{ n = 'WS_MB';   e = { [int]($_.WorkingSet64 / 1MB) } },
        Handles,
        @{ n = 'Threads'; e = { $_.Threads.Count } } |
    Format-Table -AutoSize | Out-String | Write-Output

$procs = Get-Process
Write-Output ("Total processes: {0}   Total handles: {1:N0}" -f $procs.Count, ($procs | Measure-Object Handles -Sum).Sum)

# ---------------------------------------------------------------------------
# 4. Temperature and per-core performance (thermal throttling check)
# ---------------------------------------------------------------------------
# The "Thermal Zone Information" counter reports temperature in KELVIN.
# Subtract 273.15 to get Celsius. For example, 373 K is about 100 C, the max
# safe temperature (TjMax) of most Intel laptop/NUC CPUs. At that point the
# hardware cuts the clock speed to protect itself.
#   % Passive Limit   - 100 means Windows is NOT limiting the CPU for heat.
#                       Lower values mean Windows is applying passive cooling.
#   Throttle Reasons  - 0 means Windows sees no throttle reason. The CPU and
#                       firmware can still throttle themselves without telling Windows,
#                       as happened here.
Write-Section "4. Thermal zones and per-core clock performance"
$maxTempC = $null
$thermal = Get-Counter -Counter @(
        '\Thermal Zone Information(*)\Temperature',
        '\Thermal Zone Information(*)\% Passive Limit',
        '\Thermal Zone Information(*)\Throttle Reasons'
    ) -ErrorAction SilentlyContinue
if ($thermal) {
    foreach ($s in $thermal.CounterSamples) {
        if ($s.Path -like '*\temperature') {
            $c = $s.CookedValue - 273.15
            if ($null -eq $maxTempC -or $c -gt $maxTempC) { $maxTempC = $c }
            Write-Output ("{0,-70} {1,6:N1} C" -f $s.Path, $c)
        } else {
            Write-Output ("{0,-70} {1,6}" -f $s.Path, $s.CookedValue)
        }
    }
} else {
    Write-Output "Thermal zone counters not available on this machine."
}

# Per-core performance: each logical CPU's current clock as a % of base clock.
# If every core reads about 20-30%, the whole CPU is being held back. That
# usually comes from heat or power limits, not from a single busy process.
Write-Output ""
Get-Counter '\Processor Information(*)\% Processor Performance' -ErrorAction SilentlyContinue |
    ForEach-Object { $_.CounterSamples } |
    Sort-Object InstanceName |
    ForEach-Object { Write-Output ("{0,-70} {1,6:N1} %" -f $_.Path, $_.CookedValue) }

# Short trend: take a few temperature and performance readings to see whether they stay pinned.
Write-Output ""
Write-Output "Temperature / clock trend (3 readings, 3s apart):"
1..3 | ForEach-Object {
    $t = (Get-Counter '\Thermal Zone Information(*)\Temperature' -ErrorAction SilentlyContinue).CounterSamples |
            Select-Object -First 1 -ExpandProperty CookedValue
    $p = (Get-Counter '\Processor Information(_Total)\% Processor Performance' -ErrorAction SilentlyContinue).CounterSamples |
            Select-Object -First 1 -ExpandProperty CookedValue
    $tText = if ($t) { "{0:N1} C" -f ($t - 273.15) } else { "n/a" }
    Write-Output ("  temp {0,-9} clock perf {1:N1}%" -f $tText, $p)
    Start-Sleep -Seconds 3
}

# ---------------------------------------------------------------------------
# 5. Power plan and firmware-throttling events
# ---------------------------------------------------------------------------
# The active power plan matters because Power Saver caps the CPU.
# Kernel-Processor-Power events in the System log:
#   ID 37 - "speed of processor ... is being limited by system firmware"
#   ID 35 / 26 - other processor power / throttling notices
#   ID 55 - processor capability info logged at boot (harmless and expected)
Write-Section "5. Power plan and processor-power events (last 14 days)"
Write-Output (powercfg /getactivescheme | Out-String).Trim()
Write-Output ""

$events = Get-WinEvent -FilterHashtable @{
        LogName      = 'System'
        ProviderName = 'Microsoft-Windows-Kernel-Processor-Power'
        Id           = 26, 35, 37
        StartTime    = (Get-Date).AddDays(-14)
    } -MaxEvents 10 -ErrorAction SilentlyContinue
if ($events) {
    $events | Format-Table TimeCreated, Id, Message -Wrap | Out-String | Write-Output
} else {
    Write-Output "No firmware/processor throttling events found."
}

# ---------------------------------------------------------------------------
# 6. Summary - flag the likely problems using common rule-of-thumb thresholds
# ---------------------------------------------------------------------------
Write-Section "6. Summary"
$logical = ($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum

if ($null -ne $maxTempC -and $maxTempC -ge 90) {
    $findings.Add(("CPU temperature is {0:N1} C (at or near TjMax). The CPU is very likely thermally throttling. Check the fan, dust, airflow and BIOS fan settings." -f $maxTempC))
}
if ($avgPerf -and $avgPerf -lt 50) {
    $findings.Add(("CPU is running at only {0:N0}% of base clock. Throttled by heat or power limits." -f $avgPerf))
}
if ($avgTime -and $avgUtil -and ($avgTime - $avgUtil) -gt 40) {
    $findings.Add(("Processor Time ({0:N0}%) is much higher than Utility ({1:N0}%). Task Manager shows Utility, so it under-reports how busy the CPU is." -f $avgTime, $avgUtil))
}
if ($avgQueue -and $logical -and $avgQueue -gt (2 * $logical)) {
    $findings.Add(("Processor queue length is {0:N0} for {1} logical CPUs. Threads are waiting for CPU time." -f $avgQueue, $logical))
}
if (($avgIntr + $avgDpc) -gt 10) {
    $findings.Add(("Interrupt + DPC time is {0:N1}%. This is high and may point to a driver or hardware issue." -f ($avgIntr + $avgDpc)))
}
if ($avgAvail -and $avgAvail -lt 1024) {
    $findings.Add(("Only {0:N0} MB RAM available. The system is under memory pressure." -f $avgAvail))
}
if (($avgRead -gt 0.020) -or ($avgWrite -gt 0.020)) {
    $findings.Add(("Disk latency is high (read {0:N3}s, write {1:N3}s)." -f $avgRead, $avgWrite))
}

if ($findings.Count -eq 0) {
    Write-Output "No obvious problems detected by the checks in this script."
} else {
    $findings | ForEach-Object { Write-Output " * $_" }
}
