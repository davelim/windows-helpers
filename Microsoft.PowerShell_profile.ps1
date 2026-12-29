# PowerShell helpers. Mostly a result of my attempts to:
# - have Linux-type experience (e.g. CLI, ability to open copy files, etc) in PowerShell
# - document various ways to interact with Windows 
# - interact data .DBF without spinning up DBF Manager app (crashes quite a bit)
# Install directory:
# - PowerShell5: C:\Users\$env:USERNAME\Documents\WindowsPowerShell 
# - PowerShell7: C:\Users\$env:USERNAME\Documents\PowerShell 
#Set-Location $HOME
$toolsPath = "C:\Users\$env:USERNAME\tools"
$nucTools = "$toolsPath\system_tools\firmware\NUC Tools_Aug_05_2025"
$iSetupCfgPath = "$nucTools\iSetupCfg\iSetupCfgWin\X64"
$logsPath = "C:\Users\$env:USERNAME\logs"
$pythonVenvs = "C:\Users\$env:USERNAME\venvs"

# Set-PSReadLineOption -EditMode Vi
# Set-PSReadLineOption -ViModeIndicator Cursor
# Remove-PSReadLineKeyHandler -Chord 'Ctrl+v'

# ENVIRONMENT VARIABLES
## VSToolsPath (build from PowerShell)
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -format json
    | ConvertFrom-Json
    | Select-Object -First 1
if ($vs) {
    $env:VSToolsPath = Join-Path `
       $vs.installationPath `
       ("MSBuild\Microsoft\VisualStudio\v{0}.0" -f $vs.installationVersion.Split('.')[0])
}

# HELPERS
function AddPath {
    param (
        [string] $newPath
    )
    if ($env:Path -split ';' -notcontains $newPath) {
        $env:Path += ";$newPath"
    }
}

