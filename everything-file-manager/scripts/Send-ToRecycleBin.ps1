#Requires -Version 5.1
<#
.SYNOPSIS
Sends approved files or folders to the Windows Recycle Bin, or leaves them where they are.

.DESCRIPTION
Tested on Windows 10 with Windows PowerShell 5.1: recycling and restoring files,
folders and synced OneDrive files; holding items over the Recycle Bin limit and
changed, unapproved, locked and online-only files. Recycling and the checks in
tests/everything-file-manager/Test-Recycle.ps1 also passed there in PowerShell 7,
except for a kept copy that is a link. That, synced folders and Windows 11 have
not been tested yet.

There are two modes. -CheckOnly inspects paths and changes nothing. -ListPath
recycles the approved rows of a list, one item at a time. An item is recycled
only when every check passes, and it counts as recycled only when the Shell
returns its new location in the Recycle Bin. There is no fallback to permanent
deletion.

Status values:
  ready       passed the checks; the Shell can still refuse it later
  recycled    confirmed in the Recycle Bin; the reason restore_info_incomplete means
              it is there, but could not be identified well enough to restore it later
  held        not touched
  failed      still in place
  unverified  gone, but not confirmed in the Recycle Bin; the run stops

Exit codes: 0 all ready or recycled, 1 error or failed/unverified items,
2 some items held.

.PARAMETER LiteralPath
Paths to inspect. Only valid with -CheckOnly.

.PARAMETER ListPath
UTF-8 CSV of approved items. Only rows with phase "recycle" and status
"approved" are processed. These need id, source, size, mtimeUtc and fileId, as
written by -CheckOnly -ReportPath, and a reasonType:
  delete             the user asked for or agreed to this removal
  duplicate          needs keepPath and sha256; both files must still have that hash
  empty_folder       the folder must have nothing in it, hidden items included
  cross_volume_move  the source of a verified copy; needs keepPath, and sha256 for a
                     file. A folder must match keepPath in item count and total size
The run stops before touching anything if a reasonType or a value it needs is missing.

.PARAMETER ListSha256
SHA-256 of the approved list. The run stops if the list has changed.

.PARAMETER OperationLog
operations.jsonl to append to. Its folder is protected from the run.

.PARAMETER ReportPath
Optional CSV with one row per item. An existing file is never overwritten.

.EXAMPLE
& .\Send-ToRecycleBin.ps1 -CheckOnly -LiteralPath 'D:\a.txt','D:\b.txt' -ReportPath $plan

