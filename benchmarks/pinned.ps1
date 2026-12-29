# Runs a command, and everything it starts, on this PC's fastest cores only:
#   powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 <program> [arguments]
#
# On a CPU with performance and efficiency cores, Windows moves a process that has been
# busy for a second or two to an efficiency core, where a benchmark takes about twice as
# long. This puts the command in a job that allows one thread of each performance core (of
# every core, where they are all alike), so nothing inside can leave them, then reads the
# limit back. It stops rather than run unpinned.
#
# Sets CELER_PINNED to the mask. Record it with the results. The name is historical; the
# libraries' benchmarks read it.
$ErrorActionPreference = 'Stop'
if ($args.Count -eq 0) { [Console]::Error.WriteLine('usage: pinned.ps1 <program> [arguments]'); exit 2 }

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class CorePin {
	[DllImport("kernel32", SetLastError = true)] static extern bool GetLogicalProcessorInformationEx(int relation, IntPtr buffer, ref int length);
	[DllImport("kernel32", SetLastError = true)] static extern IntPtr CreateJobObject(IntPtr attributes, IntPtr name);
	[DllImport("kernel32", SetLastError = true)] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Limits limits, int length);
	[DllImport("kernel32", SetLastError = true)] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
	[DllImport("kernel32")] static extern IntPtr GetCurrentProcess();
	[DllImport("kernel32", SetLastError = true)] static extern bool SetProcessAffinityMask(IntPtr process, UIntPtr mask);
	[DllImport("kernel32", SetLastError = true)] static extern bool GetProcessAffinityMask(IntPtr process, out UIntPtr mask, out UIntPtr system);

	[StructLayout(LayoutKind.Sequential)] struct Limits {
		public long ProcessTime, JobTime;
		public uint Flags;
		public UIntPtr MinimumWorkingSet, MaximumWorkingSet;
		public uint ActiveProcesses;
		public UIntPtr Affinity;
		public uint Priority, Scheduling;
	}

	// The lowest thread of each core in the highest efficiency class.
	static ulong FastCores() {
		int length = 0;
		GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref length);
		IntPtr buffer = Marshal.AllocHGlobal(length);
		try {
			if (!GetLogicalProcessorInformationEx(0, buffer, ref length)) throw new Win32Exception();
			ulong mask = 0;
			int best = -1;
			for (int at = 0; at < length; at += Marshal.ReadInt32(buffer, at + 4)) {
				int speed = Marshal.ReadByte(buffer, at + 9);
				if (Marshal.ReadInt16(buffer, at + 32 + IntPtr.Size) != 0) continue; // another processor group
				ulong core = IntPtr.Size == 8 ? (ulong)Marshal.ReadInt64(buffer, at + 32) : (uint)Marshal.ReadInt32(buffer, at + 32);
				if (speed > best) { best = speed; mask = 0; }
				if (speed == best) mask |= core & (~core + 1);
			}
			return mask;
		} finally { Marshal.FreeHGlobal(buffer); }
	}

	public static string Apply() {
		ulong mask = FastCores();
		UIntPtr before, system, after;
		if (!GetProcessAffinityMask(GetCurrentProcess(), out before, out system)) throw new Win32Exception();
		mask &= system.ToUInt64();
		if (mask == 0) throw new InvalidOperationException("no cores to pin to");
		// Children inherit this mask, but may widen it.
		if (!SetProcessAffinityMask(GetCurrentProcess(), new UIntPtr(mask))) throw new Win32Exception();
		// A job's limit they may not widen; children of a packaged PowerShell 7
		// start outside it, so both are needed.
		Limits limits = new Limits();
		limits.Flags = 0x10; // affinity
		limits.Affinity = new UIntPtr(mask);
		IntPtr job = CreateJobObject(IntPtr.Zero, IntPtr.Zero);
		if (job == IntPtr.Zero) throw new Win32Exception();
		if (!SetInformationJobObject(job, 2, ref limits, Marshal.SizeOf(limits))) throw new Win32Exception();
		if (!AssignProcessToJobObject(job, GetCurrentProcess())) throw new Win32Exception();
		if (!GetProcessAffinityMask(GetCurrentProcess(), out after, out system)) throw new Win32Exception();
		if (after.ToUInt64() != mask) throw new InvalidOperationException("the affinity did not take effect");
		return "0x" + mask.ToString("x");
	}
}
'@

try {
	$env:CELER_PINNED = [CorePin]::Apply()
} catch {
	[Console]::Error.WriteLine("pinned.ps1: could not pin: $($_.Exception.GetBaseException().Message)")
	exit 3
}
$program = $args[0]
$rest = @($args | Select-Object -Skip 1) # an array even for one argument
$ErrorActionPreference = 'Continue'
& $program @rest
exit $LASTEXITCODE
