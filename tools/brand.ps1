# Gives a built exe its icon and turns it into a windowed program, so no console opens behind the game.
param([string]$Exe, [string]$Icon)
$ErrorActionPreference = 'Stop'
$b = [IO.File]::ReadAllBytes($Exe)
$pe = [BitConverter]::ToInt32($b, 0x3C)
if ($b[$pe] -ne 0x50 -or $b[$pe + 1] -ne 0x45) { throw 'not a PE file' }
$b[$pe + 0x5C] = 2
[IO.File]::WriteAllBytes($Exe, $b)
Add-Type @'
using System; using System.IO; using System.Runtime.InteropServices;
public static class Brand {
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr BeginUpdateResource(string f, bool wipe);
    [DllImport("kernel32", SetLastError = true)] static extern bool UpdateResource(IntPtr h, IntPtr type, IntPtr name, ushort lang, byte[] d, uint n);
    [DllImport("kernel32", SetLastError = true)] static extern bool EndUpdateResource(IntPtr h, bool drop);
    public static void Set(string exe, string ico) {
        byte[] f = File.ReadAllBytes(ico); int n = BitConverter.ToUInt16(f, 4);
        IntPtr h = BeginUpdateResource(exe, false); if (h == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
        byte[] g = new byte[6 + n * 14]; Array.Copy(f, g, 6);
        for (int i = 0; i < n; i++) {
            int size = BitConverter.ToInt32(f, 6 + i * 16 + 8), at = BitConverter.ToInt32(f, 6 + i * 16 + 12);
            byte[] img = new byte[size]; Array.Copy(f, at, img, 0, size);
            Array.Copy(f, 6 + i * 16, g, 6 + i * 14, 12); g[6 + i * 14 + 12] = (byte)(i + 1);
            if (!UpdateResource(h, (IntPtr)3, (IntPtr)(i + 1), 0, img, (uint)size)) throw new System.ComponentModel.Win32Exception();
        }
        if (!UpdateResource(h, (IntPtr)14, (IntPtr)1, 0, g, (uint)g.Length)) throw new System.ComponentModel.Win32Exception();
        if (!EndUpdateResource(h, false)) throw new System.ComponentModel.Win32Exception();
    }
}
'@
[Brand]::Set($Exe, $Icon)