.EXAMPLE
& .\Send-ToRecycleBin.ps1 -ListPath $approved -ListSha256 $hash -OperationLog $log
#>
[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(ParameterSetName = 'Check')]
    [switch]$CheckOnly,

    [Parameter(Mandatory = $true, ParameterSetName = 'Check')]
    [string[]]$LiteralPath,

    [Parameter(ParameterSetName = 'Run')]
    [string]$ListPath,

    [Parameter(ParameterSetName = 'Run')]
    [string]$ListSha256,

    [Parameter(ParameterSetName = 'Run')]
    [string]$OperationLog,

    [string]$ReportPath
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$source = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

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

        [StructLayout(LayoutKind.Sequential)]
        struct FileIdInfo
        {
            public ulong Volume;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)]
            public byte[] Id;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern SafeFileHandle CreateFileW(string path, uint access, uint share, IntPtr security, uint creation, uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetFileInformationByHandleEx(SafeFileHandle file, int infoClass, out FileIdInfo info, uint size);

        // Opens the item itself, not a link target, and does not read its data.
        static SafeFileHandle OpenForAttributes(string path)
        {
            const uint FILE_READ_ATTRIBUTES = 0x80;
            const uint SHARE_ALL = 7;
            const uint OPEN_EXISTING = 3;
            const uint BACKUP_SEMANTICS_AND_REPARSE_POINT = 0x02200000;
            return CreateFileW(path, FILE_READ_ATTRIBUTES, SHARE_ALL, IntPtr.Zero,
                OPEN_EXISTING, BACKUP_SEMANTICS_AND_REPARSE_POINT, IntPtr.Zero);
        }

        // Volume serial number and 128-bit file ID, or null.
        public static string GetFileId(string path)
        {
            const int FILE_ID_INFO_CLASS = 18;
            using (SafeFileHandle handle = OpenForAttributes(path))
            {
                if (handle.IsInvalid) return null;
                FileIdInfo info;
                if (!GetFileInformationByHandleEx(handle, FILE_ID_INFO_CLASS, out info, (uint)Marshal.SizeOf(typeof(FileIdInfo)))) return null;
                return info.Volume.ToString("x16") + ":" + BitConverter.ToString(info.Id).Replace("-", "").ToLowerInvariant();
            }
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, StringBuilder path, uint length, uint flags);

        // Where the item really is, with junctions, links and substituted drives in
        // its parent folders resolved, or null. The item itself is not followed.
        public static string GetRealPath(string path)
        {
            using (SafeFileHandle handle = OpenForAttributes(path))
            {
                if (handle.IsInvalid) return null;
                StringBuilder buffer = new StringBuilder(32768);
                uint length = GetFinalPathNameByHandleW(handle, buffer, (uint)buffer.Capacity, 0);
                if (length == 0 || length >= buffer.Capacity) return null;
                string real = buffer.ToString();
                if (real.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase)) return @"\\" + real.Substring(8);
                return real.StartsWith(@"\\?\", StringComparison.Ordinal) ? real.Substring(4) : real;
            }
        }

        [StructLayout(LayoutKind.Sequential)]
        struct AttributeTagInfo
        {
            public uint Attributes;
            public uint ReparseTag;
        }

        [DllImport("kernel32.dll", EntryPoint = "GetFileInformationByHandleEx", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetAttributeTagInfo(SafeFileHandle file, int infoClass, out AttributeTagInfo info, uint size);

        // The reparse tag, 0 if there is none, or -1 if it cannot be read.
        public static long GetReparseTag(string path)
        {
            const int FILE_ATTRIBUTE_TAG_INFO_CLASS = 9;
            using (SafeFileHandle handle = OpenForAttributes(path))
            {
                if (handle.IsInvalid) return -1;
                AttributeTagInfo info;
                if (!GetAttributeTagInfo(handle, FILE_ATTRIBUTE_TAG_INFO_CLASS, out info, (uint)Marshal.SizeOf(typeof(AttributeTagInfo)))) return -1;
                return info.ReparseTag;
            }
        }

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

# True for items whose data is not on this PC. Reading them would download them, and
# deleting them may leave a copy only in the cloud service's own recycle bin.
function Test-OnlineOnly([IO.FileSystemInfo]$Item) {
    return ([int]$Item.Attributes -band 0x441000) -ne 0
}

# "none", "cloud" (kept in sync by OneDrive or a similar service), or "link" for
# symbolic links, junctions and anything else that is not recognized.
function Get-ReparseKind([IO.FileSystemInfo]$Item) {
    if (-not ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return 'none' }
    $tag = [EverythingFileManager.Recycler]::GetReparseTag($Item.FullName)
    # IO_REPARSE_TAG_CLOUD and CLOUD_1 to CLOUD_F differ only in the 0xF000 digit.
    if ($tag -ge 0 -and ($tag -band 0xFFFF0FFFL) -eq 0x9000001AL) { return 'cloud' }
    return 'link'
}

# Says why a path is not the item's real location, or returns ''. A link in a parent
# folder could lead into a protected folder, or make one file look like two.
function Get-PathProblem([string]$Path) {
    $real = [EverythingFileManager.Recycler]::GetRealPath($Path)
    if (-not $real) { return 'real_path_unreadable' }
    if (-not $real.Equals($Path, [StringComparison]::OrdinalIgnoreCase)) { return "not_the_real_path:$real" }
    return ''
}

# Size, latest write time and number of items inside, for a file or a whole folder.
# Links are counted but not followed; synced folders are followed. Throws if anything is unreadable or online-only.
function Get-ItemState([IO.FileSystemInfo]$Item) {
    $Item.Refresh()
    [long]$size = 0
    $count = 0
    $latest = $Item.LastWriteTimeUtc
    if ($Item -is [IO.FileInfo]) { $size = $Item.Length }
    else {
        $pending = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
        $pending.Push($Item)
        while ($pending.Count -gt 0) {
            foreach ($entry in $pending.Pop().GetFileSystemInfos()) {
                $count++
                if ($entry.LastWriteTimeUtc -gt $latest) { $latest = $entry.LastWriteTimeUtc }
                if ((Get-ReparseKind $entry) -eq 'link') { continue }
                if (Test-OnlineOnly $entry) { throw 'contains_online_only_items' }
                if ($entry -is [IO.FileInfo]) { $size += $entry.Length } else { $pending.Push($entry) }
            }
        }
    }
    return [pscustomobject]@{ size = $size; mtimeUtc = $latest.ToString('o'); count = $count }
}

# WholeTree folders are protected with everything inside them. FolderOnly
# folders are protected themselves, but their contents may be recycled.
# In both cases a parent of a protected folder is refused as well.
function Test-Protected([string]$Path, [string[]]$WholeTree, [string[]]$FolderOnly) {
    foreach ($folder in $WholeTree) {
        if ($folder -and ((Test-SameOrInside $Path $folder) -or (Test-SameOrInside $folder $Path))) { return $true }
    }
    foreach ($folder in $FolderOnly) {
        if ($folder -and (Test-SameOrInside $folder $Path)) { return $true }
    }
    return $false
}

# Checks that apply to a kept file and a kept folder alike.
function Test-KeptItem([IO.FileSystemInfo]$Keep, [string]$KeepPath, [string]$FileId) {
    if ($Keep.FullName -ne $KeepPath) { return 'kept_copy_path_not_normalized' }
    if (-not $Keep.Exists) { return 'kept_copy_missing' }
    # A link has its own file ID but the target's content, so it would pass as a copy.
    if ((Get-ReparseKind $Keep) -eq 'link') { return 'kept_copy_is_link' }
    $problem = Get-PathProblem $KeepPath
    if ($problem) { return "kept_copy_$problem" }
    if (Test-OnlineOnly $Keep) { return 'kept_copy_online_only' }
    $keepId = [EverythingFileManager.Recycler]::GetFileId($KeepPath)
    if (-not $keepId) { return 'kept_copy_id_unreadable' }
    if ($keepId -eq $FileId) { return 'same_file_as_kept_copy' }
    return ''
}

# A folder has no single hash. The caller verifies the files inside; this catches a
# copy that is missing, incomplete or changed since then.
function Test-KeptFolder([string]$KeepPath, [string]$FileId, $State) {
    $keep = New-Object IO.DirectoryInfo $KeepPath
    $problem = Test-KeptItem $keep $KeepPath $FileId
    if ($problem) { return $problem }
    try { $keepState = Get-ItemState $keep } catch { return 'kept_copy_unreadable' }
    if ($keepState.count -ne $State.count -or $keepState.size -ne $State.size) { return 'kept_copy_differs' }
    return ''
}

# Confirms that the kept copy is a different file and that both have the approved hash.
function Test-KeptCopy([string]$Path, [string]$KeepPath, [string]$Sha256, [string]$FileId) {
    if (-not $Sha256) { return 'hash_missing' }
    if (-not [IO.File]::Exists($Path)) { return 'hash_needs_a_file' }
    if ($KeepPath) {
        $problem = Test-KeptItem (New-Object IO.FileInfo $KeepPath) $KeepPath $FileId
        if ($problem) { return $problem }
    }
    try {
        if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Sha256) { return 'content_changed' }
        if ($KeepPath -and (Get-FileHash -LiteralPath $KeepPath -Algorithm SHA256).Hash -ne $Sha256) { return 'kept_copy_differs' }
    } catch { return 'hash_unreadable' }
    return ''
}

function New-TargetResult([string]$Id, [string]$Path) {
    return [pscustomobject]@{
        id = $Id; reasonType = $null; source = $Path; type = $null; size = $null; mtimeUtc = $null
        fileId = $null; keepPath = $null; sha256 = $null
        status = 'held'; reason = $null; recycledPath = $null
    }
}

# Fills in the result and sets status to "ready" only if every check passes.
# $Approved is the approved row, or $null when only checking.
function Test-Target($Result, $Approved) {
    $path = $Result.source
    if ($path -notmatch '^[A-Za-z]:\\') { $Result.reason = 'not_a_local_absolute_path'; return }
    try { $full = [IO.Path]::GetFullPath($path) } catch { $Result.reason = 'invalid_path'; return }
    if ($full.TrimEnd('\') -ne $path.TrimEnd('\')) { $Result.reason = 'path_not_normalized'; return }
    $path = $path.TrimEnd('\')
    if ($path.Length -le 2) { $Result.reason = 'drive_root'; return }
    if ($path -match '\\\$RECYCLE\.BIN(\\|$)') { $Result.reason = 'already_in_recycle_bin'; return }

    if (Test-Protected $path $protectedTrees $protectedFolders) { $Result.reason = 'protected_location'; return }

    if ([IO.File]::Exists($path)) { $info = New-Object IO.FileInfo $path; $Result.type = 'file' }
    elseif ([IO.Directory]::Exists($path)) { $info = New-Object IO.DirectoryInfo $path; $Result.type = 'folder' }
    else { $Result.reason = 'not_found'; return }
    if ((Get-ReparseKind $info) -eq 'link') { $Result.reason = 'link'; return }
    $problem = Get-PathProblem $path
    if ($problem) { $Result.reason = $problem; return }
    if (Test-OnlineOnly $info) { $Result.reason = 'online_only'; return }

    try { $state = Get-ItemState $info } catch {
        $Result.reason = 'state_unreadable'
        if ($_.Exception.Message -eq 'contains_online_only_items') { $Result.reason = 'contains_online_only_items' }
        return
    }
    $Result.size = $state.size
    $Result.mtimeUtc = $state.mtimeUtc
    $Result.fileId = [EverythingFileManager.Recycler]::GetFileId($path)
    if (-not $Result.fileId) { $Result.reason = 'file_id_unreadable'; return }

    if ($null -ne $Approved) {
        foreach ($name in 'size', 'mtimeUtc', 'fileId') {
            $expected = Get-RowValue $Approved $name
            if (-not $expected) { $Result.reason = "approved_${name}_missing"; return }
            if ($expected -ne [string]$Result.$name) { $Result.reason = "${name}_changed"; return }
        }
        if ($Result.reasonType -eq 'empty_folder') {
            if ($Result.type -ne 'folder') { $Result.reason = 'not_a_folder'; return }
            if ($state.count -ne 0) { $Result.reason = 'folder_not_empty'; return }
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

    # Hashing can take a while, so it comes last and the item is compared once more.
    if ($Result.reasonType -eq 'cross_volume_move' -and $Result.type -eq 'folder') {
        $problem = Test-KeptFolder $Result.keepPath $Result.fileId $state
        if ($problem) { $Result.reason = $problem; return }
    }
    elseif ($Result.keepPath -or $Result.sha256) {
        $problem = Test-KeptCopy $path $Result.keepPath $Result.sha256 $Result.fileId
        if ($problem) { $Result.reason = $problem; return }
        try { $state = Get-ItemState $info } catch { $Result.reason = 'state_unreadable'; return }
        if ($state.size -ne $Result.size -or $state.mtimeUtc -ne $Result.mtimeUtc) { $Result.reason = 'changed_during_check'; return }
    }

    $Result.status = 'ready'
}

# Appends one line and flushes it to disk before returning.
function Write-OperationLog($Result, [string]$StepId, [string]$Status, [string]$Reason, $RecycledId) {
    $after = $null
    if ($Status -ne 'planned') { $after = [ordered]@{ recycledPath = $Result.recycledPath; fileId = $RecycledId } }
    $entry = [ordered]@{
        id = $Result.id; stepId = $StepId; phase = 'recycle'
        timeUtc = [DateTime]::UtcNow.ToString('o'); action = 'recycle'; reasonType = $Result.reasonType
        source = $Result.source; destination = $Result.recycledPath; backup = $null
        before = [ordered]@{
            type = $Result.type; size = $Result.size; mtimeUtc = $Result.mtimeUtc
            fileId = $Result.fileId; sha256 = $Result.sha256; keepPath = $Result.keepPath
        }
        after = $after; status = $Status; reason = $(if ($Reason) { $Reason } else { $null })
    }
    $line = ($entry | ConvertTo-Json -Compress -Depth 5) + [Environment]::NewLine
    $bytes = (New-Object Text.UTF8Encoding $false).GetBytes($line)
    $stream = New-Object IO.FileStream $OperationLog, ([IO.FileMode]::Append), ([IO.FileAccess]::Write), ([IO.FileShare]::Read)
    try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
}

function Invoke-Recycle($Result) {
    $stepId = [guid]::NewGuid().ToString()
    Write-OperationLog $Result $stepId 'planned' '' $null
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
        if ($null -ne $native) {
            $code = '0x{0:X8}' -f $native.HResult
            # COPYENGINE_E_SHARING_VIOLATION_SRC and ERROR_SHARING_VIOLATION
            if ('0x80270027', '0x80070020' -contains $code) { $outcome = 'in_use' }
            $Result.reason = "${outcome}:$code"
        }
    }

    $logStatus = switch ($Result.status) { 'recycled' { 'completed' } 'unverified' { 'partial' } default { 'failed' } }
    $recycledId = $null
    if ($Result.recycledPath) {
        try { $recycledId = [EverythingFileManager.Recycler]::GetFileId($Result.recycledPath) } catch { $recycledId = $null }
    }
    # Undo needs both the new path and the ID. Without them the item can only be
    # restored by hand from the Recycle Bin window.
    if ($Result.status -eq 'recycled' -and -not $recycledId) { $Result.reason = 'restore_info_incomplete' }
    Write-OperationLog $Result $stepId $logStatus $Result.reason $recycledId
}

# Checked here rather than with Mandatory, which would stop and wait for input.
if ($PSCmdlet.ParameterSetName -eq 'Check' -and -not $CheckOnly) { throw 'LiteralPath works only with CheckOnly. To recycle, pass an approved list.' }
if (-not $CheckOnly -and (-not $ListPath -or -not $ListSha256 -or -not $OperationLog)) {
    throw 'ListPath, ListSha256 and OperationLog are all required.'
}

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'This script runs on Windows only.' }
if (-not $CheckOnly) {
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

$skillData = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'EverythingFileManager'
$protectedTrees = @(
    [Environment]::GetFolderPath('Windows')
    [Environment]::GetFolderPath('ProgramFiles')
    [Environment]::GetFolderPath('ProgramFilesX86')
    $env:ProgramW6432
    [Environment]::GetFolderPath('CommonApplicationData')
)
$protectedFolders = @(
    [Environment]::GetFolderPath('UserProfile')
    (Join-Path $skillData 'Recovery')
    (Join-Path $skillData 'Plans')
)

$targets = @()
$ignored = 0
if ($CheckOnly) {
    foreach ($path in $LiteralPath) {
        $targets += [pscustomobject]@{ result = New-TargetResult ([guid]::NewGuid().ToString()) $path; approved = $null }
    }
} else {
    $ListPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ListPath)
    # The current operation's records and the list itself must survive the run.
    $protectedTrees += [IO.Path]::GetDirectoryName($OperationLog)
    $protectedFolders += $ListPath
    # Read once, so that the rows used below are the ones that were hashed.
    $listBytes = [IO.File]::ReadAllBytes($ListPath)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $listHash = [BitConverter]::ToString($sha.ComputeHash($listBytes)).Replace('-', '') } finally { $sha.Dispose() }
    if ($listHash -ne $ListSha256) { throw 'The list has changed since it was approved.' }
    $reader = New-Object IO.StreamReader (New-Object IO.MemoryStream (, $listBytes)), ([Text.Encoding]::UTF8)
    try { $listText = $reader.ReadToEnd() } finally { $reader.Dispose() }
    $ids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $sources = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($row in @($listText | ConvertFrom-Csv)) {
        if ((Get-RowValue $row 'phase') -ne 'recycle' -or (Get-RowValue $row 'status') -ne 'approved') { $ignored++; continue }
        $id = Get-RowValue $row 'id'
        $path = Get-RowValue $row 'source'
        if (-not $id -or -not $path) { throw 'Every approved row needs an id and a source.' }
        if (-not $ids.Add($id) -or -not $sources.Add($path.TrimEnd('\'))) { throw "Duplicate id or source in the list: $id" }
        $result = New-TargetResult $id $path
        $keep = Get-RowValue $row 'keepPath'
        $hash = Get-RowValue $row 'sha256'
        if ($keep) { $result.keepPath = $keep.TrimEnd('\') }
        if ($hash) { $result.sha256 = $hash }
        $result.reasonType = Get-RowValue $row 'reasonType'
        if ('delete', 'duplicate', 'empty_folder', 'cross_volume_move' -cnotcontains $result.reasonType) {
            throw "Missing or unknown reasonType in the list: $id"
        }
        if ($result.reasonType -eq 'duplicate' -and (-not $keep -or -not $hash)) { throw "A duplicate needs keepPath and sha256: $id" }
        if ($result.reasonType -eq 'cross_volume_move' -and -not $keep) { throw "A moved item needs keepPath: $id" }
        $targets += [pscustomobject]@{ result = $result; approved = $row }
    }
    # A copy that is meant to stay must not be removed by the same list.
    foreach ($target in $targets) {
        $keep = $target.result.keepPath
        if (-not $keep) { continue }
        foreach ($path in $sources) {
            if (Test-SameOrInside $keep $path) { throw "The kept copy is also listed for removal: $keep" }
        }
    }
}
if ($targets.Count -eq 0) { throw 'There is nothing to process.' }

if (-not ('EverythingFileManager.Recycler' -as [type])) { Add-Type -TypeDefinition $source }

# A protected folder may itself be reached through a link, so its real path counts too.
$protectedTrees += @($protectedTrees | Where-Object { $_ } | ForEach-Object { [EverythingFileManager.Recycler]::GetRealPath($_) })
$protectedFolders += @($protectedFolders | Where-Object { $_ } | ForEach-Object { [EverythingFileManager.Recycler]::GetRealPath($_) })

$stopped = $false
foreach ($target in $targets) {
    $result = $target.result
    if ($stopped) { $result.reason = 'run_stopped'; continue }
    Test-Target $result $target.approved
    if ($CheckOnly -or $result.status -ne 'ready') { continue }
    Invoke-Recycle $result
    if ($result.status -eq 'unverified') { $stopped = $true }
}

$results = @($targets | ForEach-Object { $_.result })
if ($ReportPath) {
    # Windows PowerShell adds a type header unless told not to; PowerShell 7 warns about the switch.
    $csvOptions = @{}
    if ($PSVersionTable.PSVersion.Major -lt 6) { $csvOptions.NoTypeInformation = $true }
    $csv = ($results | Select-Object id, @{ n = 'phase'; e = { 'recycle' } }, reasonType, source,
        @{ n = 'destination'; e = { $_.recycledPath } }, size, mtimeUtc, fileId, keepPath, sha256, status, reason |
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
$unrestorable = @($results | Where-Object { $_.reason -eq 'restore_info_incomplete' })
if ($unrestorable.Count -gt 0) { $summary.restoreUnverified = $unrestorable.Count }
$notable = @($attention + $unrestorable)
$summary.attention = @($notable | Select-Object -First 20 source, size, status, reason)
$summary.attentionOmitted = [Math]::Max(0, $notable.Count - 20)
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { Write-Verbose 'Console encoding was left unchanged.' }
$summary | ConvertTo-Json -Depth 5

if (@($results | Where-Object { 'failed', 'unverified' -contains $_.status }).Count -gt 0) { exit 1 }
if ($attention.Count -gt 0) { exit 2 }
exit 0
