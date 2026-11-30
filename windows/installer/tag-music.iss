#ifndef ProductVersion
  #error ProductVersion must be supplied by build-windows-installer.ps1
#endif

#define AppName "Tag Music"
#define ProjectUrl "https://github.com/deadpoolMIX/tag-music"

[Setup]
AppId={{5B04A30A-BB66-47C0-A90C-0DC8886B7D06}
AppName={#AppName}
AppVersion={#ProductVersion}
AppPublisher={#AppName}
AppPublisherURL={#ProjectUrl}
AppSupportURL={#ProjectUrl}/issues
AppUpdatesURL={#ProjectUrl}/releases/latest
VersionInfoVersion={#BuildVersion}
VersionInfoProductVersion={#BuildVersion}
VersionInfoDescription=Tag Music Setup
DefaultDirName={autopf}\Tag Music
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
UninstallDisplayIcon={app}\tag_music.exe
SetupIconFile=..\runner\resources\app_icon.ico
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
#ifdef DownloadAudioEngine
ArchiveExtraction=enhanced/nopassword
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
#ifdef DownloadAudioEngine
Source: "{tmp}\tag-music-audio\libmpv-2.dll"; DestDir: "{app}"; Flags: external ignoreversion; ExternalSize: 15525902
#endif
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Tag Music"; Filename: "{app}\tag_music.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Tag Music"; Filename: "{app}\tag_music.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\tag_music.exe"; Description: "{cm:LaunchProgram,Tag Music}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent unchecked

#ifdef DownloadAudioEngine
[Code]
const
  AudioArchive = 'mpv-dev-x86_64-20230924-git-652a1dd.7z';
  AudioUrl = 'https://github.com/media-kit/libmpv-win32-audio-build/releases/download/2023-09-24/' + AudioArchive;
  AudioArchiveSHA256 = '583af5a291fc99ae2641794ede1955c368eb4c19dc05f4f0a9c7f9456edeb6a8';
  AudioDllSHA256 = '0a5a0b476866c91a639a4e511e8153968f8fa23564461b0aa09acdba816164a4';

var
  AudioDownload: TDownloadWizardPage;

procedure InitializeWizard;
begin
  AudioDownload := CreateDownloadPage('Downloading the audio engine',
    'Setup is downloading the verified libmpv archive from the media_kit project.', nil);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  AudioDir, AudioDll: String;
begin
  Result := '';
  AudioDir := ExpandConstant('{tmp}\tag-music-audio');
  AudioDll := AudioDir + '\libmpv-2.dll';
  try
    if not ForceDirectories(AudioDir) then
      RaiseException('Setup could not create its temporary audio folder.');
    AudioDownload.Clear;
    AudioDownload.Add(AudioUrl, AudioArchive, AudioArchiveSHA256);
    AudioDownload.Show;
    try
      AudioDownload.Download;
      ExtractArchive(ExpandConstant('{tmp}\') + AudioArchive, AudioDir, '', True, nil);
    finally
      AudioDownload.Hide;
    end;
    if CompareText(GetSHA256OfFile(AudioDll), AudioDllSHA256) <> 0 then
      RaiseException('The extracted libmpv file failed verification.');
  except
    Result := 'Tag Music could not prepare the audio engine. Check your connection to GitHub and try again.' +
      Chr(13) + Chr(10) + GetExceptionMessage;
  end;
end;
#endif
