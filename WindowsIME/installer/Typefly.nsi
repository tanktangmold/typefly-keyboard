; 自由输入法 Typefly · Windows 安装程序（用户 12-16：「封装成安装包，避免被强行修改」）
; build.sh 用 makensis 在 Mac 上编：makensis -DVERSION=x.y.z -DPKG=<打包文件夹> -DOUTFILE=<exe> installer/Typefly.nsi
; 一个 exe：文件都压在里面（不再是能随手改的 zip + 脚本），装到用户选的文件夹（0.9.21 起：默认 D: 等非系统盘的 \Typefly，
; 没有别的硬盘才用 C:\Program Files\Typefly；装好后只有管理员能改，语音模型等大文件也在这里），
; 在「设置 › 应用」里能卸载。真正的安装步骤还是 files\install.ps1 / uninstall.ps1（-Installer：不问问题、不等回车）。
; 还没有代码签名证书：第一次打开 Windows 会提示「已保护你的电脑」，点「更多信息 › 仍要运行」。

Unicode true
SetCompressor /SOLID lzma
RequestExecutionLevel admin
ManifestDPIAware true

!include "MUI2.nsh"
!include "x64.nsh"
!include "LogicLib.nsh"
!include "WinVer.nsh"

!ifndef VERSION
  !error "要传 -DVERSION=x.y.z"
!endif

Name "Typefly ${VERSION}"
Caption "$(AppName) ${VERSION}"
BrandingText "Typefly ${VERSION}"
OutFile "${OUTFILE}"
InstallDir "$PROGRAMFILES64\Typefly"   ; .onInit 里换成非系统盘 / 上次装的位置
ShowInstDetails show
ShowUninstDetails show

VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=0 "ProductName" "Typefly"
VIAddVersionKey /LANG=0 "FileDescription" "Typefly Keyboard Setup"
VIAddVersionKey /LANG=0 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=0 "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=0 "CompanyName" "TANG JIABING"
VIAddVersionKey /LANG=0 "LegalCopyright" "TANG JIABING"

!define MUI_ICON "${ICON}"
!define MUI_UNICON "${ICON}"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TEXT "$(WelcomeText)"
!define MUI_FINISHPAGE_TEXT "$(FinishText)"
!insertmacro MUI_PAGE_WELCOME
; 0.9.21（用户 12-29：「不要装到 C 盘，用户可以选择装到其他盘」）：选安装位置
!define MUI_DIRECTORYPAGE_TEXT_TOP "$(DirText)"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

; 按 Windows 的界面语言自动选（不弹选择框）
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "TradChinese"
!insertmacro MUI_LANGUAGE "Japanese"
!insertmacro MUI_LANGUAGE "English"

LangString AppName ${LANG_SIMPCHINESE} "自由输入法 Typefly"
LangString AppName ${LANG_TRADCHINESE} "自由輸入法 Typefly"
LangString AppName ${LANG_JAPANESE} "Typefly キーボード"
LangString AppName ${LANG_ENGLISH} "Typefly Keyboard"

LangString WelcomeText ${LANG_SIMPCHINESE} "用你的母语和外国人交流无障碍。$\r$\n$\r$\n将安装 自由输入法 Typefly ${VERSION}（含小飞，64 位 Windows 10 / 11）。已经开着的程序不用关。$\r$\n$\r$\n语音输入第一次用时，要在设置里下载约 490 MB 的语音模型（只下一次，在本机识别）。翻译、润色要在设置里选自己的 AI 服务。"
LangString WelcomeText ${LANG_TRADCHINESE} "用你的母語和外國人交流無障礙。$\r$\n$\r$\n將安裝 自由輸入法 Typefly ${VERSION}（含小飛，64 位元 Windows 10 / 11）。已經開著的程式不用關。$\r$\n$\r$\n語音輸入第一次用時，要在設定裡下載約 490 MB 的語音模型（只下載一次，在本機辨識）。翻譯、潤飾要在設定裡選自己的 AI 服務。"
LangString WelcomeText ${LANG_JAPANESE} "母国語のまま外国の人とやり取りできる入力方式です。$\r$\n$\r$\nTypefly ${VERSION}（小飛を含む、64 ビット Windows 10 / 11）をインストールします。開いているアプリは閉じなくて大丈夫です。$\r$\n$\r$\n音声入力を初めて使うときは、設定で約 490 MB の音声モデルをダウンロードします（1 回だけ・端末内で認識）。翻訳・推敲は設定で自分の AI サービスを選びます。"
LangString WelcomeText ${LANG_ENGLISH} "Type in your own language and talk with anyone.$\r$\n$\r$\nThis installs Typefly ${VERSION} with Xiaofei (64-bit Windows 10 / 11). You don't need to close open apps.$\r$\n$\r$\nThe first time you use voice input, download the ~490 MB speech model in Settings (once; recognition runs on this PC). Translation and polishing use the AI service you choose in Settings."

