# Drives Watson with real key presses and prints what it measured.
#
# Presses Alt+Space, waits for the bar, types a query, dismisses, and
# repeats. Typing happens only while the bar is the foreground window, so
# no key lands in another app. Watson is started with WATSON_TIMINGS=1,
# which makes it write its own timings to %APPDATA%\Watson\next\timings.log;
# this script adds the time an outside observer sees between the key
# press and the visible window.
param(
    [string]$Exe = "$PSScriptRoot\..\build\windows\x64\runner\Release\watson.exe",
    [int]$Rounds = 10,
    [string]$Query = "code",
    # Open and dismiss only.
    [switch]$NoType
)
if ($NoType) { $Query = "" }

Add-Type @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
public static class Drive {
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(IntPtr cls, string title);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern short VkKeyScan(char c);
    const uint Up = 2;
    public static void Down(byte vk) { keybd_event(vk, 0, 0, UIntPtr.Zero); }
    public static void Release(byte vk) { keybd_event(vk, 0, Up, UIntPtr.Zero); }
    public static void Tap(byte vk) { Down(vk); Release(vk); }
    public static void TapChar(char c) { Tap((byte)(VkKeyScan(c) & 0xff)); }
    // Presses Alt+Space and returns milliseconds until the window's
    // visibility equals `want`, or -1 after two seconds.
    public static double Hotkey(IntPtr hwnd, bool want) {
        var clock = Stopwatch.StartNew();
        Down(0x12); Down(0x20);
        double took = -1;
        while (clock.Elapsed.TotalMilliseconds < 2000) {
            if (IsWindowVisible(hwnd) == want) { took = clock.Elapsed.TotalMilliseconds; break; }
        }
        Release(0x20); Release(0x12);
        return took;
    }
}
"@

$log = "$env:APPDATA\Watson\next\timings.log"
$env:WATSON_TIMINGS = "1"
$launch = [Diagnostics.Stopwatch]::StartNew()
$proc = Start-Process -FilePath $Exe -PassThru
$hwnd = [IntPtr]::Zero
while ($hwnd -eq [IntPtr]::Zero -and $launch.Elapsed.TotalSeconds -lt 10) {
    Start-Sleep -Milliseconds 20
    $hwnd = [Drive]::FindWindow([IntPtr]::Zero, "Watson")
}
"window created after {0:N0} ms" -f $launch.Elapsed.TotalMilliseconds
if ($hwnd -eq [IntPtr]::Zero) { "window never appeared"; exit 1 }
# Long enough for the first scan and the icons to finish.
Start-Sleep -Seconds 4

$before = [Drive]::GetForegroundWindow()
$shows = @()
$focusOk = 0
$focusBack = 0
for ($i = 0; $i -lt $Rounds; $i++) {
    $took = [Drive]::Hotkey($hwnd, $true)
    if ($took -lt 0) { "round ${i}: bar did not appear"; continue }
    $shows += $took
    Start-Sleep -Milliseconds 150
    if ([Drive]::GetForegroundWindow() -eq $hwnd) {
        $focusOk++
        foreach ($c in $Query.ToCharArray()) { [Drive]::TapChar($c); Start-Sleep -Milliseconds 70 }
        Start-Sleep -Milliseconds 150
        [Drive]::Tap(0x1B)
    } else {
        [void][Drive]::Hotkey($hwnd, $false)
    }
    Start-Sleep -Milliseconds 300
    if ([Drive]::GetForegroundWindow() -eq $before) { $focusBack++ }
}

$proc.Refresh()
$sorted = $shows | Sort-Object
"rounds: {0}  took focus: {1}  focus returned to previous window: {2}" -f $shows.Count, $focusOk, $focusBack
if ($sorted.Count -gt 0) {
    "hotkey to visible (outside view): median {0:N1} ms, max {1:N1} ms" -f $sorted[[int][math]::Floor($sorted.Count / 2)], $sorted[-1]
}
"working set {0:N0} MB, private {1:N0} MB" -f ($proc.WorkingSet64 / 1MB), ($proc.PrivateMemorySize64 / 1MB)

Stop-Process -Id $proc.Id -Confirm:$false
if (Test-Path $log) {
    $lines = Get-Content $log
    foreach ($event in 'show', 'key') {
        $values = @($lines | Where-Object { $_ -match " $event ([\d.]+)ms" } | ForEach-Object { [double]$Matches[1] } | Sort-Object)
        if ($values.Count -gt 0) {
            "{0} to frame built: n={1} median {2:N1} ms, p90 {3:N1} ms, max {4:N1} ms" -f $event, $values.Count, $values[[int][math]::Floor($values.Count / 2)], $values[[int][math]::Floor($values.Count * 0.9)], $values[-1]
        }
    }
}
