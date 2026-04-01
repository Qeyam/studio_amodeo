[Setup]
AppName=Studio Amodeo
AppVersion=1.0
DefaultDirName={autopf}\StudioAmodeo
DefaultGroupName=Studio Amodeo
UninstallDisplayIcon={app}\studio_amodeo.exe
Compression=lzma
SolidCompression=yes
OutputDir=..\build\windows\x64\runner\Release
OutputBaseFilename=StudioAmodeo_Setup
; Se non hai un'icona .ico commenta la riga sotto con un punto e virgola
; SetupIconFile=..\windows\runner\resources\app_icon.ico

[Tasks]
Name: "desktopicon"; Description: "Crea icona sul Desktop"; GroupDescription: "Icone aggiuntive:"; Flags: unchecked

[Files]
; Questa riga dice di prendere TUTTI i file generati da Flutter e metterli nel pacchetto
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Studio Amodeo"; Filename: "{app}\studio_amodeo.exe"
Name: "{commondesktop}\Studio Amodeo"; Filename: "{app}\studio_amodeo.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\studio_amodeo.exe"; Description: "Avvia Studio Amodeo"; Flags: nowait postinstall skipifsilent