LangString FinishText ${LANG_SIMPCHINESE} "已装好 自由输入法 Typefly ${VERSION}。$\r$\n$\r$\n还没加过键盘的话，刚打开的「语言和区域」里：中文(简体，中国) › 语言选项 › 键盘 › 添加键盘 › 自由输入法 Typefly。$\r$\n$\r$\n任务栏右下角蓝色的「中」就是它；右键它打开设置（标题旁写着 ${VERSION}）。卸载：设置 › 应用 › 已安装的应用 › Typefly。"
LangString FinishText ${LANG_TRADCHINESE} "已裝好 自由輸入法 Typefly ${VERSION}。$\r$\n$\r$\n還沒加過鍵盤的話，在剛打開的「語言與地區」裡：中文(簡體，中國) › 語言選項 › 鍵盤 › 新增鍵盤 › 自由輸入法 Typefly。$\r$\n$\r$\n工作列右下角藍色的「中」就是它；按右鍵打開設定（標題旁寫著 ${VERSION}）。解除安裝：設定 › 應用程式 › 已安裝的應用程式 › Typefly。"
LangString FinishText ${LANG_JAPANESE} "Typefly ${VERSION} をインストールしました。$\r$\n$\r$\nキーボードをまだ追加していない場合は、開いた「言語と地域」で「中国語 (簡体字、中国)」› 言語のオプション › キーボードの追加 › Typefly を追加してください（中国語を追加していない場合は、先に追加します）。$\r$\n$\r$\nタスクバー右下の青い「中」が Typefly です。右クリックで設定を開けます（タイトル横に ${VERSION}）。アンインストール：設定 › アプリ › インストールされているアプリ › Typefly。"
LangString FinishText ${LANG_ENGLISH} "Typefly ${VERSION} is installed.$\r$\n$\r$\nIf you haven't added the keyboard yet, in the Language & region page that just opened: Chinese (Simplified, China) › Language options › Add a keyboard › Typefly (add Chinese (Simplified) first if it isn't listed).$\r$\n$\r$\nThe blue 中 in the taskbar is Typefly; right-click it for Settings (the title shows ${VERSION}). To uninstall: Settings › Apps › Installed apps › Typefly."

