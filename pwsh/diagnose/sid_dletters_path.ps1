# 1. Find the SID of the currently logged-on interactive user
$LoggedOnUserReg = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\S-1-5-21-*" -ErrorAction SilentlyContinue | 
    Where-Object { $_.ProfileImagePath -notmatch 'Acre|Default|Public' }

foreach ($Profile in $LoggedOnUserReg) {
    $UserSID = $Profile.PSChildName
    $UserName = Split-Path $Profile.ProfileImagePath -Leaf
    $RegistryPath = "Registry::HKEY_USERS\$UserSID\Network"
    
    # 2. Check if they have a Network key (where mapped drives live)
    if (Test-Path $RegistryPath) {
        Write-Host "--- Mapped Drives for User: $UserName ($UserSID) ---" -ForegroundColor Cyan
        
        Get-ChildItem -Path $RegistryPath | ForEach-Object {
            $DriveLetter = $_.PSChildName
            $RemotePath = (Get-ItemProperty $_.PSPath).RemotePath
            [PSCustomObject]@{
                DriveLetter = "${DriveLetter}:"
                NetworkPath = $RemotePath
            }
        } | Format-Table -AutoSize
    }
}
