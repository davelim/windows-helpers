param(
    [Parameter(Mandatory=$true)][string]$VhdxPath
)

if ((Get-Item $VhdxPath).IsReadOnly) {
    Write-Host "$VhdxPath is read only." -ForegroundColor Red
} else {
    Write-Host "$VhdxPath is _not_ read only." -ForegroundColor Green
}

try {
    $fs=[IO.File]::Open($VhdxPath,'Open','ReadWrite','None')
    $fs.Close()
    $fs.Dispose()
    Write-Host "$VhdxPath is accessiable." -ForegroundColor Green
} catch {
    $msg = $_.Exception.Message
    Write-Host "Could not open $VhdxPath ($msg)." -ForegroundColor Red
}

$user = whoami
if (($acls = ((icacls $VhdxPath)-join"`n")) -like "*$user*") {
    Write-Host "$user has permission to access $VhdxPath." -ForegroundColor Green
} else {
    Write-Host "$acls`n- $user does have access to $VhdxPath." -ForegroundColor Red
}

Write-Host "Other diagnostics (require privileges)...
# Verify VhdType is not 'Differencing', or ParentPath is reachable
> Get-VHD $VhdxPath | fl Path,VhdType,ParentPath,Size,FileSize,DiskIdentifier
# Verify file is a 'virtual hard disk'
> Test-VHD $VhdxPath
"

$logFile = "$((Get-Item $VhdxPath).Basename)_vhdmp_op.log"
Get-WinEvent -FilterHashtable @{
  LogName='Microsoft-Windows-VHDMP-Operational'; Level=1,2,3,4; StartTime=(Get-Date).AddHours(-2)
} `
| fl TimeCreated,Id,Message > $logFile
Write-Host "VHD and disk image mount logs for the last 2 hours are in $logFile."
