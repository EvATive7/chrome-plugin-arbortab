# Installs the ArborTab native module: version.dll next to chrome.exe, and the Native Messaging
# bridge (arbortab-bridge.exe) under %LOCALAPPDATA%\ArborTab\bridge, registered for the current
# user. The bridge is how the extension reaches the module of its own browser.
#
# One line (what the settings page shows): downloads the latest native package and installs it
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://github.com/EvATive7/chrome-plugin-arbortab/releases/latest/download/install.ps1 | iex"
#
# From an unpacked package: install.cmd, or
#   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 [-ChromeDir <dir>] [-Language <tag>] [-Yes]
#
# The security trade-off is explained where the command is offered (settings page, README);
# running it is the consent. Written for Windows PowerShell 5.1, which every supported Windows
# ships with. Under `irm | iex` the script must never call `exit`: that would close the user's
# own console.
param(
  [string]$ChromeDir,
  [string]$Language,  # optional BCP 47 override; otherwise ARBORTAB_LANG or the Windows UI language
  [switch]$Yes,  # non-interactive: fail instead of waiting for Chrome to be closed
  [switch]$SkipBridge  # set by the elevated re-run: the bridge belongs to the original user
)

$ErrorActionPreference = 'Stop'
$MessageCatalog = @'
{
  "en": {
    "LookingUp": "Looking up the latest ArborTab release...",
    "ReleaseNoPackage": "Release {0} has no native package.",
    "Downloading": "Downloading {0}...",
    "ChromeRunningNonInteractive": "Chrome is running from {0}; quit it completely and run the installer again.",
    "ChromeRunning": "Chrome is running from {0}.",
    "CloseChromePrompt": "WARNING: Press Enter to close Chrome automatically. Unsaved work in Chrome may be lost.",
    "ChromeCloseFailed": "Chrome could not be closed automatically. Close it manually and run the installer again.",
    "NotArborTabBuild": "{0} is not an ArborTab build.",
    "NoChromeFound": "No Chrome installation was found. Pass -ChromeDir <folder containing chrome.exe>.",
    "InstallingFor": "Installing the ArborTab native module {0} for:",
    "CannotReplaceBridge": "Cannot replace {0}\\arbortab-bridge.exe: quit every Chrome window (and other Chrome installs) and run the installer again.",
    "Installed": "installed {0}",
    "NeedsAdmin": "Chrome is installed for all users: Windows will ask for administrator rights.",
    "ElevatedFailed": "The elevated installer failed.",
    "Done": "Done. Start Chrome: the ArborTab settings page should show \"Connected\".",
    "RefuseOverwrite": "{0} exists and is not ArborTab's; refusing to overwrite it."
  },
  "de": {
    "LookingUp": "Die neueste ArborTab-Version wird gesucht...",
    "ReleaseNoPackage": "Release {0} enth\u00e4lt kein natives Paket.",
    "Downloading": "{0} wird heruntergeladen...",
    "ChromeRunningNonInteractive": "Chrome wird aus {0} ausgef\u00fchrt. Beenden Sie Chrome vollst\u00e4ndig und f\u00fchren Sie das Installationsprogramm erneut aus.",
    "ChromeRunning": "Chrome wird aus {0} ausgef\u00fchrt.",
    "CloseChromePrompt": "WARNUNG: Wenn Sie die EINGABETASTE dr\u00fccken, wird Chrome automatisch geschlossen. Nicht gespeicherte Arbeit in Chrome kann verloren gehen.",
    "ChromeCloseFailed": "Chrome konnte nicht automatisch geschlossen werden. Schlie\u00dfen Sie Chrome manuell und f\u00fchren Sie das Installationsprogramm erneut aus.",
    "NotArborTabBuild": "{0} ist kein ArborTab-Build.",
    "NoChromeFound": "Keine Chrome-Installation gefunden. Geben Sie -ChromeDir <Ordner mit chrome.exe> an.",
    "InstallingFor": "ArborTab-Nativmodul {0} wird installiert f\u00fcr:",
    "CannotReplaceBridge": "{0}\\arbortab-bridge.exe kann nicht ersetzt werden. Beenden Sie alle Chrome-Fenster (und andere Chrome-Installationen), und f\u00fchren Sie das Installationsprogramm erneut aus.",
    "Installed": "installiert: {0}",
    "NeedsAdmin": "Chrome ist f\u00fcr alle Benutzer installiert. Windows fragt nach Administratorrechten.",
    "ElevatedFailed": "Das Installationsprogramm mit erh\u00f6hten Rechten ist fehlgeschlagen.",
    "Done": "Fertig. Starten Sie Chrome; auf der ArborTab-Einstellungsseite sollte \u201eVerbunden\u201c angezeigt werden.",
    "RefuseOverwrite": "{0} ist vorhanden und stammt nicht von ArborTab; die Datei wird nicht \u00fcberschrieben."
  },
  "es": {
    "LookingUp": "Buscando la versi\u00f3n m\u00e1s reciente de ArborTab...",
    "ReleaseNoPackage": "La versi\u00f3n {0} no tiene un paquete nativo.",
    "Downloading": "Descargando {0}...",
    "ChromeRunningNonInteractive": "Chrome se est\u00e1 ejecutando desde {0}. Ci\u00e9rrelo por completo y vuelva a ejecutar el instalador.",
    "ChromeRunning": "Chrome se est\u00e1 ejecutando desde {0}.",
    "CloseChromePrompt": "ADVERTENCIA: Al pulsar Entrar, Chrome se cerrar\u00e1 autom\u00e1ticamente. El trabajo no guardado en Chrome podr\u00eda perderse.",
    "ChromeCloseFailed": "Chrome no se pudo cerrar autom\u00e1ticamente. Ci\u00e9rrelo manualmente y vuelva a ejecutar el instalador.",
    "NotArborTabBuild": "{0} no es una compilaci\u00f3n de ArborTab.",
    "NoChromeFound": "No se encontr\u00f3 ninguna instalaci\u00f3n de Chrome. Indique -ChromeDir <carpeta que contiene chrome.exe>.",
    "InstallingFor": "Instalando el m\u00f3dulo nativo de ArborTab {0} para:",
    "CannotReplaceBridge": "No se puede reemplazar {0}\\arbortab-bridge.exe. Cierre todas las ventanas de Chrome (y otras instalaciones de Chrome) y vuelva a ejecutar el instalador.",
    "Installed": "instalado: {0}",
    "NeedsAdmin": "Chrome est\u00e1 instalado para todos los usuarios. Windows solicitar\u00e1 permisos de administrador.",
    "ElevatedFailed": "El instalador con privilegios elevados fall\u00f3.",
    "Done": "Listo. Inicie Chrome; la p\u00e1gina de configuraci\u00f3n de ArborTab deber\u00eda mostrar \"Conectado\".",
    "RefuseOverwrite": "{0} ya existe y no pertenece a ArborTab; no se sobrescribir\u00e1."
  },
  "fr": {
    "LookingUp": "Recherche de la derni\u00e8re version d\u2019ArborTab...",
    "ReleaseNoPackage": "La version {0} ne contient aucun paquet natif.",
    "Downloading": "T\u00e9l\u00e9chargement de {0}...",
    "ChromeRunningNonInteractive": "Chrome est en cours d\u2019ex\u00e9cution depuis {0}. Fermez-le compl\u00e8tement puis relancez le programme d\u2019installation.",
    "ChromeRunning": "Chrome est en cours d\u2019ex\u00e9cution depuis {0}.",
    "CloseChromePrompt": "AVERTISSEMENT : appuyer sur Entr\u00e9e fermera automatiquement Chrome. Les travaux non enregistr\u00e9s dans Chrome risquent d\u2019\u00eatre perdus.",
    "ChromeCloseFailed": "Chrome n\u2019a pas pu \u00eatre ferm\u00e9 automatiquement. Fermez-le manuellement puis relancez le programme d\u2019installation.",
    "NotArborTabBuild": "{0} n\u2019est pas une version d\u2019ArborTab.",
    "NoChromeFound": "Aucune installation de Chrome n\u2019a \u00e9t\u00e9 trouv\u00e9e. Indiquez -ChromeDir <dossier contenant chrome.exe>.",
    "InstallingFor": "Installation du module natif ArborTab {0} pour :",
    "CannotReplaceBridge": "Impossible de remplacer {0}\\arbortab-bridge.exe. Fermez toutes les fen\u00eatres Chrome (ainsi que les autres installations de Chrome), puis relancez le programme d\u2019installation.",
    "Installed": "install\u00e9 : {0}",
    "NeedsAdmin": "Chrome est install\u00e9 pour tous les utilisateurs. Windows va demander les droits d\u2019administrateur.",
    "ElevatedFailed": "Le programme d\u2019installation avec \u00e9l\u00e9vation de privil\u00e8ges a \u00e9chou\u00e9.",
    "Done": "Termin\u00e9. D\u00e9marrez Chrome ; la page des param\u00e8tres d\u2019ArborTab devrait afficher \u00ab Connect\u00e9 \u00bb.",
    "RefuseOverwrite": "{0} existe d\u00e9j\u00e0 et n\u2019appartient pas \u00e0 ArborTab ; le fichier ne sera pas remplac\u00e9."
  },
  "ja": {
    "LookingUp": "\u6700\u65b0\u306e ArborTab \u30ea\u30ea\u30fc\u30b9\u3092\u78ba\u8a8d\u3057\u3066\u3044\u307e\u3059...",
    "ReleaseNoPackage": "\u30ea\u30ea\u30fc\u30b9 {0} \u306b\u30cd\u30a4\u30c6\u30a3\u30d6\u30d1\u30c3\u30b1\u30fc\u30b8\u304c\u3042\u308a\u307e\u305b\u3093\u3002",
    "Downloading": "{0} \u3092\u30c0\u30a6\u30f3\u30ed\u30fc\u30c9\u3057\u3066\u3044\u307e\u3059...",
    "ChromeRunningNonInteractive": "Chrome \u306f {0} \u304b\u3089\u5b9f\u884c\u4e2d\u3067\u3059\u3002\u5b8c\u5168\u306b\u7d42\u4e86\u3057\u3066\u304b\u3089\u30a4\u30f3\u30b9\u30c8\u30fc\u30e9\u30fc\u3092\u518d\u5b9f\u884c\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "ChromeRunning": "Chrome \u306f {0} \u304b\u3089\u5b9f\u884c\u4e2d\u3067\u3059\u3002",
    "CloseChromePrompt": "\u8b66\u544a: Enter \u30ad\u30fc\u3092\u62bc\u3059\u3068 Chrome \u3092\u81ea\u52d5\u7684\u306b\u7d42\u4e86\u3057\u307e\u3059\u3002Chrome \u306e\u672a\u4fdd\u5b58\u306e\u4f5c\u696d\u304c\u5931\u308f\u308c\u308b\u53ef\u80fd\u6027\u304c\u3042\u308a\u307e\u3059\u3002",
    "ChromeCloseFailed": "Chrome \u3092\u81ea\u52d5\u7684\u306b\u7d42\u4e86\u3067\u304d\u307e\u305b\u3093\u3067\u3057\u305f\u3002\u624b\u52d5\u3067\u7d42\u4e86\u3057\u3066\u304b\u3089\u30a4\u30f3\u30b9\u30c8\u30fc\u30e9\u30fc\u3092\u518d\u5b9f\u884c\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "NotArborTabBuild": "{0} \u306f ArborTab \u306e\u30d3\u30eb\u30c9\u3067\u306f\u3042\u308a\u307e\u305b\u3093\u3002",
    "NoChromeFound": "Chrome \u306e\u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u5148\u304c\u898b\u3064\u304b\u308a\u307e\u305b\u3093\u3002-ChromeDir <chrome.exe \u3092\u542b\u3080\u30d5\u30a9\u30eb\u30c0\u30fc> \u3092\u6307\u5b9a\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "InstallingFor": "ArborTab \u30cd\u30a4\u30c6\u30a3\u30d6\u30e2\u30b8\u30e5\u30fc\u30eb {0} \u306e\u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u5148:",
    "CannotReplaceBridge": "{0}\\arbortab-bridge.exe \u3092\u7f6e\u304d\u63db\u3048\u3089\u308c\u307e\u305b\u3093\u3002\u3059\u3079\u3066\u306e Chrome \u30a6\u30a3\u30f3\u30c9\u30a6\uff08\u4ed6\u306e Chrome \u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u3092\u542b\u3080\uff09\u3092\u7d42\u4e86\u3057\u3066\u304b\u3089\u3001\u30a4\u30f3\u30b9\u30c8\u30fc\u30e9\u30fc\u3092\u518d\u5b9f\u884c\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "Installed": "\u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u6e08\u307f: {0}",
    "NeedsAdmin": "Chrome \u306f\u3059\u3079\u3066\u306e\u30e6\u30fc\u30b6\u30fc\u5411\u3051\u306b\u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u3055\u308c\u3066\u3044\u307e\u3059\u3002Windows \u304c\u7ba1\u7406\u8005\u6a29\u9650\u3092\u8981\u6c42\u3057\u307e\u3059\u3002",
    "ElevatedFailed": "\u7ba1\u7406\u8005\u6a29\u9650\u3067\u306e\u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u306b\u5931\u6557\u3057\u307e\u3057\u305f\u3002",
    "Done": "\u5b8c\u4e86\u3057\u307e\u3057\u305f\u3002Chrome \u3092\u8d77\u52d5\u3057\u3001ArborTab \u306e\u8a2d\u5b9a\u30da\u30fc\u30b8\u306b\u300c\u63a5\u7d9a\u6e08\u307f\u300d\u3068\u8868\u793a\u3055\u308c\u308b\u3053\u3068\u3092\u78ba\u8a8d\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "RefuseOverwrite": "{0} \u306f\u65e2\u306b\u5b58\u5728\u3057\u3001ArborTab \u306e\u30d5\u30a1\u30a4\u30eb\u3067\u306f\u306a\u3044\u305f\u3081\u4e0a\u66f8\u304d\u3057\u307e\u305b\u3093\u3002"
  },
  "ko": {
    "LookingUp": "\ucd5c\uc2e0 ArborTab \ub9b4\ub9ac\uc2a4\ub97c \ud655\uc778\ud558\ub294 \uc911...",
    "ReleaseNoPackage": "\ub9b4\ub9ac\uc2a4 {0}\uc5d0 \ub124\uc774\ud2f0\ube0c \ud328\ud0a4\uc9c0\uac00 \uc5c6\uc2b5\ub2c8\ub2e4.",
    "Downloading": "{0} \ub2e4\uc6b4\ub85c\ub4dc \uc911...",
    "ChromeRunningNonInteractive": "Chrome\uc774 {0}\uc5d0\uc11c \uc2e4\ud589 \uc911\uc785\ub2c8\ub2e4. \uc644\uc804\ud788 \uc885\ub8cc\ud55c \ud6c4 \uc124\uce58 \ud504\ub85c\uadf8\ub7a8\uc744 \ub2e4\uc2dc \uc2e4\ud589\ud558\uc138\uc694.",
    "ChromeRunning": "Chrome\uc774 {0}\uc5d0\uc11c \uc2e4\ud589 \uc911\uc785\ub2c8\ub2e4.",
    "CloseChromePrompt": "\uacbd\uace0: Enter \ud0a4\ub97c \ub204\ub974\uba74 Chrome\uc774 \uc790\ub3d9\uc73c\ub85c \uc885\ub8cc\ub429\ub2c8\ub2e4. Chrome\uc5d0\uc11c \uc800\uc7a5\ud558\uc9c0 \uc54a\uc740 \uc791\uc5c5\uc774 \uc190\uc2e4\ub420 \uc218 \uc788\uc2b5\ub2c8\ub2e4.",
    "ChromeCloseFailed": "Chrome\uc744 \uc790\ub3d9\uc73c\ub85c \uc885\ub8cc\ud558\uc9c0 \ubabb\ud588\uc2b5\ub2c8\ub2e4. \uc9c1\uc811 \uc885\ub8cc\ud55c \ud6c4 \uc124\uce58 \ud504\ub85c\uadf8\ub7a8\uc744 \ub2e4\uc2dc \uc2e4\ud589\ud558\uc138\uc694.",
    "NotArborTabBuild": "{0}\uc740(\ub294) ArborTab \ube4c\ub4dc\uac00 \uc544\ub2d9\ub2c8\ub2e4.",
    "NoChromeFound": "Chrome \uc124\uce58\ub97c \ucc3e\uc744 \uc218 \uc5c6\uc2b5\ub2c8\ub2e4. -ChromeDir <chrome.exe\uac00 \uc788\ub294 \ud3f4\ub354>\ub97c \uc9c0\uc815\ud558\uc138\uc694.",
    "InstallingFor": "ArborTab \ub124\uc774\ud2f0\ube0c \ubaa8\ub4c8 {0} \uc124\uce58 \ub300\uc0c1:",
    "CannotReplaceBridge": "{0}\\arbortab-bridge.exe\ub97c \uad50\uccb4\ud560 \uc218 \uc5c6\uc2b5\ub2c8\ub2e4. \ubaa8\ub4e0 Chrome \ucc3d\uacfc \ub2e4\ub978 Chrome \uc124\uce58\ub97c \uc885\ub8cc\ud55c \ud6c4 \uc124\uce58 \ud504\ub85c\uadf8\ub7a8\uc744 \ub2e4\uc2dc \uc2e4\ud589\ud558\uc138\uc694.",
    "Installed": "\uc124\uce58\ub428: {0}",
    "NeedsAdmin": "Chrome\uc774 \ubaa8\ub4e0 \uc0ac\uc6a9\uc790\uc6a9\uc73c\ub85c \uc124\uce58\ub418\uc5b4 \uc788\uc2b5\ub2c8\ub2e4. Windows\uc5d0\uc11c \uad00\ub9ac\uc790 \uad8c\ud55c\uc744 \uc694\uccad\ud569\ub2c8\ub2e4.",
    "ElevatedFailed": "\uad00\ub9ac\uc790 \uad8c\ud55c\uc73c\ub85c \uc2e4\ud589\ud55c \uc124\uce58 \ud504\ub85c\uadf8\ub7a8\uc774 \uc2e4\ud328\ud588\uc2b5\ub2c8\ub2e4.",
    "Done": "\uc644\ub8cc\ub418\uc5c8\uc2b5\ub2c8\ub2e4. Chrome\uc744 \uc2dc\uc791\ud558\uba74 ArborTab \uc124\uc815 \ud398\uc774\uc9c0\uc5d0 \"\uc5f0\uacb0\ub428\"\uc774 \ud45c\uc2dc\ub418\uc5b4\uc57c \ud569\ub2c8\ub2e4.",
    "RefuseOverwrite": "{0}\uc774(\uac00) \uc774\ubbf8 \uc874\uc7ac\ud558\uba70 ArborTab \ud30c\uc77c\uc774 \uc544\ub2c8\ubbc0\ub85c \ub36e\uc5b4\uc4f0\uc9c0 \uc54a\uc2b5\ub2c8\ub2e4."
  },
  "zh_CN": {
    "LookingUp": "\u6b63\u5728\u67e5\u627e\u6700\u65b0\u7684 ArborTab \u7248\u672c...",
    "ReleaseNoPackage": "\u7248\u672c {0} \u6ca1\u6709\u539f\u751f\u6a21\u5757\u5b89\u88c5\u5305\u3002",
    "Downloading": "\u6b63\u5728\u4e0b\u8f7d {0}...",
    "ChromeRunningNonInteractive": "Chrome \u6b63\u4ece {0} \u8fd0\u884c\uff1b\u8bf7\u5c06\u5176\u5b8c\u5168\u9000\u51fa\uff0c\u7136\u540e\u91cd\u65b0\u8fd0\u884c\u5b89\u88c5\u7a0b\u5e8f\u3002",
    "ChromeRunning": "Chrome \u6b63\u4ece {0} \u8fd0\u884c\u3002",
    "CloseChromePrompt": "\u8b66\u544a\uff1a\u6309 Enter \u952e\u540e\u5c06\u81ea\u52a8\u5173\u95ed Chrome\u3002Chrome \u4e2d\u672a\u4fdd\u5b58\u7684\u5185\u5bb9\u53ef\u80fd\u4f1a\u4e22\u5931\u3002",
    "ChromeCloseFailed": "\u65e0\u6cd5\u81ea\u52a8\u5173\u95ed Chrome\u3002\u8bf7\u624b\u52a8\u9000\u51fa Chrome\uff0c\u7136\u540e\u91cd\u65b0\u8fd0\u884c\u5b89\u88c5\u7a0b\u5e8f\u3002",
    "NotArborTabBuild": "{0} \u4e0d\u662f ArborTab \u6784\u5efa\u3002",
    "NoChromeFound": "\u672a\u627e\u5230 Chrome \u5b89\u88c5\u3002\u8bf7\u4f20\u5165 -ChromeDir <\u5305\u542b chrome.exe \u7684\u6587\u4ef6\u5939>\u3002",
    "InstallingFor": "\u6b63\u5728\u4e3a\u4ee5\u4e0b\u4f4d\u7f6e\u5b89\u88c5 ArborTab \u539f\u751f\u6a21\u5757 {0}\uff1a",
    "CannotReplaceBridge": "\u65e0\u6cd5\u66ff\u6362 {0}\\arbortab-bridge.exe\uff1b\u8bf7\u9000\u51fa\u6240\u6709 Chrome \u7a97\u53e3\uff08\u5305\u62ec\u5176\u4ed6 Chrome \u5b89\u88c5\uff09\uff0c\u7136\u540e\u91cd\u65b0\u8fd0\u884c\u5b89\u88c5\u7a0b\u5e8f\u3002",
    "Installed": "\u5df2\u5b89\u88c5\uff1a{0}",
    "NeedsAdmin": "Chrome \u662f\u4e3a\u6240\u6709\u7528\u6237\u5b89\u88c5\u7684\uff1bWindows \u5c06\u8bf7\u6c42\u7ba1\u7406\u5458\u6743\u9650\u3002",
    "ElevatedFailed": "\u4ee5\u7ba1\u7406\u5458\u6743\u9650\u8fd0\u884c\u7684\u5b89\u88c5\u7a0b\u5e8f\u5931\u8d25\u3002",
    "Done": "\u5b8c\u6210\u3002\u8bf7\u542f\u52a8 Chrome\uff1bArborTab \u8bbe\u7f6e\u9875\u5e94\u663e\u793a\u201c\u5df2\u8fde\u63a5\u201d\u3002",
    "RefuseOverwrite": "{0} \u5df2\u5b58\u5728\u4e14\u4e0d\u5c5e\u4e8e ArborTab\uff1b\u62d2\u7edd\u8986\u76d6\u3002"
  },
  "zh_TW": {
    "LookingUp": "\u6b63\u5728\u67e5\u8a62\u6700\u65b0\u7684 ArborTab \u7248\u672c...",
    "ReleaseNoPackage": "\u7248\u672c {0} \u6c92\u6709\u539f\u751f\u6a21\u7d44\u5b89\u88dd\u5957\u4ef6\u3002",
    "Downloading": "\u6b63\u5728\u4e0b\u8f09 {0}...",
    "ChromeRunningNonInteractive": "Chrome \u6b63\u5f9e {0} \u57f7\u884c\uff1b\u8acb\u5c07\u5176\u5b8c\u5168\u7d50\u675f\uff0c\u7136\u5f8c\u91cd\u65b0\u57f7\u884c\u5b89\u88dd\u7a0b\u5f0f\u3002",
    "ChromeRunning": "Chrome \u6b63\u5f9e {0} \u57f7\u884c\u3002",
    "CloseChromePrompt": "\u8b66\u544a\uff1a\u6309 Enter \u9375\u5f8c\u5c07\u81ea\u52d5\u95dc\u9589 Chrome\u3002Chrome \u4e2d\u5c1a\u672a\u5132\u5b58\u7684\u5167\u5bb9\u53ef\u80fd\u6703\u907a\u5931\u3002",
    "ChromeCloseFailed": "\u7121\u6cd5\u81ea\u52d5\u95dc\u9589 Chrome\u3002\u8acb\u624b\u52d5\u7d50\u675f Chrome\uff0c\u7136\u5f8c\u91cd\u65b0\u57f7\u884c\u5b89\u88dd\u7a0b\u5f0f\u3002",
    "NotArborTabBuild": "{0} \u4e0d\u662f ArborTab \u7d44\u5efa\u3002",
    "NoChromeFound": "\u627e\u4e0d\u5230 Chrome \u5b89\u88dd\u3002\u8acb\u50b3\u5165 -ChromeDir <\u5305\u542b chrome.exe \u7684\u8cc7\u6599\u593e>\u3002",
    "InstallingFor": "\u6b63\u5728\u70ba\u4e0b\u5217\u4f4d\u7f6e\u5b89\u88dd ArborTab \u539f\u751f\u6a21\u7d44 {0}\uff1a",
    "CannotReplaceBridge": "\u7121\u6cd5\u53d6\u4ee3 {0}\\arbortab-bridge.exe\uff1b\u8acb\u7d50\u675f\u6240\u6709 Chrome \u8996\u7a97\uff08\u5305\u62ec\u5176\u4ed6 Chrome \u5b89\u88dd\uff09\uff0c\u7136\u5f8c\u91cd\u65b0\u57f7\u884c\u5b89\u88dd\u7a0b\u5f0f\u3002",
    "Installed": "\u5df2\u5b89\u88dd\uff1a{0}",
    "NeedsAdmin": "Chrome \u662f\u70ba\u6240\u6709\u4f7f\u7528\u8005\u5b89\u88dd\u7684\uff1bWindows \u5c07\u8981\u6c42\u7cfb\u7d71\u7ba1\u7406\u54e1\u6b0a\u9650\u3002",
    "ElevatedFailed": "\u4ee5\u7cfb\u7d71\u7ba1\u7406\u54e1\u6b0a\u9650\u57f7\u884c\u7684\u5b89\u88dd\u7a0b\u5f0f\u5931\u6557\u3002",
    "Done": "\u5b8c\u6210\u3002\u8acb\u555f\u52d5 Chrome\uff1bArborTab \u8a2d\u5b9a\u9801\u61c9\u986f\u793a\u300c\u5df2\u9023\u7dda\u300d\u3002",
    "RefuseOverwrite": "{0} \u5df2\u5b58\u5728\u4e14\u4e0d\u5c6c\u65bc ArborTab\uff1b\u62d2\u7d55\u8986\u5beb\u3002"
  }
}
'@ | ConvertFrom-Json

