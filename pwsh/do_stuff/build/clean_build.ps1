# TL;DR - our solution contains both legacy and modern/SDK-style projects.
# - "dotnet build" (and "dotnet test") only work for SDK-style projects, e.g.
#  TaglichTest or SecureSendAuth.Test.
# - need to use MSBuild.exe for the full solution.
# Script builds everything from scratch (equivalent to clean checkout).
$nugetConf = Join-Path $HOME "AppData\Roaming\NuGet\NuGet.Config"
$srcDir    = Join-Path $HOME "source\repos\ekonnect3"
$solution  = "Ekonnect.sln"
$yarnPrjs  = @("AdminMVC", "ParticipantMVC", "sponsor\SecureSendAdminMVC", "sponsor\SecureSendWebMVC")

Push-Location $srcDir

if ((Read-Host "Git reset and clean $(Get-Location)? (Y/N)") -ne 'Y') {
    Pop-Location; return
}

Write-Host "Cleaning source tree, clearing NuGet..."
git reset --hard; git clean -xfd
dotnet nuget locals all --clear

Write-Host "Installing yarn packages..."
foreach ($prj in $yarnPrjs) {
    Push-Location $prj
    yarn install
    Pop-Location
}

# Write-Host "Installing NuGet packages (dotnet restore)..."
# dotnet restore --force --no-cache --configfile ${nugetConf}

Write-Host "Building..."
& "C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\MSBuild.exe" `
    "${srcDir}\${solution}" `
    /t:Restore,Build `
    /p:Configuration=Debug `
    /m `
    /nologo '/clp:ErrorsOnly;Summary' 2>&1 `
    | Select-Object -Last 4

Pop-Location