# SYSTEM STUFF
function BiosInfo {
    Get-CimInstance -ClassName Win32_BIOS `
    | Select-Object Manufacturer, SMBIOSBIOSVersion, ReleaseDate
}
function BiosSettings {
    $cwd = $(Get-Location)
    $outputFile = "bios_settings_$(Get-Date -Format "yyyyMMdd").txt"

    if (Test-Path -Path $iSetupCfgPath) {
        $outputFile = "$iSetupCfgPath\$outputFile"
        Write-Host "Found NUC tools, get granular settings..."
        Set-Location "$iSetupCfgPath"
        Start-Process powershell -Verb RunAs `
            ".\iSetupCfgWin64.exe /o /s '$outputFile' /b" `
            -Wait
    }
    Get-CimInstance -ClassName Win32_ComputerSystem `
    | Select-Object * `
    | Format-List `
    | Out-File -FilePath "$outputFile" -Append

    Set-Location $cwd
    Write-Host "Settings in $outputFile..."
    if (Get-Command vim -ErrorAction SilentlyContinue) {
        vim "$outputFile"
    }
}
function BootToBios {
    shutdown /r /fw /t 0
}
function BootToRecovery {
    shutdown /r /o /t 0
}
function BootToSafemode {
    bcdedit /set "{current}" safeboot minimal
    shutdown /r /t 0
}
function NormalReboot {
    bcedit /deleteValue "{current}" safeboot
    shutdown /r /t 0
}
function CopyDirOrFile {
    param (
        [string] $source,
        [string] $destination
    )

    $sourcePath = Convert-Path $source
    $destinationPath = Convert-Path $destination
    Write-Host "source and destination paths... '$sourcePath', '$destinationPath'"
    # if source is directory and destination is file, error
    # if both files, copy source to destination
    # if source is file, destination is directory, copy source to destination/<leaf>
    # if source is directory, destination directory, copy each <leaf> in source to destination/<leaf>
    if (Test-Path -Path $destinationPath -PathType Leaf) {
        if (Test-Path -Path $sourcePath -PathType Container) {
            throw "Cannot copy directory ($sourcePath) to file Path($destinationPath)."
        } else {
            StreamCopy -sourcePath $sourcePath -destinationPath $destinationPath
        }
    } else {
        if (Test-Path -Path $sourcePath -PathType Container) {
            $sourceDir = $sourcePath
            $sourceFiles = Get-ChildItem -Path $sourcePath -File -Name
        } else {
            $sourceDir = Split-Path -Path $sourcePath
            $sourceFiles = Split-Path -Path $sourcePath -Leaf
        }

        $destinationDir = $destinationPath
        foreach ($file in $sourceFiles) {
            $sourcePath = Join-Path -Path $sourceDir -ChildPath $file
            $destinationPath = Join-Path -Path $destinationDir -ChildPath $file
            StreamCopy -sourcePath $sourcePath -destinationPath $destinationPath
        }
    }
}
function StreamCopy {
    param (
        [string] $sourcePath,
        [string] $destinationPath
    )
    Write-Host "Copying '$sourcePath' to '$destinationPath'..."
    $sourceStream = [System.IO.File]::Open($sourcePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    $destinationStream = [System.IO.File]::Create($destinationPath)

    $sourceStream.CopyTo($destinationStream)

    $sourceStream.Close()
    $destinationStream.Close()
}

function DiskInfo {
    Get-PhysicalDisk `
    | Select-Object DeviceId, Model, MediaType, Size
}
function DriverInfo {
    Get-WmiObject Win32_PnPSignedDriver `
    | Select-Object DeviceName, DriverDate, DriverName, FriendlyName, DriverVersion, Manufacturer
}
function DumpSystemLogs {
    param (
        [int] $minutes = 3,
        [int] $level = 3
    )
    # levels: 0-always, 1-critical, 2-error, 3-warning, 4-info, 5-debug.
    $StartTime = (Get-Date).AddMinutes(-$minutes)
    Write-Host "Dumping (0..$level) system logs starting at $StartTime."
    try {
        $logs = Get-WinEvent -FilterHashTable @{
            LogName = "System";
            Level = 0..$level;
            StartTime = $StartTime
        } -ErrorAction Stop
    } catch {
        if ($_.FullyQualifiedErrorId -match "NoMatchingEventsFound") {
            Write-Host "No events found."
        }
        return
    }
    $fileName = "syslog_$($StartTime.ToString("yyyyMMddTHHmmss"))"
    if (Test-Path -Path $logsPath) {
        $fileName = "$logsPath\$fileName"
        Write-Host "Dumping logs in $logsPath"
    }
    $logs | Export-Csv -Path "$filename.csv"
    $logs | Format-List | Out-File -FilePath "$filename.txt"
}
function EnvironVars {
    Start-Process "sysdm.cpl"
}
function FileIsLocked {
    param (
        [Parameter(Mandatory=$true)]
        [string]$Path
    )

    # Ensure the file actually exists first
    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        Write-Warning "File does not exist at: $Path"
        return $false
    }

    try {
        # Try to open the file with exclusive access (no sharing allowed)
        $fileStream = [System.IO.File]::Open($Path, 'Open', 'ReadWrite', 'None')
        
        # If successful, close it immediately and return false (not locked)
        $fileStream.Close()
        $fileStream.Dispose()
        return $false
    }
    catch {
        # An exception means another process has an exclusive lock on it
        return $true
    }
}
function GetContentForHeadOrTail {
    param (
        [switch] $tail,
        [string] $file,
        [int] $nLines = 10,
        [switch] $follow
    )
    if ($tail) {
        if ($follow) {
            Get-Content $file -tail $nLines -wait
        } else {
            Get-Content $file -tail $nLines
        }
    } else {
        Get-Content $file -head $nLines
    }
}
function GetProcessWhere {
    param (
        [string] $nameExp
    )
    if ([string]::IsNullOrEmpty($nameExp)) {
        $nameExp = "*"
    }
    Get-Process | Where {$_.ProcessName -Like "$nameExp"}
}
function CGdriveToG {
    subst G: "C:\gdrive\"
}
function MemoryScanResults {
    $memoryScanResult = Get-WinEvent -FilterHashTable @{
        LogName='System'
        Id=1101,1201
    } -ErrorAction Ignore `
    | Where {$_.ProviderName -Match 'MemoryDiagnostics-Results'}
    if ($memoryScanResults) {
        Write-Host "$memoryScanResult"
    } else {
        Write-Host "No memory scan results."
    }
}
function HeadFirstNLines {
    param (
        [string] $file,
        [int] $nLines = 10
    )

    GetContentForHeadOrTail -file $file -nLines $nLines
}
function RunAndTee {
    param (
        [string] $app,
        [string] $argList,
        [string] $logFile
    )
    # TODO:
    # Start-Process powershell -ArgumentList "-Command $app $argList" -NoNewWindow 2>&1 `
    #| Tee-Object -FilePath $logFile -Wait
}
function RunAsAdmin {
    Start-Process wt -Verb RunAs
}
function ScanAndRepair {
    # Requires admin privileges
    # Scan MS system files, replaces incorrect versions with correct versions.
    sfc /scannow
    # Fix Windows image
    DISM /Online /Cleanup-Image /RestoreHealth
    # When system restarts next time...
    # - do memory scan
    mdsched.exe /s
    # - check disk, and fix.
    echo Y | chkdsk C: /f
    # fix boot files (only available in 'Windows Recovery Environment)
    # TODO: bootrec /fixmbr
    # TODO: bootrec /fixboot
    # TODO: bootrec /scanos
    # TODO: bootrec /rebuildbcd
}
function TailLastNLines {
    param (
        [string] $file,
        [int] $nLines = 10,
        [switch] $follow 
    )

    GetContentForHeadOrTail -tail -file $file -nLines $nLines $follow
}
function ResetGraphicsSubsystem {
    # Notes:
    # Other things to try
    # - reset graphics driver: Win + Ctrl + Shift + B
    # - cycle display output: Win + P, P, Enter
    Get-Process -Name explorer | Stop-Process -Force; Start-Process explorer
    Get-Process -Name dwm | Stop-Process -Force; Start-Process dwm
}
function RestartAndSyncTime {
    Start-Process powershell -Verb RunAs `
        "Restart-Service w32time; w32tm /resync" `
        -Wait
}
function LoadEnvironmentVariables {
	foreach($level in "Machine","User") {
	   [Environment]::GetEnvironmentVariables($level).GetEnumerator() | ForEach-Object {
		  # For Path variables, append the new values to avoid overwriting
		  if($_.Name -match '^Path$') { 
			 $_.Value =
                 ($((Get-Content "Env:$($_.Name)") + ";$($_.Value)") -split ';'
                 | Select-Object -unique) -join ';'
		  }
		  $_
	   } | Set-Content -Path { "Env:$($_.Name)" }
	}
}
function SysteminfoBoottime {
    systeminfo | find "System Boot Time"
}
Set-Alias -Name ash -Value RunAsAdmin
Set-Alias -Name bootbios -Value BootToBios
Set-Alias -Name bootnorm -Value NormalReboot
Set-Alias -Name bootrec -Value BootToRecovery
Set-Alias -Name bootsafe -Value BootToSafemode
Set-Alias -Name dumplogs -Value DumpSystemLogs
Set-Alias -Name envvars -Value EnvironVars
Set-Alias -Name flocked -Value FileIsLocked
Set-Alias -Name grep -Value Select-String
Set-Alias -Name head -Value HeadFirstNLines
Set-Alias -Name lsbios -Value BiosInfo
Set-Alias -Name lsbioss -Value BiosSettings
Set-Alias -Name lsdisk -Value DiskInfo
Set-Alias -Name lsdrivers -Value DriverInfo
Set-Alias -Name lssys -Value systeminfo
Set-Alias -Name mapg -Value CGdriveToG
#Set-Alias -Name ps -Value GetProcessWhere
Set-Alias -Name psgui -Value resmon
#Set-Alias -Name scpy -Value CopyDirOrFile  # function not ready for prime time
Set-Alias -Name services -Value services.msc
Set-Alias -Name srcvars -Value LoadEnvironmentVariables
Set-Alias -Name synctime -Value RestartAndSyncTime
Set-Alias -Name syslogs -Value eventvwr
Set-Alias -Name tail -Value TailLastNLines
Set-Alias -Name runt -Value RunAndTee
Set-Alias -Name uptime -Value SysteminfoBoottime
Set-Alias -Name resetgraphics -Value ResetGraphicsSubsystem

