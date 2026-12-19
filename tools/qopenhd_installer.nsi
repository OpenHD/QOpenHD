!include "MUI2.nsh"
!include LogicLib.nsh
!include Win\COM.nsh
!include Win\Propkey.nsh
!include "FileFunc.nsh"

!ifndef APPNAME
!define APPNAME "QOpenHD"
!endif

!ifndef EXENAME
!define EXENAME "QOpenHD"
!endif

!ifndef ORGNAME
!define ORGNAME "OpenHD"
!endif

!ifndef DESTDIR
!define DESTDIR "..\..\..\..\QOpenHD\build\Desktop_Qt_5_15_19_MinGW_32_bit-Release\release"
!endif

!ifndef OUTFILE
!define OUTFILE "..\..\..\..\QOpenHD\build\Desktop_Qt_5_15_19_MinGW_32_bit-Release\${APPNAME}-Installer.exe"
!endif


Name "${APPNAME}"
OutFile "${OUTFILE}"
!ifdef PRODUCT_VERSION
VIProductVersion "${PRODUCT_VERSION}"
VIAddVersionKey "ProductName" "${APPNAME}"
VIAddVersionKey "CompanyName" "${ORGNAME}"
VIAddVersionKey "ProductVersion" "${PRODUCT_VERSION}"
VIAddVersionKey "FileVersion" "${PRODUCT_VERSION}"
VIAddVersionKey "FileDescription" "${APPNAME} Setup"
VIAddVersionKey "LegalCopyright" "Copyright OpenHD contributors"
!endif
Var StartMenuFolder

; The uninstaller also needs access to Program Files and HKLM.
RequestExecutionLevel admin

InstallDir "$PROGRAMFILES32\${APPNAME}"

SetCompressor /SOLID /FINAL lzma

!ifdef HEADER_BITMAP
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_BITMAP "${HEADER_BITMAP}"
!endif

!ifdef INSTALLER_ICON
!define MUI_ICON "${INSTALLER_ICON}"
!define MUI_UNICON "${INSTALLER_ICON}"
!endif

!define MUI_STARTMENUPAGE_REGISTRY_ROOT HKLM
!define MUI_STARTMENUPAGE_REGISTRY_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}"
!define MUI_STARTMENUPAGE_REGISTRY_VALUENAME "StartMenuFolder"
!insertmacro MUI_PAGE_STARTMENU Application $StartMenuFolder
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES

!ifndef SIGNED_UNINSTALLER
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!endif

!insertmacro MUI_LANGUAGE "English"


!ifndef INNER
Section

  ReadRegStr $R0 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "UninstallString"
  StrCmp $R0 "" doinstall

  DetailPrint "Uninstalling previous version..."  
  ; NSIS consumes everything after _?= as the existing install directory.
  ReadRegStr $R1 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "InstallLocation"
  StrCmp $R1 "" 0 +2
    StrCpy $R1 "$INSTDIR"
  ClearErrors
  ExecWait "$R0 /S -LEAVE_DATA=1 _?=$R1" $0
  IfErrors uninstallFailed
  IntCmp $0 0 doinstall

uninstallFailed:
  MessageBox MB_OK|MB_ICONEXCLAMATION \
        "Could not remove a previously installed ${APPNAME} version.$\n$\nPlease remove it before continuing."
  Abort

doinstall:
  SetOutPath $INSTDIR

  File /r /x ${EXENAME}.pdb /x ${EXENAME}.lib /x ${EXENAME}.exp /x ${EXENAME}-Uninstall.exe "${DESTDIR}\*.*"

  IfFileExists "$INSTDIR\vc_redist.x86.exe" 0 no_redist
    ExecWait '"$INSTDIR\vc_redist.x86.exe" /passive /norestart'
    Delete "$INSTDIR\vc_redist.x86.exe"
  no_redist:

!ifdef SIGNED_UNINSTALLER
  File /oname=${EXENAME}-Uninstall.exe "${SIGNED_UNINSTALLER}"
!else
  WriteUninstaller $INSTDIR\${EXENAME}-Uninstall.exe
!endif
  WriteRegStr HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "DisplayName" "${APPNAME}"
  WriteRegStr HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "UninstallString" "$\"$INSTDIR\${EXENAME}-Uninstall.exe$\""
  WriteRegStr HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "Publisher" "${ORGNAME}"
  WriteRegStr HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "DisplayIcon" "$INSTDIR\${EXENAME}.exe"
  SetRegView 64
  WriteRegDWORD HKLM "SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\${EXENAME}.exe" "DumpCount" 5 
  WriteRegDWORD HKLM "SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\${EXENAME}.exe" "DumpType" 1
  WriteRegExpandStr HKLM "SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\${EXENAME}.exe" "DumpFolder" "%LOCALAPPDATA%\QOpenHDCrashDumps"
  goto done

done:
  SetRegView lastused
SectionEnd 

!endif

!ifndef SIGNED_UNINSTALLER
Section "Uninstall"
  ; Never apply recursive removal to a copied or standalone uninstaller.
  ReadRegStr $R2 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}" "InstallLocation"
  ${If} $R2 == ""
  ${OrIf} $R2 != $INSTDIR
    SetErrorLevel 1
    Abort
  ${EndIf}
  ${GetParameters} $R0
  ${GetOptions} $R0 "-LEAVE_DATA=" $R1
  !insertmacro MUI_STARTMENU_GETFOLDER Application $StartMenuFolder
  SetShellVarContext all
  RMDir /r /REBOOTOK $INSTDIR
  Delete "$SMPROGRAMS\$StartMenuFolder\${APPNAME}.lnk"
  Delete "$SMPROGRAMS\$StartMenuFolder\Uninstall ${APPNAME}.lnk"
  RMDir "$SMPROGRAMS\$StartMenuFolder"
  SetShellVarContext current
  ${If} $R1 != 1
    RMDir /r /REBOOTOK "$APPDATA\${ORGNAME}\${APPNAME}"
    RMDir "$APPDATA\${ORGNAME}"
  ${Endif}
  DeleteRegKey HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}"
  SetRegView 64
  DeleteRegKey HKLM "SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\${EXENAME}.exe"
  SetRegView lastused
SectionEnd
!endif

!ifndef INNER
Section "create Start Menu Shortcuts"
  SetShellVarContext all
  !insertmacro MUI_STARTMENU_WRITE_BEGIN Application
  CreateDirectory "$SMPROGRAMS\$StartMenuFolder"
  CreateShortCut "$SMPROGRAMS\$StartMenuFolder\${APPNAME}.lnk" "$INSTDIR\${EXENAME}.exe" "" "$INSTDIR\${EXENAME}.exe" 0
  CreateShortCut "$SMPROGRAMS\$StartMenuFolder\Uninstall ${APPNAME}.lnk" "$INSTDIR\${EXENAME}-Uninstall.exe"
  !insertmacro MUI_STARTMENU_WRITE_END
SectionEnd

!endif

!ifdef INNER
  !ifndef UNINSTALLER_OUTPUT
    !error "INNER requires UNINSTALLER_OUTPUT"
  !endif
  ; Export at compile time so CI never launches an elevated installer.
  !uninstfinalize 'copy /Y "%1" "${UNINSTALLER_OUTPUT}"' = 0
  Section
    WriteUninstaller "$INSTDIR\${EXENAME}-Uninstall.exe"
  SectionEnd
!endif
