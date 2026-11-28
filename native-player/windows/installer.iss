#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId=VidLooma.Player
AppName=VidLooma
AppVersion={#AppVersion}
AppPublisher=VidLooma
DefaultDirName={localappdata}\Programs\VidLooma
DefaultGroupName=VidLooma
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\vidlooma.exe
OutputDir=..\build\windows\installer
OutputBaseFilename=VidLooma-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\VidLooma"; Filename: "{app}\vidlooma.exe"

[Run]
Filename: "{app}\vidlooma.exe"; Description: "Open VidLooma"; Flags: nowait postinstall skipifsilent