LangString DirText ${LANG_SIMPCHINESE} "选一个放 Typefly 的文件夹（含小飞和语音模型，约 1 GB）。不想占 C 盘就选 D: 等别的盘。路径只能用英文字母、数字。"
LangString DirText ${LANG_TRADCHINESE} "選一個放 Typefly 的資料夾（含小飛和語音模型，約 1 GB）。不想佔 C 槽就選 D: 等別的磁碟。路徑只能用英文字母、數字。"
LangString DirText ${LANG_JAPANESE} "Typefly（小飛・音声モデルを含む、約 1 GB）を入れるフォルダーを選んでください。C ドライブを使いたくない場合は D: などを選べます。パスは英数字のみ使えます。"
LangString DirText ${LANG_ENGLISH} "Choose a folder for Typefly (including Xiaofei and the speech models, about 1 GB). To keep it off drive C, pick D: or another drive. Use only English letters and digits in the path."
LangString BadDir ${LANG_SIMPCHINESE} "这个位置不行：要放在某个盘下面的文件夹里（不能是 D:\ 这样的盘根），路径只能有英文字母、数字、空格和 - _ . 。"
LangString BadDir ${LANG_TRADCHINESE} "這個位置不行：要放在某個磁碟下面的資料夾裡（不能是 D:\ 這樣的磁碟根目錄），路徑只能有英文字母、數字、空格和 - _ . 。"
LangString BadDir ${LANG_JAPANESE} "この場所は使えません。ドライブ直下（D:\ など）ではなくフォルダーを指定し、パスには英数字・スペース・- _ . のみ使ってください。"
LangString BadDir ${LANG_ENGLISH} "This location can't be used: pick a folder on a drive (not a drive root like D:\), using only English letters, digits, spaces and - _ ."
LangString Not64 ${LANG_SIMPCHINESE} "自由输入法 Typefly 只支持 64 位（x64）Windows 10 / 11，不支持 ARM 版。"
LangString Not64 ${LANG_TRADCHINESE} "自由輸入法 Typefly 只支援 64 位元（x64）Windows 10 / 11，不支援 ARM 版。"
LangString Not64 ${LANG_JAPANESE} "Typefly は 64 ビット (x64) 版 Windows 10 / 11 専用です。ARM 版には対応していません。"
LangString Not64 ${LANG_ENGLISH} "Typefly needs 64-bit (x64) Windows 10 or 11. Windows on ARM is not supported."
LangString Failed ${LANG_SIMPCHINESE} "没装好，原来的版本没有动。上面的详细信息里写着日志文件在哪，可以把它发给我们。"
LangString UnFailed ${LANG_SIMPCHINESE} "没卸载干净，可以再试一次。上面的详细信息里写着日志文件在哪。"
LangString Failed ${LANG_TRADCHINESE} "沒裝好，原來的版本沒有動。上面的詳細資訊裡寫著記錄檔在哪，可以把它傳給我們。"
LangString UnFailed ${LANG_TRADCHINESE} "沒解除安裝完成，可以再試一次。上面的詳細資訊裡寫著記錄檔在哪。"
LangString Failed ${LANG_JAPANESE} "インストールできませんでした（以前のバージョンはそのままです）。上の詳細にログファイルの場所が出ています。そのファイルを送ってください。"
LangString UnFailed ${LANG_JAPANESE} "アンインストールできませんでした。もう一度お試しください。上の詳細にログファイルの場所が出ています。"
LangString Failed ${LANG_ENGLISH} "Installation failed; your previous version was kept. The details above show where the log file is. Please send it to us."
LangString UnFailed ${LANG_ENGLISH} "Uninstall failed; please try again. The details above show where the log file is."

!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Typefly"
; 64 位 PowerShell（安装程序本身是 32 位：直接用 System32 会被换成 32 位的那份，注册表、Program Files 都会错位）
!define PS '"$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File'

Function .onInit
  ; ARM 版 Windows 也算「64 位」，但里面的程序载入不了 x64 的输入法：不装
  ${IfNot} ${RunningX64}
  ${OrIf} ${IsNativeARM64}
  ${OrIfNot} ${AtLeastWin10}
    MessageBox MB_ICONSTOP "$(Not64)" /SD IDOK
    Abort
  ${EndIf}
  SetRegView 64
  ; 命令行 /D= 指定的最优先（$INSTDIR 就不是默认值了）
  StrCmp $INSTDIR "$PROGRAMFILES64\Typefly" 0 done
  StrCpy $1 $WINDIR 2   ; 系统盘，比如 C:
  ; 装过、而且不在系统盘上：装在原来的位置。装在 C: 上的（0.9.20 以前都在 C:\Program Files）：有别的盘就建议搬过去，install.ps1 会搬
  ReadRegStr $0 HKLM "${UNINST_KEY}" "InstallLocation"
  ${If} $0 != ""
  ${AndIf} ${FileExists} "$0\TypeflyIME64.dll"
    StrCpy $7 $0 2
    StrCpy $INSTDIR $0
    StrCmp $7 $1 0 done
  ${EndIf}
  ; 有 D: 等非系统盘的固定硬盘、剩余空间够（≥ 2 GB），默认装到那里的 \Typefly
  StrCpy $2 68          ; 从 D 开始
  loop:
    IntCmp $2 90 0 0 done
    IntFmt $3 "%c" $2
    StrCmp "$3:" $1 next
    System::Call 'kernel32::GetDriveTypeW(w "$3:\") i .r4'
    IntCmp $4 3 0 next next   ; 3 = DRIVE_FIXED
    System::Call 'kernel32::GetDiskFreeSpaceExW(w "$3:\", *l .r5, *l, *l) i .r6'
    IntCmp $6 0 next
    System::Int64Op $5 / 1073741824
    Pop $5
    IntCmp $5 2 0 next
    StrCpy $INSTDIR "$3:\Typefly"
    Goto done
  next:
    IntOp $2 $2 + 1
    Goto loop
  done:
