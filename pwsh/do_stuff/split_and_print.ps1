$inputPdfPath = "$HOME\scratch\pdf\split_and_print\SMM_2026_AA and RE.pdf"
$splitFile = $true
$resumeFrom = 0

$cwd = $PSScriptRoot
$outFileDir = Join-Path $cwd "output_pdfs_$(Get-Date -Format 'yyyyMMdd')"
New-Item -ItemType Directory -Force -Path $outFileDir | Out-Null

Push-Location $outFileDir
$inputPdf = $(Get-Item $inputPdfPath)
$splitFileBase = $inputPdf.BaseName.Replace(' ', '_')

# Split master file (assume working in $outFileDir). File name format for
# "split file" is "<master file name with spaces replaced>_<i>.pdf".
$pagesPerSplit = 4
if ($splitFile) {
    if ((Get-ChildItem -File).Count -ne 0) {
        $confirmDelete = $(Read-Host -Prompt "Delete 'old' split files (y/n)?")
		if ([regex]::IsMatch($confirmDelete, "(?i)y(?:es)?")) {
		    Get-ChildItem -Path $outFileDir -File | Remove-Item
        }
    }

    qpdf.exe --split-pages=$pagesPerSplit $inputPdf.FullName "pages.pdf"

	Write-Host "'Rename' files for simpler handling/sorting..."
	$i = 0
	foreach ($f in $(Get-ChildItem -File -Filter "pages*.pdf")) {
        $iName = "$($splitFileBase)_$("{0:d8}" -f $i)$($f.Extension)"
        Write-Host "- $f -> $iName"
		Copy-Item $f.FullName -Destination $iName
		$i++
    }
}

# Send files to printer (assume working in $outFileDir). One "split" file per
# job, throttling sends based on number of jobs already in job queue.
# 1. maximum number of jobs allowed is gated by printer memory (e.g. 8G for
#  AltaLink C8270) and file size (e.g. 200MB for "LOCAL 309 Wireman's Pension
#  Plan, Summary of Material Modification"). In case others want to use
#  printer, set max to 100 jobs so there is significant margin of safety
#  (hopefully).
# 2. throttle logic:
#  - if there are less than $maxPrintJobs in queue, send file;
#  - otherwise sleep for 10 seconds, then check queue again;
#  - max time script waits for job queue to drain is 10 minutes (600 seconds).
$printer = "COPIER4 PS Bi-Fold Letter"
$maxPrintJobs = 100
$maxWaitTime = 600

$files =
    Get-ChildItem -File -Filter "$splitFileBase*"
    | Where-Object { $_.BaseName -match '_(\d+)$' -and [int]$Matches[1] -ge $resumeFrom }
    | Sort-Object { [void]($_.BaseName -match '_(\d+)$'); [int]$Matches[1] }
foreach ($f in $files) {
    Write-Host "$($f)"
    Write-Host "$($f.FullName)"
    Write-Host "$($f.BaseName)"
    Write-Host "$($f.Extension)"
}
<#
foreach ($f in $files) {
    $waitPrinterTime = 0; $currentJobs = $(Get-PrintJob -PrinterName $printer).Count
    while ($waitPrinterTime -lt $maxWaitTime -and $currentJobs -ge $maxPrintJobs) {
        Write-Host "Queued jobs @ $currentJobs; waiting a bit..."
        Start-Sleep -Seconds 10
        $waitPrinterTime += 10

        $currentJobs = $(Get-PrintJob -PrinterName $printer).Count
    }

    if ($currentJobs -lt $maxPrintJobs) {
        Write-Host "Sending $f to printer..."
        PDFtoPrinterNative.exe $f $printer /duplex
    } else {
        Write-Host "Too many jobs ($currenJobs), stopped before sending $f to printer."
        if ($waitPrinterTime -ge $maxWaitTime) {
            Write-Host -ForegroundColor Black -BackgroundColor Yellow `
                "Waited $waitPrinterTime, still more than $maxPrintJobs jobs in printer, please check printer and try again."
        }
    }
}
#>

Pop-Location