# NAVIGATION
function GoDownloads {
    Set-Location -Path "C:\Users\$env:USERNAME\Downloads"
}
function GoRepos {
    Set-Location -Path "C:\Users\$env:USERNAME\source\repos"
}
function GoTemp {
    Set-Location -Path "C:\Users\$env:USERNAME\AppData\Local\Temp"
}
function GoPerf {
    $dateDir = (Get-Date -Day 1).AddDays(-1).ToString("yyyyMMdd")
    Set-Location -Path "F:\ST\DAILY\prices\MF\$dateDir"
}
function GoVscodeSettings {
    Set-Location -Path "C:\Users\dave.lim\AppData\Roaming\Code\User\profiles\-132bcfb"
}
Set-Alias -Name cdd -Value GoDownloads
Set-Alias -Name cdr -Value GoRepos
Set-Alias -Name cdt -Value GoTemp
Set-Alias -Name cdp -Value GoPerf
Set-Alias -Name cdvsc -Value GoVscodeSettings

# UTILS
function UnzipFile {
    param (
        [string] $file
    )
    Expand-Archive -Path $file -DestinationPath (Split-Path -Path $file -Parent)
}
Set-Alias -Name unzip -Value UnzipFile

function Timer {
    param (
        [int] $seconds
    )
    for ($i = 0; $i -lt $seconds; $i++) {
        sleep 1 
        if ($i % 10 -eq 0) {
            Write-Host "$i seconds..." 
        }
    }
}

