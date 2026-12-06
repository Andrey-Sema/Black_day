[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PackageDirectory,
    [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{40}$')][string]$Thumbprint,
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Run this script on Windows.' }

# PowerShell maps several Windows trust failures to UnknownError. Check the exact code
# instead: an untrusted root is expected for a self-signed build; a bad digest never is.
if (-not ('BlackDayTrust' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class BlackDayTrust {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct FileInfo {
        public uint size;
        [MarshalAs(UnmanagedType.LPWStr)] public string path;
        public IntPtr file, subject;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct TrustData {
        public uint size;
        public IntPtr callbackData, sipData;
        public uint uiChoice, revokeChecks, unionChoice;
        public IntPtr file;
        public uint stateAction;
        public IntPtr stateData, urlReference;
        public uint flags, context;
        public IntPtr signatureSettings;
    }
    [DllImport("wintrust.dll", ExactSpelling = true)]
    static extern int WinVerifyTrust(IntPtr window, ref Guid action, ref TrustData data);
    public static uint Verify(string path) {
        var f = new FileInfo { size = (uint)Marshal.SizeOf(typeof(FileInfo)), path = path };
        IntPtr ptr = Marshal.AllocHGlobal((int)f.size);
        try {
            Marshal.StructureToPtr(f, ptr, false);
            var data = new TrustData {
                size = (uint)Marshal.SizeOf(typeof(TrustData)), uiChoice = 2, unionChoice = 1,
                file = ptr, flags = 0x1000 // WTD_CACHE_ONLY_URL_RETRIEVAL; never reach out.
            };
            Guid policy = new Guid("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");
            return unchecked((uint)WinVerifyTrust(new IntPtr(-1), ref policy, ref data));
        } finally {
            Marshal.DestroyStructure(ptr, typeof(FileInfo));
            Marshal.FreeHGlobal(ptr);
        }
    }
}
'@
}

$root = Get-Item -LiteralPath $PackageDirectory
if (-not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Use a regular staging directory.'
}
$names = @('BlackDay.exe', 'libblackday.windows.template_release.x86_64.dll')
if (Test-Path -LiteralPath (Join-Path $root.FullName 'BlackDayUpdater.exe')) {
    $names += 'BlackDayUpdater.exe'
}
$files = foreach ($name in $names) {
    $file = Get-Item -LiteralPath (Join-Path $root.FullName $name)
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Unexpected package target: $name"
    }
    $file
}
if (-not $VerifyOnly) {
    $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$Thumbprint"
    if (-not $cert.HasPrivateKey -or $cert.Subject -ne $cert.Issuer -or
        $cert.NotAfter -le (Get-Date) -or $cert.NotBefore -gt (Get-Date) -or
        '1.3.6.1.5.5.7.3.3' -notin $cert.EnhancedKeyUsageList.ObjectId) {
        throw 'A current self-signed Code Signing certificate with its private key is required.'
    }
    foreach ($file in $files) {
        $original = Get-AuthenticodeSignature -LiteralPath $file.FullName
        if ($original.Status -eq 'NotSigned') { continue }
        if ($original.SignatureType -ne 'Authenticode' -or $original.SignerCertificate.Thumbprint -ne $Thumbprint) {
            throw "Refusing to replace an existing signature: $($file.Name)"
        }
    }
}
foreach ($file in $files) {
    $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
    if (-not $VerifyOnly -and $signature.Status -eq 'NotSigned') {
        $null = Set-AuthenticodeSignature -LiteralPath $file.FullName -Certificate $cert -HashAlgorithm SHA256
        $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
    }
    $status = [BlackDayTrust]::Verify($file.FullName)
    $untrustedRoot = '800B0109'
    $statusHex = '{0:X8}' -f $status
    if ($signature.SignatureType -ne 'Authenticode' -or $signature.SignerCertificate.Thumbprint -ne $Thumbprint -or
        $signature.SignerCertificate.Subject -ne $signature.SignerCertificate.Issuer -or
        $statusHex -notin @('00000000', $untrustedRoot)) {
        throw "Authenticode verification failed for $($file.Name): 0x$statusHex ($($signature.Status))"
    }
    [pscustomobject]@{
        File = $file.Name
        Signer = $signature.SignerCertificate.Subject
        Thumbprint = $signature.SignerCertificate.Thumbprint
        WindowsTrust = if ($status -eq 0) { 'Trusted on this PC' } else { 'Self-signed; untrusted root' }
        SHA256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
}
