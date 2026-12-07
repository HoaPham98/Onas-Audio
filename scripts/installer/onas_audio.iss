#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\apps\onas_app\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename "Onas-Audio-v" + AppVersion + "-windows-x64-setup"
#endif

[Setup]
AppId={{8D6B4F7A-9C3E-4A21-B5E8-1F7A2C9D4E60}
AppName=Onas Audio
AppVersion={#AppVersion}
AppPublisher=Onas Audio
DefaultDirName={autopf}\Onas Audio
DefaultGroupName=Onas Audio
DisableProgramGroupPage=yes
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
SetupIconFile=..\..\apps\onas_app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\OnasAudio.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Onas Audio"; Filename: "{app}\OnasAudio.exe"
Name: "{group}\Uninstall Onas Audio"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Onas Audio"; Filename: "{app}\OnasAudio.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\OnasAudio.exe"; Description: "{cm:LaunchProgram,Onas Audio}"; Flags: nowait postinstall skipifsilent
