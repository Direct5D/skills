#Requires -Version 5.1
<#
.SYNOPSIS
Sends files or folders to the Windows Recycle Bin, or leaves them where they are.

.DESCRIPTION
DRAFT: not yet tested on Windows. Try it on disposable files first.

Each item is handled on its own. An item is recycled only when every check
passes, and it counts as recycled only when the Shell returns its new location
in the Recycle Bin. There is no fallback to permanent deletion.

Status values: ready (CheckOnly), recycled, held (not touched), failed (still in
place), unverified (gone, but not confirmed in the Recycle Bin; the run stops).

Exit codes: 0 all ready or recycled, 1 error or failed/unverified items,
2 some items held.

.PARAMETER ListPath
UTF-8 CSV with a "source" column. Optional columns: id, phase, size, mtimeUtc.
Rows whose phase is set to anything but "recycle" are ignored. If size or
mtimeUtc is given, a mismatch holds the item.

.PARAMETER ListSha256
Expected SHA-256 of the list. The run stops if the list has changed.

.PARAMETER OperationLog
operations.jsonl to append to. Required unless CheckOnly is used.

.PARAMETER ReportPath
Optional CSV with one row per item. An existing file is never overwritten.

.PARAMETER CheckOnly
Runs the checks and changes nothing. Use it before copying across volumes.

.EXAMPLE
& .\Send-ToRecycleBin.ps1 -LiteralPath 'D:\a.txt','D:\b.txt' -CheckOnly