FunctionEnd

; 路径检查：不能是盘根，只能有英文字母、数字、空格和 - _ . \ :（输入法读词库用系统代码页，中文路径在别的语言的 Windows 上读不了）
Function .onVerifyInstDir
  StrLen $0 $INSTDIR
  IntCmp $0 3 bad bad
  StrCpy $1 0
  vloop:
    IntCmp $1 $0 ok
    StrCpy $2 $INSTDIR 1 $1
    ${If} $1 == 1
      StrCmp $2 ":" vnext bad
    ${EndIf}
    StrCmp $2 "\" vnext
    StrCmp $2 " " vnext
    StrCmp $2 "-" vnext
    StrCmp $2 "_" vnext
    StrCmp $2 "." vnext
    ; 只认 ASCII 字母数字（StrCmp 不分大小写，所以只列小写）
    StrCpy $3 "abcdefghijklmnopqrstuvwxyz0123456789"
    StrCpy $4 0
    cloop:
      StrCpy $5 $3 1 $4
      StrCmp $5 "" bad
      StrCmp $5 $2 vnext
      IntOp $4 $4 + 1
      Goto cloop
    Goto bad
  vnext:
    IntOp $1 $1 + 1
    Goto vloop
  bad:
    Abort "$(BadDir)"
  ok:
FunctionEnd

Function un.onInit
  SetRegView 64
FunctionEnd

Section "Typefly"
  InitPluginsDir   ; 静默安装（/S）没有界面，不先建的话 $PLUGINSDIR 是空的，文件会解到 C:\pkg
  SetOutPath "$PLUGINSDIR\pkg"
  File /r "${PKG}/files/*.*"
  DetailPrint "install.ps1 -Installer"
  StrCpy $1 ""
  ${If} ${Silent}
    StrCpy $1 " -SilentSetup"   ; 静默安装：装完不打开设置
  ${EndIf}
  nsExec::ExecToLog '${PS} "$PLUGINSDIR\pkg\install.ps1" -Installer$1 -Dest "$INSTDIR"'
  Pop $0
  ${If} $0 != 0
    MessageBox MB_ICONSTOP "$(Failed)" /SD IDOK
    SetErrorLevel 2
    SetOutPath "$TEMP"
    Abort
  ${EndIf}
  SetOutPath "$INSTDIR"
  WriteUninstaller "$INSTDIR\Uninstall Typefly.exe"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayName" "$(AppName)"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINST_KEY}" "Publisher" "TANG JIABING"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\Typefly.exe"
  WriteRegStr HKLM "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNINST_KEY}" "URLInfoAbout" "https://github.com/tanktangmold/typefly-keyboard"
  WriteRegStr HKLM "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall Typefly.exe"'
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoRepair" 1
  WriteRegDWORD HKLM "${UNINST_KEY}" "EstimatedSize" 900000   ; 含小飞的语音模型
  SetOutPath "$TEMP"
SectionEnd

Section "Uninstall"
  nsExec::ExecToLog '${PS} "$INSTDIR\uninstall.ps1" -Installer'
  Pop $0
  ${If} $0 != 0
    ; 没卸好：卸载入口留着，能再试一次
    MessageBox MB_ICONSTOP "$(UnFailed)" /SD IDOK
    SetErrorLevel 2
    Abort
  ${EndIf}
  DeleteRegKey HKLM "${UNINST_KEY}"
  ; 还被开着的程序占用的，重启时由 Windows 删掉
  Delete /REBOOTOK "$INSTDIR\TypeflyIME64.dll"
  Delete /REBOOTOK "$INSTDIR\TypeflyIME32.dll"
  Delete /REBOOTOK "$INSTDIR\*.old"
  RMDir /r /REBOOTOK "$INSTDIR\guide"
  Delete "$INSTDIR\uninstall.ps1"
  Delete "$INSTDIR\Uninstall Typefly.exe"
  RMDir "$INSTDIR"
SectionEnd
