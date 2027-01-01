# 起動したものをまとめて止めるための Windows のジョブ。check.ps1 と check-cleanup.ps1 が読み込んで使う。
# ジョブを閉じると(持ち主がどう終わっても OS が閉じる)、中のプロセスとその子がすべて止まる。
if (-not ('CheckJob' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
public sealed class CheckJob : IDisposable {
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateJobObject(IntPtr security, string name);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Extended info, int size);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktop(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attribute, IntPtr value, IntPtr size, IntPtr previous, IntPtr returned);
  [DllImport("kernel32.dll")] static extern void DeleteProcThreadAttributeList(IntPtr list);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcess(string file, string command, IntPtr process, IntPtr thread, bool inherit, uint flags, IntPtr environment, string directory, ref Startup startup, out Created created);
  [StructLayout(LayoutKind.Sequential)] struct Basic { public long ProcessTime, JobTime; public uint Flags; public UIntPtr MinSet, MaxSet; public uint ActiveProcesses; public UIntPtr Affinity; public uint Priority, Scheduling; }
  [StructLayout(LayoutKind.Sequential)] struct Extended { public Basic Basic; public ulong Io1, Io2, Io3, Io4, Io5, Io6; public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup { public int Size; public string Reserved, Desktop, Title; public int X, Y, Width, Height, Columns, Rows, Fill, Flags; public short Show, Reserved2; public IntPtr Reserved3, Input, Output, Error, Attributes; }
  [StructLayout(LayoutKind.Sequential)] struct Created { public IntPtr Process, Thread; public int ProcessId, ThreadId; }

  IntPtr job, desktop;
  public CheckJob(string desktopName) {
    if (!string.IsNullOrEmpty(desktopName)) desktop = CreateDesktop(desktopName, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero); // GENERIC_ALL。同じ名前があれば、それを開く
    if (!string.IsNullOrEmpty(desktopName) && desktop == IntPtr.Zero) throw new Win32Exception();
    job = CreateJobObject(IntPtr.Zero, null);
    if (job == IntPtr.Zero) throw new Win32Exception();
    Extended limit = new Extended();
    limit.Basic.Flags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if (!SetInformationJobObject(job, 9, ref limit, Marshal.SizeOf(limit))) throw new Win32Exception(); // 9 = JobObjectExtendedLimitInformation
  }

  // 作る瞬間からジョブに入れて起動する。起動してから入れると、その間に見守る側が消えたときに残る
  public Process Start(string command, string desktopName, string outputPath, string errorPath) {
    IntPtr size = IntPtr.Zero;
    InitializeProcThreadAttributeList(IntPtr.Zero, 2, 0, ref size);
    IntPtr list = Marshal.AllocHGlobal(size), values = Marshal.AllocHGlobal(IntPtr.Size * 3);
    try {
      using (FileStream output = Open(outputPath), error = Open(errorPath)) {
        Startup startup = new Startup();
        startup.Size = Marshal.SizeOf(startup);
        startup.Desktop = string.IsNullOrEmpty(desktopName) ? null : desktopName; // 空なら、起動した側と同じデスクトップ
        startup.Flags = 0x100; // STARTF_USESTDHANDLES
        startup.Output = output.SafeFileHandle.DangerousGetHandle();
        startup.Error = error.SafeFileHandle.DangerousGetHandle();
        startup.Attributes = list;
        Marshal.WriteIntPtr(values, 0, job);
        Marshal.WriteIntPtr(values, IntPtr.Size, startup.Output);
        Marshal.WriteIntPtr(values, IntPtr.Size * 2, startup.Error);
        if (!InitializeProcThreadAttributeList(list, 2, 0, ref size)) throw new Win32Exception();
        try {
          Set(list, 0x2000D, values, 1); // PROC_THREAD_ATTRIBUTE_JOB_LIST
          Set(list, 0x20002, IntPtr.Add(values, IntPtr.Size), 2); // PROC_THREAD_ATTRIBUTE_HANDLE_LIST。受け継がせるのは記録のファイルだけ
          Created created;
          if (!CreateProcess(null, command, IntPtr.Zero, IntPtr.Zero, true, 0x08080000, IntPtr.Zero, null, ref startup, out created)) throw new Win32Exception(); // CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT
          try {
            Process process = Process.GetProcessById(created.ProcessId);
            IntPtr keep = process.Handle; // 開いておくと、終わった後に終了コードを読める
            return process;
          } finally { CloseHandle(created.Thread); CloseHandle(created.Process); }
        } finally { DeleteProcThreadAttributeList(list); }
      }
    } finally { Marshal.FreeHGlobal(list); Marshal.FreeHGlobal(values); }
  }
  static FileStream Open(string path) { return new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.ReadWrite | FileShare.Inheritable); }
  static void Set(IntPtr list, int attribute, IntPtr value, int count) {
    if (!UpdateProcThreadAttribute(list, 0, (IntPtr)attribute, value, (IntPtr)(IntPtr.Size * count), IntPtr.Zero, IntPtr.Zero)) throw new Win32Exception();
  }

  public void Dispose() {
    if (job != IntPtr.Zero) { CloseHandle(job); job = IntPtr.Zero; }
    if (desktop != IntPtr.Zero) { CloseDesktop(desktop); desktop = IntPtr.Zero; }
  }
}
'@
}