.EXAMPLE
& .\Send-ToRecycleBin.ps1 -ListPath $plan -ListSha256 $hash -OperationLog $log
#>
[CmdletBinding(DefaultParameterSetName = 'Path')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'Path')]
    [string[]]$LiteralPath,

    [Parameter(Mandatory = $true, ParameterSetName = 'List')]
    [string]$ListPath,

    [Parameter(ParameterSetName = 'List')]
    [string]$ListSha256,

    [string]$OperationLog,
    [string]$ReportPath,
    [switch]$CheckOnly
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$source = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace EverythingFileManager
{
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItem
    {
        [PreserveSig] int BindToHandler(IntPtr pbc, ref Guid bhid, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int GetParent(out IShellItem parent);
        [PreserveSig] int GetDisplayName(uint sigdn, out IntPtr name);
        [PreserveSig] int GetAttributes(uint mask, out uint attributes);
        [PreserveSig] int Compare(IShellItem other, uint hint, out int order);
    }

    [ComImport, Guid("04b0f1a7-9490-44bc-96e1-4296a31252e2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IFileOperationProgressSink
    {
        [PreserveSig] int StartOperations();
        [PreserveSig] int FinishOperations(int result);
        [PreserveSig] int PreRenameItem(uint flags, IShellItem item, [MarshalAs(UnmanagedType.LPWStr)] string newName);
        [PreserveSig] int PostRenameItem(uint flags, IShellItem item, [MarshalAs(UnmanagedType.LPWStr)] string newName, int result, IShellItem created);
        [PreserveSig] int PreMoveItem(uint flags, IShellItem item, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName);
        [PreserveSig] int PostMoveItem(uint flags, IShellItem item, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName, int result, IShellItem created);
        [PreserveSig] int PreCopyItem(uint flags, IShellItem item, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName);
        [PreserveSig] int PostCopyItem(uint flags, IShellItem item, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName, int result, IShellItem created);
        [PreserveSig] int PreDeleteItem(uint flags, IShellItem item);
        [PreserveSig] int PostDeleteItem(uint flags, IShellItem item, int result, IShellItem created);
        [PreserveSig] int PreNewItem(uint flags, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName);
        [PreserveSig] int PostNewItem(uint flags, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName, [MarshalAs(UnmanagedType.LPWStr)] string template, uint attributes, int result, IShellItem created);
        [PreserveSig] int UpdateProgress(uint total, uint done);
        [PreserveSig] int ResetTimer();
        [PreserveSig] int PauseTimer();
        [PreserveSig] int ResumeTimer();
    }

    // Every method up to the last one used must stay declared, in this order.
    [ComImport, Guid("947aab5f-0a5c-4c13-b4d6-4bf7836fc9f8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IFileOperation
    {
        [PreserveSig] int Advise(IFileOperationProgressSink sink, out uint cookie);
        [PreserveSig] int Unadvise(uint cookie);
        [PreserveSig] int SetOperationFlags(uint flags);
        [PreserveSig] int SetProgressMessage([MarshalAs(UnmanagedType.LPWStr)] string message);
        [PreserveSig] int SetProgressDialog(IntPtr dialog);
        [PreserveSig] int SetProperties(IntPtr properties);
        [PreserveSig] int SetOwnerWindow(IntPtr owner);
        [PreserveSig] int ApplyPropertiesToItem(IShellItem item);
        [PreserveSig] int ApplyPropertiesToItems(IntPtr items);
        [PreserveSig] int RenameItem(IShellItem item, [MarshalAs(UnmanagedType.LPWStr)] string newName, IntPtr sink);
        [PreserveSig] int RenameItems(IntPtr items, [MarshalAs(UnmanagedType.LPWStr)] string newName);
        [PreserveSig] int MoveItem(IShellItem item, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string newName, IntPtr sink);
        [PreserveSig] int MoveItems(IntPtr items, IShellItem folder);
        [PreserveSig] int CopyItem(IShellItem item, IShellItem folder, [MarshalAs(UnmanagedType.LPWStr)] string copyName, IntPtr sink);
        [PreserveSig] int CopyItems(IntPtr items, IShellItem folder);
        [PreserveSig] int DeleteItem(IShellItem item, IntPtr sink);
        [PreserveSig] int DeleteItems(IntPtr items);
        [PreserveSig] int NewItem(IShellItem folder, uint attributes, [MarshalAs(UnmanagedType.LPWStr)] string name, [MarshalAs(UnmanagedType.LPWStr)] string template, IntPtr sink);
        [PreserveSig] int PerformOperations();
        [PreserveSig] int GetAnyOperationsAborted([MarshalAs(UnmanagedType.Bool)] out bool aborted);
    }

    [ComVisible(true), ClassInterface(ClassInterfaceType.None)]
    public class RecycleSink : IFileOperationProgressSink
    {
        const int E_ABORT = unchecked((int)0x80004004);
        const uint TSF_DELETE_RECYCLE_IF_POSSIBLE = 0x80;

        public bool NotRecyclable;
        public bool Finished;
        public bool InRecycleBin;
        public int DeleteResult;
        public string Location;

        public int PreDeleteItem(uint flags, IShellItem item)
        {
            if ((flags & TSF_DELETE_RECYCLE_IF_POSSIBLE) == 0)
            {
                NotRecyclable = true;
                return E_ABORT;
            }
            return 0;
        }

        // The Shell passes the item's new Recycle Bin entry, or null if it was destroyed.
        public int PostDeleteItem(uint flags, IShellItem item, int result, IShellItem created)
        {
            Finished = true;
            DeleteResult = result;
            InRecycleBin = created != null;
            if (created != null) Location = Recycler.GetPath(created);
            return 0;
        }

        // Only deletion is ever expected here, so refuse everything else.
        public int PreRenameItem(uint f, IShellItem i, string n) { return E_ABORT; }
        public int PreMoveItem(uint f, IShellItem i, IShellItem d, string n) { return E_ABORT; }
        public int PreCopyItem(uint f, IShellItem i, IShellItem d, string n) { return E_ABORT; }
        public int PreNewItem(uint f, IShellItem d, string n) { return E_ABORT; }

        public int StartOperations() { return 0; }
        public int FinishOperations(int r) { return 0; }
        public int PostRenameItem(uint f, IShellItem i, string n, int r, IShellItem c) { return 0; }
        public int PostMoveItem(uint f, IShellItem i, IShellItem d, string n, int r, IShellItem c) { return 0; }
        public int PostCopyItem(uint f, IShellItem i, IShellItem d, string n, int r, IShellItem c) { return 0; }
        public int PostNewItem(uint f, IShellItem d, string n, string t, uint a, int r, IShellItem c) { return 0; }
        public int UpdateProgress(uint t, uint d) { return 0; }
        public int ResetTimer() { return 0; }
        public int PauseTimer() { return 0; }
        public int ResumeTimer() { return 0; }
    }

    public class RecycleResult
    {
        public string Outcome;
        public string Location;
        public int HResult;
    }

    public static class Recycler
    {
        const uint FOF_SILENT = 0x0004;
        const uint FOF_NOERRORUI = 0x0400;
        const uint FOF_WANTNUKEWARNING = 0x4000;
        const uint FOFX_RECYCLEONDELETE = 0x00080000;
        const uint FOFX_ADDUNDORECORD = 0x20000000;
        const uint SIGDN_FILESYSPATH = 0x80058000;
        const uint SIGDN_DESKTOPABSOLUTEPARSING = 0x80028000;

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = true)]
        static extern int SHCreateItemFromParsingName(string path, IntPtr bindContext, ref Guid iid, out IShellItem item);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetVolumePathNameW(string path, StringBuilder root, int length);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetVolumeNameForVolumeMountPointW(string root, StringBuilder name, int length);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        static extern uint GetDriveTypeW(string root);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetDiskFreeSpaceExW(string root, out ulong available, out ulong total, out ulong free);

        public static string GetVolumeRoot(string path)
        {
            StringBuilder buffer = new StringBuilder(1024);
            return GetVolumePathNameW(path, buffer, buffer.Capacity) ? buffer.ToString() : null;
        }

        public static bool IsFixedDrive(string root) { return GetDriveTypeW(root) == 3; }

        public static string GetVolumeGuid(string root)
        {
            StringBuilder buffer = new StringBuilder(64);
            if (!GetVolumeNameForVolumeMountPointW(root, buffer, buffer.Capacity)) return null;
            string name = buffer.ToString();
            int start = name.IndexOf('{');
            int end = name.IndexOf('}');
            return (start < 0 || end < start) ? null : name.Substring(start, end - start + 1);
        }

        public static long GetVolumeSize(string root)
        {
            ulong available, total, free;
            return GetDiskFreeSpaceExW(root, out available, out total, out free) ? (long)total : -1;
        }

        internal static string GetPath(IShellItem item)
        {
            uint[] forms = new uint[] { SIGDN_FILESYSPATH, SIGDN_DESKTOPABSOLUTEPARSING };
            foreach (uint form in forms)
            {
                IntPtr name;
                if (item.GetDisplayName(form, out name) < 0 || name == IntPtr.Zero) continue;
                try { return Marshal.PtrToStringUni(name); }
                finally { Marshal.FreeCoTaskMem(name); }
            }
            return null;
        }

        static RecycleResult Fail(int hr)
        {
            RecycleResult result = new RecycleResult();
            result.Outcome = "failed";
            result.HResult = hr;
            return result;
        }

        public static RecycleResult Recycle(string path)
        {
            IShellItem item = null;
            IFileOperation operation = null;
            uint cookie = 0;
            bool advised = false;
            try
            {
                Guid iid = typeof(IShellItem).GUID;
                int hr = SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out item);
                if (hr < 0) return Fail(hr);

                Type type = Type.GetTypeFromCLSID(new Guid("3ad05575-8857-4850-9277-11b85bdb8e09"), true);
                operation = (IFileOperation)Activator.CreateInstance(type);

                // FOF_NOCONFIRMATION is left out on purpose: it would accept a permanent deletion.
                hr = operation.SetOperationFlags(FOFX_RECYCLEONDELETE | FOFX_ADDUNDORECORD |
                    FOF_WANTNUKEWARNING | FOF_NOERRORUI | FOF_SILENT);
                if (hr < 0) return Fail(hr);

                RecycleSink sink = new RecycleSink();
                hr = operation.Advise(sink, out cookie);
                if (hr < 0) return Fail(hr);
                advised = true;

                hr = operation.DeleteItem(item, IntPtr.Zero);
                if (hr < 0) return Fail(hr);

                int performed = operation.PerformOperations();
                bool aborted;
                operation.GetAnyOperationsAborted(out aborted);

                RecycleResult result = new RecycleResult();
                result.HResult = sink.Finished ? sink.DeleteResult : performed;
                result.Location = sink.Location;
                if (sink.NotRecyclable) result.Outcome = "not_recyclable";
                else if (sink.Finished && sink.DeleteResult >= 0)
                    result.Outcome = sink.InRecycleBin ? "recycled" : "not_in_bin";
                else result.Outcome = aborted ? "cancelled" : "failed";
                return result;
            }
            finally
            {
                if (operation != null)
                {
                    if (advised) operation.Unadvise(cookie);
                    Marshal.ReleaseComObject(operation);
                }
                if (item != null) Marshal.ReleaseComObject(item);
            }
        }
    }
}
'@

function Get-RowValue($Row, [string]$Name) {
    $property = $Row.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) { return '' }
    return ([string]$property.Value).Trim()
}

function Get-RegistryNumber([string]$Key, [string]$Name) {
    $item = Get-ItemProperty -LiteralPath $Key -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $null }
    $property = $item.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return [long]$property.Value
}