# PYTHON
function ActivateVenv {
    param (
        [string] $env
    )
    if (-not (Test-Path -Path "$pythonVenvs\$env")) {
        Write-Host "No $env creating one before activating."
        python -m venv  "$pythonVenvs\$env"
    }
    & "$pythonVenvs\$env\Scripts\Activate.ps1"
}
function ListVenv {
    Write-Host ((ls "$pythonVenvs").Name -split " ") -Separator "`n"
}
Set-Alias -Name av -Value ActivateVenv
Set-Alias -Name lsvenv -Value ListVenv 

# *-to-sql
function DbfToSql {
    param (
        [string] $dir
    )
    $cwd = $(Get-Location)
    $dbfDir = Resolve-Path $dir
    $dbfPath = "$toolsPath\dbf"
    $sqlFile = "test.db"

    Set-Location $dbfPath
    av dbf
    python .\dbf_to_sql.py $dbfDir $sqlFile
    deactivate

    Set-Location $cwd
    sqlite3 "$dbfPath\$sqlFile"
}
## TODO: mostly ripped from DbfToSql, should probably DRY code out a little.
function CsvToSql {
    param (
        [string] $dir
    )
    $cwd = $(Get-Location)
    $csvDir = Resolve-Path $dir
    $csvPath = "$toolsPath\csv"
    $sqlFile = "csv_$(Get-Date -Format "yyyyMMdd").db"

    Set-Location $csvPath
    av perf
    python .\csv_to_sql.py $csvDir $sqlFile
    deactivate

    Set-Location $cwd
    sqlite3 "$csvPath\$sqlFile"
}
Set-Alias -Name tosql -Value DbfToSql
Set-Alias -Name ctosql -Value CsvToSql

# WSL
# TODO: check with Jay whether it's ok to "add user account to the
# 'Logon as a service' security policy":
# - `> secpol.msc`
# - "Logon as a service" -> "Add User or Group"
# - `> gpupdate /force`
function StartWSL {
    Start-Process powershell -Verb RunAs `
       "Get-Service vmcompute | Restart-Service" `
       -Wait
    Start-Process wsl
}
Set-Alias -Name swsl -Value StartWSL
