# User processes don't add up to high usage, check if driver is starving the
# CPU. If consistently above 5-10%, interrupts are starving CPU. May need to
# update/roll back driver. Note: already in Diagnose-Performance.ps1
Get-Counter '\Processor(_Total)\% Interrupt Time', '\Processor(_Total)\% DPC Time'
