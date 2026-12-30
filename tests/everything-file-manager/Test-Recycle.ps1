<#
.SYNOPSIS
Checks on Windows that Send-ToRecycleBin.ps1 recycles what it should and refuses the rest.

.DESCRIPTION
Works only in a new folder under %LOCALAPPDATA%\Temp. A few tiny test files and folders
end up in the Recycle Bin. No agent is needed.

.EXAMPLE
.\Test-Recycle.ps1
#>
[CmdletBinding()]
param(
    [string]$Script,
    [string]$Parent = (Join-Path $env:LOCALAPPDATA 'Temp')
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
# Not a parameter default: there, powershell.exe -File leaves $PSScriptRoot empty.
if (-not $Script) { $Script = Join-Path $PSScriptRoot '..\..\everything-file-manager\scripts\Send-ToRecycleBin.ps1' }
$Script = (Resolve-Path -LiteralPath $Script).ProviderPath
$root = Join-Path $Parent ('efm-recycle-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$records = Join-Path $root 'records'
$log = Join-Path $records 'operations.jsonl'
[void][IO.Directory]::CreateDirectory($records)
$script:run = 0
$script:failures = 0
$script:skipped = 0

function Add-File([string]$Relative, [string]$Text = 'same content') {
    $path = Join-Path $root $Relative
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllText($path, $Text)
    return $path
}

function Add-Folder([string]$Relative) {
    return [IO.Directory]::CreateDirectory((Join-Path $root $Relative)).FullName
}

# mklink, unlike New-Item in Windows PowerShell, makes symbolic links without
# administrator rights when Developer Mode is on.
# Names are relative to the test folder, so no quoting is needed.
function Add-Link([string]$Name, [string]$Target, [string]$Switch) {
    Push-Location -LiteralPath $root
    try { & cmd.exe /c "mklink $Switch $Name $Target >nul 2>nul" } finally { Pop-Location }
    return Join-Path $root $Name
}

function Get-Approved([string]$Path, [string]$ReasonType, [string]$KeepPath, [string]$Sha256) {
    $script:run++
    $report = Join-Path $records "check-$($script:run).csv"
    & $Script -CheckOnly -LiteralPath $Path -ReportPath $report | Out-Null
    $row = @(Import-Csv -LiteralPath $report -Encoding UTF8)[0]
    $row.status = 'approved'
    $row.reasonType = $ReasonType
    $row.keepPath = $KeepPath
    $row.sha256 = $Sha256
    return $row
}

# Returns "status" or "status:reason", or "stopped: message" if the run was refused.
function Invoke-Approved($Row, [string]$ListSha256) {
    $script:run++
    $list = Join-Path $records "approved-$($script:run).csv"
    $report = Join-Path $records "report-$($script:run).csv"
    $csv = (@($Row) | ConvertTo-Csv | Where-Object { $_ -notlike '#TYPE*' }) -join [Environment]::NewLine
    [IO.File]::WriteAllText($list, $csv, (New-Object Text.UTF8Encoding $true))
    if (-not $ListSha256) { $ListSha256 = (Get-FileHash -LiteralPath $list -Algorithm SHA256).Hash }
    try { & $Script -ListPath $list -ListSha256 $ListSha256 -OperationLog $log -ReportPath $report | Out-Null }
    catch { return "stopped: $($_.Exception.Message)" }
    $result = @(Import-Csv -LiteralPath $report -Encoding UTF8)[0]
    if ($result.reason) { return "$($result.status):$($result.reason)" }
    return $result.status
}

# Compares the outcome, and whether the item is still there, with what is expected.
function Assert-Result([string]$Name, [string]$Actual, [string]$Expected, [string]$Path) {
    $gone = -not (Test-Path -LiteralPath $Path)
    if ($Actual -like $Expected -and $gone -eq ($Expected -eq 'recycled')) { "PASS  $Name"; return }
    $script:failures++
    "FAIL  $Name"
    "      expected: $Expected"
    "      actual:   $Actual, item $(if ($gone) { 'gone' } else { 'still there' })"
}

$hash = (Get-FileHash -LiteralPath (Add-File 'hash.txt') -Algorithm SHA256).Hash
"Folder: $root"

$path = Add-File 'plain.txt'
Assert-Result 'plain file' (Invoke-Approved (Get-Approved $path 'delete')) 'recycled' $path
$last = @([IO.File]::ReadAllLines($log))[-1] | ConvertFrom-Json
Assert-Result 'the log can identify the recycled file' "$([bool]($last.after.fileId -and $last.after.recycledPath))" 'True' $root

$path = Add-File 'no-type.txt'
Assert-Result 'no reasonType' (Invoke-Approved (Get-Approved $path '')) 'stopped: Missing or unknown reasonType*' $path
Assert-Result 'duplicate without keepPath' (Invoke-Approved (Get-Approved $path 'duplicate' '' $hash)) 'stopped: A duplicate needs*' $path
Assert-Result 'duplicate without hash' (Invoke-Approved (Get-Approved $path 'duplicate' (Add-File 'keep.txt') '')) 'stopped: A duplicate needs*' $path
Assert-Result 'list changed after approval' (Invoke-Approved (Get-Approved $path 'delete') ('0' * 64)) 'stopped: The list has changed*' $path

$path = Add-File 'copy.txt'
Assert-Result 'duplicate' (Invoke-Approved (Get-Approved $path 'duplicate' (Add-File 'keep.txt') $hash)) 'recycled' $path

$path = Add-File 'original.txt'
$row = Get-Approved $path 'duplicate' (Add-File 'keep-gone.txt') $hash
[IO.File]::Delete((Join-Path $root 'keep-gone.txt'))
Assert-Result 'kept file is gone' (Invoke-Approved $row) 'held:kept_copy_missing' $path

$link = Add-Link 'link.txt' 'original.txt'
if (Test-Path -LiteralPath $link) {
    Assert-Result 'kept file is a symbolic link to the original' (Invoke-Approved (Get-Approved $path 'duplicate' $link $hash)) 'held:kept_copy_is_link' $path
    [IO.File]::Delete($link)
}
else { $script:skipped++; 'SKIP  kept file is a symbolic link to the original (turn on Developer Mode or run as administrator)' }

$path = Add-File 'real\inside.txt'
$junction = Add-Link 'junction' 'real' '/J'
$through = Join-Path $junction 'inside.txt'
Assert-Result 'file reached through a junction' (Invoke-Approved (Get-Approved $through 'delete')) 'held:not_the_real_path:*' $path
Assert-Result 'kept file reached through a junction' (Invoke-Approved (Get-Approved $path 'duplicate' $through $hash)) 'held:kept_copy_not_the_real_path:*' $path
[IO.Directory]::Delete($junction)

$path = Add-File 'replaced.txt'
$time = [IO.File]::GetLastWriteTimeUtc($path)
$row = Get-Approved $path 'delete'
# Made before the old file goes, so that the two cannot share a file ID.
$new = Add-File 'replacement.txt' 'SAME CONTENT'
[IO.File]::Delete($path)
[IO.File]::Move($new, $path)
[IO.File]::SetLastWriteTimeUtc($path, $time)
Assert-Result 'replaced by a file of the same size and time' (Invoke-Approved $row) 'held:fileId_changed' $path

$path = Add-Folder 'empty'
Assert-Result 'empty folder' (Invoke-Approved (Get-Approved $path 'empty_folder')) 'recycled' $path

$path = Add-Folder 'hidden'
$hidden = Add-File 'hidden\note.txt' ''
[IO.File]::SetAttributes($hidden, [IO.FileAttributes]::Hidden)
Assert-Result 'folder with an empty hidden file' (Invoke-Approved (Get-Approved $path 'empty_folder')) 'held:folder_not_empty' $path

$path = Add-Folder 'filled-later'
$row = Get-Approved $path 'empty_folder'
Start-Sleep -Milliseconds 50
[void](Add-File 'filled-later\new.txt')
Assert-Result 'file added to an empty folder after approval' (Invoke-Approved $row) 'held:*' $path

# The two folders are on one drive here, but the comparison is the same.
$path = Add-Folder 'album'
[void](Add-File 'album\1.txt'); [void](Add-File 'album\2.txt')
$keep = Add-Folder 'album-copy'
[void](Add-File 'album-copy\1.txt')
Assert-Result 'moved folder without keepPath' (Invoke-Approved (Get-Approved $path 'cross_volume_move')) 'stopped: A moved item needs*' $path
Assert-Result 'moved folder with an incomplete copy' (Invoke-Approved (Get-Approved $path 'cross_volume_move' $keep)) 'held:kept_copy_differs' $path
# Junctions need no special rights, and go through the same link check as a kept file.
$junction = Add-Link 'album-link' 'album' '/J'
Assert-Result 'kept folder is a junction to the original' (Invoke-Approved (Get-Approved $path 'cross_volume_move' $junction)) 'held:kept_copy_is_link' $path
Assert-Result 'the item itself is a junction' (Invoke-Approved (Get-Approved $junction 'delete')) 'held:link' $junction
[IO.Directory]::Delete($junction)
[void](Add-File 'album-copy\2.txt')
Assert-Result 'moved folder with a complete copy' (Invoke-Approved (Get-Approved $path 'cross_volume_move' $keep)) 'recycled' $path

''
"$(if ($script:failures) { "FAIL: $($script:failures) failed" } else { 'PASS' }), skipped: $($script:skipped), PowerShell $($PSVersionTable.PSVersion), Windows $([Environment]::OSVersion.Version)"
'You can delete the folder shown above.'
exit [int]($script:failures -gt 0)
