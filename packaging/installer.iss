; Builds the CalmSaver installer. Run after "dotnet publish":
;   ISCC packaging\installer.iss /DSourceDir=<publish folder> /O<output folder>
; Installs for the current user only, so Windows does not ask for administrator rights.

#ifndef SourceDir
  #error Pass the publish folder with /DSourceDir=...
#endif
; AppName can be changed to test the installer beside an installed copy.
#ifndef AppName
  #define AppName "CalmSaver"
#endif
#define FullVersion GetVersionNumbersString(AddBackslash(SourceDir) + "CalmSaver.exe")
#define AppVersion Copy(FullVersion, 1, RPos(".", FullVersion) - 1)

[Setup]
AppId=FSKynd.{#AppName}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=FS Kynd, Farshad Saffari
AppPublisherURL=https://www.farshad-saffari.com/index.php/portfolio/calmsaver/
AppSupportURL=https://github.com/FarshadSaffari/CalmSaver/issues
AppUpdatesURL=https://github.com/FarshadSaffari/CalmSaver/releases
VersionInfoVersion={#FullVersion}
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
; The app holds this mutex, so setup and uninstall also notice a copy that runs from the zip.
AppMutex={#AppName}_SingleInstance_Mutex
SetupIconFile=..\src\CalmSaver\CalmSaver.ico
UninstallDisplayIcon={app}\CalmSaver.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputBaseFilename={#AppName}-v{#AppVersion}-win-x64-setup

[Messages]
SetupAppRunningError=CalmSaver is running.%n%nRight-click its icon next to the clock and choose Quit CalmSaver. Then click OK to continue, or Cancel to exit.
UninstallAppRunningError=CalmSaver is running.%n%nRight-click its icon next to the clock and choose Quit CalmSaver. Then click OK to continue, or Cancel to exit.

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; Flags: unchecked

; Files left over from an older version are removed, so old scenes or libraries never stay behind.
[InstallDelete]
Type: filesandordirs; Name: "{app}\Web"

[Files]
; README.txt explains the zip, so it is left out.
Source: "{#SourceDir}\*"; Excludes: "README.txt"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\CalmSaver.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\CalmSaver.exe"; Tasks: desktopicon

; The app writes this value itself when "Start with Windows" is on. Uninstall only removes it.
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "{#AppName}"; Flags: dontcreatekey uninsdeletevalue

[Run]
Filename: "{app}\CalmSaver.exe"; Description: "Open CalmSaver"; Flags: nowait postinstall skipifsilent

; Only the browser cache goes. Settings in %APPDATA%\CalmSaver stay for a later install.
[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\{#AppName}\WebView2"
