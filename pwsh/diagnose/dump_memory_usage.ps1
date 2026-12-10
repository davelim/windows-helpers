$memlog = "$(Get-Date -Format 'yyyyMMdd')_mem.log"

Get-Counter '\Memory\Committed Bytes'
| % { "memory committed bytes: $([math]::Round($_.CounterSamples[0].CookedValue/1GB,1)) GB" }
| Tee-Object $memlog

Get-Process
| Sort-Object WorkingSet -Descending
| Select-Object -First 10 Name, Id,
    @{Name="RAM_MB"; Expression={[math]::Round($_.WorkingSet64 / 1MB, 2)}},
    @{Name="PagedMem_MB"; Expression={[math]::Round($_.PagedMemorySize64 / 1MB, 2)}},
    @{Name="VirtualMem_MB"; Expression={[math]::Round($_.VirtualMemorySize64 / 1MB, 2)}}
| Format-Table -AutoSize
| Tee-Object -Append $memlog
