# window.ps1 program.exe -- built from window.gbas: resize, minimize, maximize and close its window
param($exe)
Add-Type @"
using System; using System.Runtime.InteropServices;
public class U { [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c,string t);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h,int x,int y,int w,int ht,bool r);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int n);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l); }
"@
$i=New-Object Diagnostics.ProcessStartInfo $exe; $i.UseShellExecute=$false; $i.RedirectStandardOutput=$true
$p=[Diagnostics.Process]::Start($i); $h=[IntPtr]::Zero
for($k=0;$k -lt 100 -and $h -eq [IntPtr]::Zero;$k++){ Start-Sleep -m 50; $h=[U]::FindWindow("gBASIC","gBASIC window events") }
if($h -eq [IntPtr]::Zero){ "no window"; $p.Kill(); exit 1 }
while(-not [U]::IsWindowVisible($h)){ Start-Sleep -m 20 }
Start-Sleep -m 400
foreach($s in @(700,500),@(200,150),@(1000,300),@(330,280)){ [void][U]::MoveWindow($h,60,60,$s[0],$s[1],$true); Start-Sleep -m 250 }
[void][U]::ShowWindow($h,6); Start-Sleep -m 500; [void][U]::ShowWindow($h,9); Start-Sleep -m 300
[void][U]::ShowWindow($h,3); Start-Sleep -m 300; [void][U]::ShowWindow($h,9); Start-Sleep -m 300
[void][U]::PostMessage($h,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
if(-not $p.WaitForExit(8000)){ "did not end"; $p.Kill() } ; $p.StandardOutput.ReadToEnd().Trim(); "rc $($p.ExitCode)"
