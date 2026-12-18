; kwxFortran SDK installer (Inno Setup 6)
;
; Installs a complete, self-contained gfortran + wxWidgets development kit:
;
;   <install>\bin\                       kwxnew.cmd, kwxnew.cmake (on PATH)
;   <install>\kwxenv.cmd                 puts the toolchain on PATH for a command prompt
;   <install>\sdk\                       the kwxFortran SDK (libs, .mod files,
;                                        wxWidgets archives + headers, template, docs)
;   <install>\toolchain\clang64\          clang/clang++ (LLVM-MinGW, libc++)
;   <install>\toolchain\ucrt64\           gfortran, windres
;   <install>\toolchain\tools\            cmake.exe, ninja.exe
;
; Build it after .github/workflows/publish-sdk.yml has staged the payload
; (see docs/sdk.md):
;
;   iscc /DStageDir=<payload> /DOutputDir=<dir> /DAppVersion=<ver> installer\kwxFortran.iss
;
; StageDir is the directory the workflow's "Stage installer payload" step writes:
;   sdk\                 extracted kwxfortran-win-clang-Release.tar.xz
;   toolchain\           pruned clang64/ucrt64/tools trees (from pacman -Ql)
;   kwxenv.cmd
;   README-after-install.txt
;   LICENSE
;   version.txt

#define AppName "kwxFortran SDK"
#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#ifndef StageDir
  #define StageDir "..\stage-installer"
#endif
#ifndef OutputDir
  #define OutputDir "..\dist"
#endif

[Setup]
AppId={{7C2B1C14-5B6E-4A37-9B54-9E3B2E1B5E44}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=KeyWorksRW
AppPublisherURL=https://github.com/KeyWorksRW/kwxFortran
AppSupportURL=https://github.com/KeyWorksRW/kwxFortran
LicenseFile={#StageDir}\LICENSE
InfoAfterFile={#StageDir}\README-after-install.txt
DefaultDirName={autopf}\kwxFortran
DefaultGroupName=kwxFortran SDK
DisableProgramGroupPage=yes
OutputDir={#OutputDir}
OutputBaseFilename=kwxFortran-SDK-{#AppVersion}-setup
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ChangesEnvironment=yes
WizardStyle=modern
UninstallDisplayName={#AppName} {#AppVersion}
SetupLogging=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
; --- SDK: libraries, .mod files, wxWidgets, template, launchers ---------------
Source: "{#StageDir}\sdk\*"; DestDir: "{app}\sdk"; Flags: ignoreversion recursesubdirs createallsubdirs

; The launchers in <app>\bin are the ones on PATH. kwxnew.cmd there finds the
; SDK through KWXFORTRAN_SDK or the sibling sdk\ directory.
Source: "{#StageDir}\sdk\bin\kwxnew.cmd";  DestDir: "{app}\bin"; Flags: ignoreversion
Source: "{#StageDir}\sdk\bin\kwxnew.cmake"; DestDir: "{app}\bin"; Flags: ignoreversion

; --- Pinned toolchain -------------------------------------------------------
Source: "{#StageDir}\toolchain\clang64\*"; DestDir: "{app}\toolchain\clang64"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\toolchain\ucrt64\*";  DestDir: "{app}\toolchain\ucrt64";  Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\toolchain\tools\*";   DestDir: "{app}\toolchain\tools";   Flags: ignoreversion recursesubdirs createallsubdirs

; --- Session helper ---------------------------------------------------------
Source: "{#StageDir}\kwxenv.cmd"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\kwxFortran SDK folder"; Filename: "{app}"
Name: "{group}\kwxFortran SDK documentation"; Filename: "{app}\sdk\docs\sdk.md"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"

[Run]
Filename: "{cmd}"; Parameters: "/K ""{app}\kwxenv.cmd"""; Description: "Open a kwxFortran SDK command prompt"; Flags: postinstall nowait skipifsilent unchecked

[Registry]
; <app>\bin goes on PATH so kwxnew is available from any terminal, and
; KWXFORTRAN_SDK points CMake presets at the SDK. HKCU for a per-user install,
; HKLM only for an administrative install (writing HKLM without privileges
; would fail the install and roll it back).
Root: HKCU; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}\bin"; Check: not IsAdminInstallMode; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Environment"; ValueType: string; ValueName: "KWXFORTRAN_SDK"; ValueData: "{app}\sdk"; Check: not IsAdminInstallMode; Flags: uninsdeletevalue
Root: HKLM; Subkey: "SYSTEM\CurrentControlSet\Control\Session Manager\Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}\bin"; Check: IsAdminInstallMode; Flags: uninsdeletevalue
Root: HKLM; Subkey: "SYSTEM\CurrentControlSet\Control\Session Manager\Environment"; ValueType: string; ValueName: "KWXFORTRAN_SDK"; ValueData: "{app}\sdk"; Check: IsAdminInstallMode; Flags: uninsdeletevalue
