; The Windows installer, built by tool\package.ps1 with Inno Setup 6:
;
;   ISCC /DAppVersion=2.0.0 installer\watson.iss
;
; It installs for the current user only, so it never asks for an
; administrator. The updater runs it with /SILENT, when it waits for
; the running Watson to close, replaces it and starts the new one.

#ifndef AppVersion
  #error Pass the version: /DAppVersion=2.0.0
#endif

#define Build "..\build\windows\x64\runner\Release"
#define RunKey "Software\Microsoft\Windows\CurrentVersion\Run"

[Setup]
; Never change this: it is how an update finds the copy to replace.
AppId={{6AE09F24-2812-4688-B502-0284119460F9}
AppName=Watson
AppVersion={#AppVersion}
AppVerName=Watson {#AppVersion}
AppPublisher=Watson
AppPublisherURL=https://github.com/William-Long-II/watson
VersionInfoVersion={#AppVersion}.0
DefaultDirName={localappdata}\Programs\Watson
DefaultGroupName=Watson
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=Watson-{#AppVersion}-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\watson.exe
UninstallDisplayName=Watson
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Watson is closed in PrepareToInstall below, which can wait for it.
CloseApplications=no

[Files]
Source: "{#Build}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[InstallDelete]
; Files a newer build no longer has must not be left to be loaded.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.dll"

[Icons]
Name: "{autoprograms}\Watson"; Filename: "{app}\watson.exe"

[Run]
Filename: "{app}\watson.exe"; Description: "Start Watson"; Flags: nowait postinstall skipifsilent
; After an update, which shows no pages to tick a box on.
Filename: "{app}\watson.exe"; Flags: nowait; Check: WizardSilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}"

[Code]
const
  // Held by Watson for as long as it runs; see windows\runner\main.cpp.
  RunningMutex = 'com.watson.launcher.instance';

// Waits for Watson to finish closing, for up to Seconds.
function WaitUntilClosed(Seconds: Integer): Boolean;
var
  Tries: Integer;
begin
  Tries := Seconds * 10;
  while CheckForMutexes(RunningMutex) and (Tries > 0) do
  begin
    Sleep(100);
    Tries := Tries - 1;
  end;
  Result := not CheckForMutexes(RunningMutex);
end;

// Ends the copy of Watson in this folder, and no other program that
// happens to share its name.
procedure StopThisCopy;
var
  Code: Integer;
  Copy: String;
begin
  Copy := ExpandConstant('{app}\watson.exe');
  // Between PowerShell's single quotes an apostrophe is written twice,
  // and a folder named for O'Brien has one.
  StringChangeEx(Copy, '''', '''''', True);
  Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -NonInteractive -Command "Get-Process watson -ErrorAction ' +
    'SilentlyContinue | Where-Object { $_.Path -eq ''' +
    Copy + ''' } | Stop-Process -Force"',
    '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

// An update is started by Watson itself, which then closes. Copying
// files before it has gone fails on the ones it still holds, so give
// it time, and end it if it does not go.
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if WaitUntilClosed(5) then
    exit;
  StopThisCopy;
  if not WaitUntilClosed(10) then
    Result := 'Watson is still running. Quit it from its icon near the clock, then try again.';
end;

// "Start at sign-in" holds the path Watson had when it was switched
// on. Point it at this copy, and take it away with the app.
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if (CurStep = ssPostInstall) and
     RegValueExists(HKEY_CURRENT_USER, '{#RunKey}', 'Watson') then
    RegWriteStringValue(HKEY_CURRENT_USER, '{#RunKey}', 'Watson',
      '"' + ExpandConstant('{app}\watson.exe') + '"');
end;

function InitializeUninstall: Boolean;
begin
  StopThisCopy;
  WaitUntilClosed(10);
  Result := True;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    RegDeleteValue(HKEY_CURRENT_USER, '{#RunKey}', 'Watson');
end;
