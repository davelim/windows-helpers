# Heavy processes with massive thread counts cause constant context switching.
# Check top CPU consumers and thread counts. If some app is a hog, we may
# need to restart/kill app.
Get-Process
| Sort-Object CPU -Descending
| Select-Object -First 10 Name, Id, @{
    N='Threads'
    E={$_.Threads.Count}
}, CPU