function Resolve-Language([string]$requested) {
  if (-not $requested) { $requested = $env:ARBORTAB_LANG }
  if (-not $requested) { $requested = [Globalization.CultureInfo]::CurrentUICulture.Name }
  $normalized = $requested.Replace('_', '-').ToLowerInvariant()
  if ($normalized -match '^zh-(tw|hk|mo|hant)(-|$)') { return 'zh_TW' }
  if ($normalized -match '^zh') { return 'zh_CN' }
  foreach ($code in @('de', 'en', 'es', 'fr', 'ja', 'ko')) {
    if ($normalized -eq $code -or $normalized.StartsWith("$code-")) { return $code }
  }
  return 'en'
}

$Language = Resolve-Language $Language

function Msg([string]$key, [object[]]$arguments) {
  $locale = $MessageCatalog.PSObject.Properties[$Language].Value
  $property = $locale.PSObject.Properties[$key]
  if (-not $property) { throw "Missing localized message: $Language/$key" }
  $text = [string]$property.Value
  if ($arguments -and $arguments.Count -gt 0) {
    return [string]::Format([Globalization.CultureInfo]::CurrentCulture, $text, $arguments)
  }
  return $text
}
$Repo = 'EvATive7/chrome-plugin-arbortab'
# `irm | iex` cannot pass parameters: a portable Chrome is selected through the environment.
if (-not $ChromeDir -and $env:ARBORTAB_CHROME_DIR) { $ChromeDir = $env:ARBORTAB_CHROME_DIR }
$ScriptPath = $MyInvocation.MyCommand.Path