function Test-SameOrInside([string]$Path, [string]$Folder) {
    $folderPath = $Folder.TrimEnd('\')
    return $Path.Equals($folderPath, [StringComparison]::OrdinalIgnoreCase) -or
        $Path.StartsWith($folderPath + '\', [StringComparison]::OrdinalIgnoreCase)
}

# Adds up a folder without following links. Throws if anything is unreadable.
function Get-FolderSize([IO.DirectoryInfo]$Folder) {
    [long]$total = 0
    $pending = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $pending.Push($Folder)
    while ($pending.Count -gt 0) {
        foreach ($entry in $pending.Pop().GetFileSystemInfos()) {
            if ($entry -is [IO.FileInfo]) { $total += $entry.Length }
            elseif (-not ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $pending.Push($entry) }
        }
    }
    return $total
}

function New-TargetResult([string]$Id, [string]$Path) {
    return [pscustomobject]@{
        id = $Id; source = $Path; type = $null; size = $null; mtimeUtc = $null
        status = 'held'; reason = $null; recycledPath = $null
    }
}

# Fills in the result and sets status to "ready" only if every check passes.
function Test-Target($Result, [string]$ExpectedSize, [string]$ExpectedTime) {
    $path = $Result.source
    if ($path -notmatch '^[A-Za-z]:\\') { $Result.reason = 'not_a_local_absolute_path'; return }
    try { $full = [IO.Path]::GetFullPath($path) } catch { $Result.reason = 'invalid_path'; return }
    if ($full.TrimEnd('\') -ne $path.TrimEnd('\')) { $Result.reason = 'path_not_normalized'; return }
    $path = $path.TrimEnd('\')
    if ($path.Length -le 2) { $Result.reason = 'drive_root'; return }
    if ($path -match '\\\$RECYCLE\.BIN(\\|$)') { $Result.reason = 'already_in_recycle_bin'; return }

    $windows = [Environment]::GetFolderPath('Windows')
    if (Test-SameOrInside $path $windows) { $Result.reason = 'protected_location'; return }
    $protected = @(
        $windows
        [Environment]::GetFolderPath('ProgramFiles')
        [Environment]::GetFolderPath('ProgramFilesX86')
        [Environment]::GetFolderPath('UserProfile')
        (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'EverythingFileManager')
    )
    foreach ($folder in $protected) {
        if ($folder -and (Test-SameOrInside $folder $path)) { $Result.reason = 'protected_location'; return }
    }

    if ([IO.File]::Exists($path)) { $info = New-Object IO.FileInfo $path; $Result.type = 'file' }
    elseif ([IO.Directory]::Exists($path)) { $info = New-Object IO.DirectoryInfo $path; $Result.type = 'folder' }
    else { $Result.reason = 'not_found'; return }
    if ($info.Attributes -band [IO.FileAttributes]::ReparsePoint) { $Result.reason = 'link_or_cloud_file'; return }

    try {
        if ($Result.type -eq 'file') { $Result.size = [long]$info.Length }
        else { $Result.size = Get-FolderSize $info }
    } catch { $Result.reason = 'size_unreadable'; return }
    $Result.mtimeUtc = $info.LastWriteTimeUtc.ToString('o')

    if ($ExpectedSize -and $ExpectedSize -ne [string]$Result.size) { $Result.reason = 'size_changed'; return }
    if ($ExpectedTime) {
        $expected = [DateTimeOffset]::MinValue
        $parsed = [DateTimeOffset]::TryParse($ExpectedTime, [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$expected)
        if (-not $parsed) { $Result.reason = 'expected_time_unreadable'; return }
        if ([Math]::Abs(($expected.UtcDateTime - $info.LastWriteTimeUtc).TotalSeconds) -ge 1) {
            $Result.reason = 'time_changed'; return
        }
    }

    $root = [EverythingFileManager.Recycler]::GetVolumeRoot($path)
    if (-not $root) { $Result.reason = 'volume_unknown'; return }
    if (-not [EverythingFileManager.Recycler]::IsFixedDrive($root)) { $Result.reason = 'not_a_fixed_drive'; return }

    $limit = $null
    foreach ($hive in 'HKCU:', 'HKLM:') {
        $policy = "$hive\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer"
        if ((Get-RegistryNumber $policy 'NoRecycleFiles') -eq 1) { $Result.reason = 'recycle_bin_disabled'; return }
        $percent = Get-RegistryNumber $policy 'RecycleBinSize'
        if ($null -ne $percent) {
            $volumeSize = [EverythingFileManager.Recycler]::GetVolumeSize($root)
            if ($volumeSize -lt 0) { $Result.reason = 'recycle_bin_limit_unknown'; return }
            $policyLimit = [long]($volumeSize * $percent / 100)
            if ($null -eq $limit -or $policyLimit -lt $limit) { $limit = $policyLimit }
        }
    }

    $guid = [EverythingFileManager.Recycler]::GetVolumeGuid($root)
    if (-not $guid) { $Result.reason = 'volume_unknown'; return }
    $settings = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\BitBucket\Volume\$guid"
    if ((Get-RegistryNumber $settings 'NukeOnDelete') -eq 1) { $Result.reason = 'recycle_bin_disabled'; return }
    $capacity = Get-RegistryNumber $settings 'MaxCapacity'
    if ($null -eq $capacity) { $Result.reason = 'recycle_bin_limit_unknown'; return }
    $userLimit = $capacity * 1MB
    if ($null -eq $limit -or $userLimit -lt $limit) { $limit = $userLimit }
    if ($Result.size -ge $limit) { $Result.reason = 'exceeds_recycle_bin_limit'; return }

    $Result.status = 'ready'
}

# Appends one line and flushes it to disk before returning.
function Write-OperationLog($Result, [string]$StepId, [string]$Status, [string]$Reason) {
    $after = $null
    if ($Status -ne 'planned') { $after = [ordered]@{ recycledPath = $Result.recycledPath } }
    $entry = [ordered]@{
        id = $Result.id; stepId = $StepId; phase = 'recycle'
        timeUtc = [DateTime]::UtcNow.ToString('o'); action = 'recycle'
        source = $Result.source; destination = $Result.recycledPath; backup = $null
        before = [ordered]@{ type = $Result.type; size = $Result.size; mtimeUtc = $Result.mtimeUtc }
        after = $after; status = $Status; reason = $(if ($Reason) { $Reason } else { $null })
    }
    $line = ($entry | ConvertTo-Json -Compress -Depth 5) + [Environment]::NewLine
    $bytes = (New-Object Text.UTF8Encoding $false).GetBytes($line)
    $stream = New-Object IO.FileStream $OperationLog, ([IO.FileMode]::Append), ([IO.FileAccess]::Write), ([IO.FileShare]::Read)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
}

function Invoke-Recycle($Result) {
    $stepId = [guid]::NewGuid().ToString()
    Write-OperationLog $Result $stepId 'planned' ''
    $native = $null
    try {
        $native = [EverythingFileManager.Recycler]::Recycle($Result.source)
        $outcome = $native.Outcome
        $Result.recycledPath = $native.Location
    } catch { $outcome = 'failed' }

    $present = [IO.File]::Exists($Result.source) -or [IO.Directory]::Exists($Result.source)
    if ($outcome -eq 'recycled' -and -not $present) { $Result.status = 'recycled' }
    elseif (-not $present) { $Result.status = 'unverified'; $Result.reason = 'not_confirmed_in_recycle_bin' }
    elseif ($outcome -eq 'not_recyclable') { $Result.status = 'held'; $Result.reason = 'shell_cannot_recycle' }
    else {
        $Result.status = 'failed'
        $Result.reason = $outcome
        if ($null -ne $native) { $Result.reason = '{0}:0x{1:X8}' -f $outcome, $native.HResult }
    }

    $logStatus = switch ($Result.status) { 'recycled' { 'completed' } 'unverified' { 'partial' } default { 'failed' } }
    Write-OperationLog $Result $stepId $logStatus $Result.reason
}

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'This script runs on Windows only.' }
if (-not $CheckOnly) {
    if (-not $OperationLog) { throw 'OperationLog is required unless CheckOnly is used.' }
    $OperationLog = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OperationLog)
    if (-not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($OperationLog))) { throw 'The OperationLog folder does not exist.' }
    # Without a desktop nobody can answer a permanent-deletion warning.
    if (-not [Environment]::UserInteractive) { throw 'An interactive Windows session is required.' }
    if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne [Threading.ApartmentState]::STA) {
        throw 'An STA thread is required. Start PowerShell with -STA.'
    }
}
if ($ReportPath) {
    $ReportPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
    if ([IO.File]::Exists($ReportPath)) { throw 'ReportPath already exists.' }
}

$targets = @()
$ignored = 0
if ($PSCmdlet.ParameterSetName -eq 'List') {
    if ($ListSha256 -and (Get-FileHash -LiteralPath $ListPath -Algorithm SHA256).Hash -ne $ListSha256) {
        throw 'The list has changed since it was approved.'
    }
    foreach ($row in @(Import-Csv -LiteralPath $ListPath -Encoding UTF8)) {
        $phase = Get-RowValue $row 'phase'
        if ($phase -and $phase -ne 'recycle') { $ignored++; continue }
        $id = Get-RowValue $row 'id'
        if (-not $id) { $id = [guid]::NewGuid().ToString() }
        $targets += [pscustomobject]@{
            result = New-TargetResult $id (Get-RowValue $row 'source')
            size = Get-RowValue $row 'size'; time = Get-RowValue $row 'mtimeUtc'
        }
    }
} else {
    foreach ($path in $LiteralPath) {
        $targets += [pscustomobject]@{ result = New-TargetResult ([guid]::NewGuid().ToString()) $path; size = ''; time = '' }
    }
}
if ($targets.Count -eq 0) { throw 'There is nothing to process.' }

if (-not ('EverythingFileManager.Recycler' -as [type])) { Add-Type -TypeDefinition $source }

$stopped = $false
foreach ($target in $targets) {
    $result = $target.result
    if ($stopped) { $result.reason = 'run_stopped'; continue }
    Test-Target $result $target.size $target.time
    if ($CheckOnly -or $result.status -ne 'ready') { continue }
    Invoke-Recycle $result
    if ($result.status -eq 'unverified') { $stopped = $true }
}

$results = @($targets | ForEach-Object { $_.result })
if ($ReportPath) {
    # Windows PowerShell adds a type header unless told not to; PowerShell 7 warns about the switch.
    $csvOptions = @{}
    if ($PSVersionTable.PSVersion.Major -lt 6) { $csvOptions.NoTypeInformation = $true }
    $csv = ($results | Select-Object id, @{ n = 'phase'; e = { 'recycle' } }, source,
        @{ n = 'destination'; e = { $_.recycledPath } }, size, mtimeUtc, status, reason |
        ConvertTo-Csv @csvOptions) -join [Environment]::NewLine
    [IO.File]::WriteAllText($ReportPath, $csv, (New-Object Text.UTF8Encoding $true))
}

# Keep the output short: totals, plus at most 20 items that need attention.
$summary = [ordered]@{ total = $results.Count; ignoredRows = $ignored }
foreach ($status in 'ready', 'recycled', 'held', 'failed', 'unverified') {
    $group = @($results | Where-Object { $_.status -eq $status })
    [long]$bytes = 0
    foreach ($entry in $group) { if ($null -ne $entry.size) { $bytes += $entry.size } }
    if ($group.Count -gt 0) { $summary[$status] = [ordered]@{ count = $group.Count; bytes = $bytes } }
}
$attention = @($results | Where-Object { 'held', 'failed', 'unverified' -contains $_.status })
$summary.attention = @($attention | Select-Object -First 20 source, size, status, reason)
$summary.attentionOmitted = [Math]::Max(0, $attention.Count - 20)
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { Write-Verbose 'Console encoding was left unchanged.' }
$summary | ConvertTo-Json -Depth 5

if (@($results | Where-Object { 'failed', 'unverified' -contains $_.status }).Count -gt 0) { exit 1 }
if ($attention.Count -gt 0) { exit 2 }
exit 0
