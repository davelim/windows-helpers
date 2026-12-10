# Processes with most threads stuck in "Ready" queue. Help focus efforts on
# what to diagnose.
Get-CimInstance Win32_Thread -Filter "ThreadState = 1"
| Group-Object ProcessHandle
| Sort-Object Count -Descending
| Select-Object -First 10 Count, @{
    N='ProcessName'
    E={(Get-Process -Id $_.Name -ErrorAction SilentlyContinue).Name}
},
@{
    N='PID'
    E={$_.Name}
}