if (-not $ScriptPath -or -not (Test-Path (Join-Path (Split-Path -Parent $ScriptPath) 'version.dll'))) {
  # Bootstrap: fetch the native package of the latest release and run the copy inside it.
  # ARBORTAB_PACKAGE (a local zip) replaces the download for testing.
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor
    [Net.SecurityProtocolType]::Tls12
  $work = Join-Path $env:TEMP ("arbortab-install-" + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force -Path $work | Out-Null
  $zip = Join-Path $work 'native.zip'
  if ($env:ARBORTAB_PACKAGE) {
    Copy-Item -LiteralPath $env:ARBORTAB_PACKAGE -Destination $zip
  } else {
    Write-Host (Msg 'LookingUp')
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -UseBasicParsing
    $asset = $release.assets | Where-Object { $_.name -like 'arbortab-native-*-win64.zip' } | Select-Object -First 1
    if (-not $asset) { throw (Msg 'ReleaseNoPackage' @($release.tag_name)) }
    Write-Host (Msg 'Downloading' @($asset.name))
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing
  }
  Expand-Archive -LiteralPath $zip -DestinationPath $work -Force
  Get-ChildItem -LiteralPath $work -File | Unblock-File
  $arguments = @{}
  if ($ChromeDir) { $arguments.ChromeDir = $ChromeDir }
  $arguments.Language = $Language
  if ($Yes) { $arguments.Yes = $true }
  if ($SkipBridge) { $arguments.SkipBridge = $true }
  & (Join-Path $work 'install.ps1') @arguments
  return
}

$here = Split-Path -Parent $ScriptPath
$dll = Join-Path $here 'version.dll'
$dataDir = Join-Path $env:LOCALAPPDATA 'ArborTab'
$record = Join-Path $dataDir 'install.json'
$bridgeDir = Join-Path $dataDir 'bridge'
$hostKey = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.arbortab.bridge'

function Test-Writable([string]$dir) {
  $probe = Join-Path $dir ".arbortab-write-test-$PID"
  try {
    [IO.File]::WriteAllText($probe, '')
    Remove-Item -LiteralPath $probe -Force
    return $true
  } catch {
    return $false
  }
}

function Test-Admin {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  return (New-Object Security.Principal.WindowsPrincipal $identity).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-ProductName([string]$path) {
  return (Get-Item -LiteralPath $path).VersionInfo.ProductName
}

function Find-ChromeDirs {
  $candidates = @(
    (Join-Path $env:ProgramFiles 'Google\Chrome\Application'),
    (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application'),
    (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application')
  )
  return $candidates | Where-Object { $_ -and (Test-Path (Join-Path $_ 'chrome.exe')) } | Select-Object -Unique
}

function Get-ChromeProcesses([string]$chrome) {
  return @(Get-Process chrome -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $chrome })
}

function Stop-ChromeProcesses([string]$chrome) {
  $running = @(Get-ChromeProcesses $chrome)
  $deadline = [DateTime]::UtcNow.AddSeconds(5)
  while ($running.Count -gt 0 -and [DateTime]::UtcNow -lt $deadline) {
    foreach ($process in $running) {
      if ($process.MainWindowHandle -ne 0) { [void]$process.CloseMainWindow() }
    }
    Start-Sleep -Milliseconds 200
    $running = @(Get-ChromeProcesses $chrome)
  }
  if ($running.Count -gt 0) {
    $running | Stop-Process -Force -ErrorAction SilentlyContinue
  }

  $deadline = [DateTime]::UtcNow.AddSeconds(5)
  $running = @(Get-ChromeProcesses $chrome)
  while ($running.Count -gt 0 -and [DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 200
    $running = @(Get-ChromeProcesses $chrome)
  }
  if ($running.Count -gt 0) { throw (Msg 'ChromeCloseFailed') }
}

function Ensure-ChromeClosed([string]$dir) {
  $chrome = Join-Path $dir 'chrome.exe'
  if (@(Get-ChromeProcesses $chrome).Count -eq 0) { return }
  if ($Yes) { throw (Msg 'ChromeRunningNonInteractive' @($dir)) }
  Write-Host (Msg 'ChromeRunning' @($dir)) -ForegroundColor Red
  Write-Host (Msg 'CloseChromePrompt') -ForegroundColor Red
  [void](Read-Host)
  Stop-ChromeProcesses $chrome
}

if ((Get-ProductName $dll) -ne 'ArborTab') { throw (Msg 'NotArborTabBuild' @($dll)) }
if ($ChromeDir) {
  $targets = @($ChromeDir)
} else {
  $targets = @(Find-ChromeDirs)
}
if ($targets.Count -eq 0) { throw (Msg 'NoChromeFound') }

Write-Host (Msg 'InstallingFor' @((Get-Item $dll).VersionInfo.ProductVersion)) -ForegroundColor Green
$targets | ForEach-Object { Write-Host "  $_" }

# Chrome must be closed before anything else, while this console can still ask the user.
foreach ($dir in $targets) { Ensure-ChromeClosed $dir }

# The bridge is per user (HKCU + LOCALAPPDATA), so it is installed before any elevation, as the
# user who runs Chrome.
if (-not $SkipBridge) {
  $bridge = Join-Path $here 'arbortab-bridge.exe'
  if ((Get-ProductName $bridge) -ne 'ArborTab') { throw (Msg 'NotArborTabBuild' @($bridge)) }
  New-Item -ItemType Directory -Force -Path $bridgeDir | Out-Null
  try {
    Copy-Item -LiteralPath $bridge, (Join-Path $here 'com.arbortab.bridge.json') -Destination $bridgeDir -Force
  } catch {
    throw (Msg 'CannotReplaceBridge' @($bridgeDir))
  }
  Get-ChildItem -LiteralPath $bridgeDir -File | Unblock-File
  New-Item -Path $hostKey -Force | Out-Null
  Set-Item -Path $hostKey -Value (Join-Path $bridgeDir 'com.arbortab.bridge.json')
  Write-Host "  $(Msg 'Installed' @((Join-Path $bridgeDir 'arbortab-bridge.exe')))" -ForegroundColor Green
}

# Folders that are not writable (Program Files) need elevation: re-run this file elevated.
$needsAdmin = $targets | Where-Object { -not (Test-Writable $_) }
if ($needsAdmin -and -not (Test-Admin)) {
  Write-Host (Msg 'NeedsAdmin')
  $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"", '-Yes', '-SkipBridge', '-Language', "`"$Language`"")
  if ($ChromeDir) { $arguments += @('-ChromeDir', "`"$ChromeDir`"") }
  $process = Start-Process powershell -Verb RunAs -ArgumentList $arguments -Wait -PassThru
  if ($process.ExitCode -ne 0) { throw (Msg 'ElevatedFailed') }
  Write-Host (Msg 'Done') -ForegroundColor Green
  exit 0
}

foreach ($dir in $targets) {
  $target = Join-Path $dir 'version.dll'
  if ((Test-Path $target) -and (Get-ProductName $target) -ne 'ArborTab') {
    throw (Msg 'RefuseOverwrite' @($target))
  }
  Copy-Item -LiteralPath $dll -Destination $target -Force
  Unblock-File -LiteralPath $target
  Write-Host "  $(Msg 'Installed' @($target))" -ForegroundColor Green
}

New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
$installed = @()
if (Test-Path $record) {
  $installed = @((Get-Content $record -Raw | ConvertFrom-Json).paths)
}
$installed = @($installed + ($targets | ForEach-Object { Join-Path $_ 'version.dll' }) | Select-Object -Unique)
@{ version = (Get-Item $dll).VersionInfo.ProductVersion; paths = $installed } |
  ConvertTo-Json | Set-Content -Encoding UTF8 $record

Write-Host (Msg 'Done') -ForegroundColor Green
exit 0
