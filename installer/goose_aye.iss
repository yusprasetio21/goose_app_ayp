; Installer Goose Aye (Inno Setup 6)
; Build: ISCC.exe installer\goose_aye.iss
; Prasyarat: flutter build windows --release sudah dijalankan
; Output: installer\Output\GooseAye-Setup-<versi>.exe
; Catatan: per-user install (tanpa UAC/admin) -> %LocalAppData%\Programs\Goose Aye

#define MyAppName "Goose Aye"
#define MyAppVersion "1.0.0"
#define MyAppExe "goose_mobile.exe"
#define MyAppPublisher "goose aye"

[Setup]
AppId={{8E4A9C2F-6B7D-4E1A-9F3C-2D5B8A7C1E90}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Programs\Goose Aye
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=Output
OutputBaseFilename=GooseAye-Setup-{#MyAppVersion}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
UninstallDisplayIcon={app}\{#MyAppExe}
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Jalankan Goose Aye"; Flags: nowait postinstall skipifsilent
