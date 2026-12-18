# Removes the ArborTab native module (version.dll) and the Native Messaging bridge from every
# place install.ps1 put them.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://github.com/EvATive7/chrome-plugin-arbortab/releases/latest/download/uninstall.ps1 | iex"
#   uninstall.cmd                     (double-click, from an unpacked package)
#   powershell -ExecutionPolicy Bypass -File uninstall.ps1 [-Purge] [-Language <tag>] [-Yes]
#
# -Purge also deletes %LOCALAPPDATA%\ArborTab (logs, cached offsets, config.ini).
param(
  [switch]$Purge,
  [string]$Language,  # optional BCP 47 override; otherwise ARBORTAB_LANG or the Windows UI language
  [switch]$Yes,
  [switch]$SkipBridge  # set by the elevated re-run: the bridge belongs to the original user
)

$ErrorActionPreference = 'Stop'
$MessageCatalog = @'
{
  "en": {
    "NotInstalled": "ArborTab native module is not installed.",
    "WillRemove": "Will remove:",
    "BridgeAndRegistration": "{0} (and its Native Messaging registration)",
    "ConfirmTitle": "Confirm removal",
    "ContinuePrompt": "Continue?",
    "ChoiceYes": "&Yes",
    "ChoiceNo": "&No",
    "Cancelled": "Cancelled.",
    "BridgeInUse": "unregistered the bridge; {0} is in use and stays until Chrome exits",
    "Removed": "removed {0}",
    "ChromeRunningNonInteractive": "Chrome is running from {0}; quit it and run the uninstaller again.",
    "CloseChromePrompt": "WARNING: Chrome is running from {0}. Press Enter to close it automatically. Unsaved work in Chrome may be lost.",
    "ChromeCloseFailed": "Chrome could not be closed automatically. Close it manually and run the uninstaller again.",
    "Done": "Done. Chrome is back to its own tab strip after the next start."
  },
  "de": {
    "NotInstalled": "Das ArborTab-Nativmodul ist nicht installiert.",
    "WillRemove": "Folgendes wird entfernt:",
    "BridgeAndRegistration": "{0} (einschlie\u00dflich Native-Messaging-Registrierung)",
    "ConfirmTitle": "Entfernen best\u00e4tigen",
    "ContinuePrompt": "Fortfahren?",
    "ChoiceYes": "&Ja",
    "ChoiceNo": "&Nein",
    "Cancelled": "Abgebrochen.",
    "BridgeInUse": "Bridge wurde deregistriert; {0} wird verwendet und bleibt bestehen, bis Chrome beendet wird",
    "Removed": "entfernt: {0}",
    "ChromeRunningNonInteractive": "Chrome wird aus {0} ausgef\u00fchrt. Beenden Sie Chrome und f\u00fchren Sie das Deinstallationsprogramm erneut aus.",
    "CloseChromePrompt": "WARNUNG: Chrome wird aus {0} ausgef\u00fchrt. Dr\u00fccken Sie die EINGABETASTE, um Chrome automatisch zu schlie\u00dfen. Nicht gespeicherte Arbeit in Chrome kann verloren gehen.",
    "ChromeCloseFailed": "Chrome konnte nicht automatisch geschlossen werden. Schlie\u00dfen Sie Chrome manuell und f\u00fchren Sie das Deinstallationsprogramm erneut aus.",
    "Done": "Fertig. Nach dem n\u00e4chsten Start verwendet Chrome wieder seine eigene Tableiste."
  },
  "es": {
    "NotInstalled": "El m\u00f3dulo nativo de ArborTab no est\u00e1 instalado.",
    "WillRemove": "Se eliminar\u00e1:",
    "BridgeAndRegistration": "{0} (y su registro de Native Messaging)",
    "ConfirmTitle": "Confirmar eliminaci\u00f3n",
    "ContinuePrompt": "\u00bfDesea continuar?",
    "ChoiceYes": "&S\u00ed",
    "ChoiceNo": "&No",
    "Cancelled": "Cancelado.",
    "BridgeInUse": "se anul\u00f3 el registro del puente; {0} est\u00e1 en uso y permanecer\u00e1 hasta que Chrome se cierre",
    "Removed": "eliminado: {0}",
    "ChromeRunningNonInteractive": "Chrome se est\u00e1 ejecutando desde {0}. Ci\u00e9rrelo y vuelva a ejecutar el desinstalador.",
    "CloseChromePrompt": "ADVERTENCIA: Chrome se est\u00e1 ejecutando desde {0}. Pulse Entrar para cerrarlo autom\u00e1ticamente. El trabajo no guardado en Chrome podr\u00eda perderse.",
    "ChromeCloseFailed": "Chrome no se pudo cerrar autom\u00e1ticamente. Ci\u00e9rrelo manualmente y vuelva a ejecutar el desinstalador.",
    "Done": "Listo. Chrome volver\u00e1 a usar su propia barra de pesta\u00f1as despu\u00e9s del pr\u00f3ximo inicio."
  },
  "fr": {
    "NotInstalled": "Le module natif ArborTab n\u2019est pas install\u00e9.",
    "WillRemove": "\u00c9l\u00e9ments \u00e0 supprimer :",
    "BridgeAndRegistration": "{0} (et son inscription Native Messaging)",
    "ConfirmTitle": "Confirmer la suppression",
    "ContinuePrompt": "Continuer ?",
    "ChoiceYes": "&Oui",
    "ChoiceNo": "&Non",
    "Cancelled": "Annul\u00e9.",
    "BridgeInUse": "le pont a \u00e9t\u00e9 d\u00e9sinscrit ; {0} est en cours d\u2019utilisation et restera pr\u00e9sent jusqu\u2019\u00e0 la fermeture de Chrome",
    "Removed": "supprim\u00e9 : {0}",
    "ChromeRunningNonInteractive": "Chrome est en cours d\u2019ex\u00e9cution depuis {0}. Fermez-le puis relancez le programme de d\u00e9sinstallation.",
    "CloseChromePrompt": "AVERTISSEMENT : Chrome est en cours d\u2019ex\u00e9cution depuis {0}. Appuyez sur Entr\u00e9e pour le fermer automatiquement. Les travaux non enregistr\u00e9s dans Chrome risquent d\u2019\u00eatre perdus.",
    "ChromeCloseFailed": "Chrome n\u2019a pas pu \u00eatre ferm\u00e9 automatiquement. Fermez-le manuellement puis relancez le programme de d\u00e9sinstallation.",
    "Done": "Termin\u00e9. Chrome retrouvera sa propre barre d\u2019onglets au prochain d\u00e9marrage."
  },
  "ja": {
    "NotInstalled": "ArborTab \u30cd\u30a4\u30c6\u30a3\u30d6\u30e2\u30b8\u30e5\u30fc\u30eb\u306f\u30a4\u30f3\u30b9\u30c8\u30fc\u30eb\u3055\u308c\u3066\u3044\u307e\u305b\u3093\u3002",
    "WillRemove": "\u6b21\u306e\u9805\u76ee\u3092\u524a\u9664\u3057\u307e\u3059:",
    "BridgeAndRegistration": "{0}\uff08Native Messaging \u306e\u767b\u9332\u3092\u542b\u3080\uff09",
    "ConfirmTitle": "\u524a\u9664\u306e\u78ba\u8a8d",
    "ContinuePrompt": "\u7d9a\u884c\u3057\u307e\u3059\u304b?",
    "ChoiceYes": "&\u306f\u3044",
    "ChoiceNo": "&\u3044\u3044\u3048",
    "Cancelled": "\u30ad\u30e3\u30f3\u30bb\u30eb\u3057\u307e\u3057\u305f\u3002",
    "BridgeInUse": "\u30d6\u30ea\u30c3\u30b8\u306e\u767b\u9332\u3092\u89e3\u9664\u3057\u307e\u3057\u305f\u3002{0} \u306f\u4f7f\u7528\u4e2d\u306e\u305f\u3081\u3001Chrome \u304c\u7d42\u4e86\u3059\u308b\u307e\u3067\u6b8b\u308a\u307e\u3059",
    "Removed": "\u524a\u9664\u6e08\u307f: {0}",
    "ChromeRunningNonInteractive": "Chrome \u306f {0} \u304b\u3089\u5b9f\u884c\u4e2d\u3067\u3059\u3002\u7d42\u4e86\u3057\u3066\u304b\u3089\u30a2\u30f3\u30a4\u30f3\u30b9\u30c8\u30fc\u30e9\u30fc\u3092\u518d\u5b9f\u884c\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "CloseChromePrompt": "\u8b66\u544a: Chrome \u306f {0} \u304b\u3089\u5b9f\u884c\u4e2d\u3067\u3059\u3002Enter \u30ad\u30fc\u3092\u62bc\u3059\u3068\u81ea\u52d5\u7684\u306b\u7d42\u4e86\u3057\u307e\u3059\u3002Chrome \u306e\u672a\u4fdd\u5b58\u306e\u4f5c\u696d\u304c\u5931\u308f\u308c\u308b\u53ef\u80fd\u6027\u304c\u3042\u308a\u307e\u3059\u3002",
    "ChromeCloseFailed": "Chrome \u3092\u81ea\u52d5\u7684\u306b\u7d42\u4e86\u3067\u304d\u307e\u305b\u3093\u3067\u3057\u305f\u3002\u624b\u52d5\u3067\u7d42\u4e86\u3057\u3066\u304b\u3089\u30a2\u30f3\u30a4\u30f3\u30b9\u30c8\u30fc\u30e9\u30fc\u3092\u518d\u5b9f\u884c\u3057\u3066\u304f\u3060\u3055\u3044\u3002",
    "Done": "\u5b8c\u4e86\u3057\u307e\u3057\u305f\u3002\u6b21\u56de\u8d77\u52d5\u5f8c\u3001Chrome \u306f\u6a19\u6e96\u306e\u30bf\u30d6\u30d0\u30fc\u306b\u623b\u308a\u307e\u3059\u3002"
  },
  "ko": {
    "NotInstalled": "ArborTab \ub124\uc774\ud2f0\ube0c \ubaa8\ub4c8\uc774 \uc124\uce58\ub418\uc5b4 \uc788\uc9c0 \uc54a\uc2b5\ub2c8\ub2e4.",
    "WillRemove": "\ub2e4\uc74c \ud56d\ubaa9\uc744 \uc81c\uac70\ud569\ub2c8\ub2e4:",
    "BridgeAndRegistration": "{0}(Native Messaging \ub4f1\ub85d \ud3ec\ud568)",
    "ConfirmTitle": "\uc81c\uac70 \ud655\uc778",
    "ContinuePrompt": "\uacc4\uc18d\ud558\uc2dc\uaca0\uc2b5\ub2c8\uae4c?",
    "ChoiceYes": "&\uc608",
    "ChoiceNo": "&\uc544\ub2c8\uc694",
    "Cancelled": "\ucde8\uc18c\ub418\uc5c8\uc2b5\ub2c8\ub2e4.",
    "BridgeInUse": "\ube0c\ub9ac\uc9c0 \ub4f1\ub85d\uc744 \ud574\uc81c\ud588\uc2b5\ub2c8\ub2e4. {0}\uc740(\ub294) \uc0ac\uc6a9 \uc911\uc774\ubbc0\ub85c Chrome\uc774 \uc885\ub8cc\ub420 \ub54c\uae4c\uc9c0 \uc720\uc9c0\ub429\ub2c8\ub2e4",
    "Removed": "\uc81c\uac70\ub428: {0}",
    "ChromeRunningNonInteractive": "Chrome\uc774 {0}\uc5d0\uc11c \uc2e4\ud589 \uc911\uc785\ub2c8\ub2e4. \uc885\ub8cc\ud55c \ud6c4 \uc81c\uac70 \ud504\ub85c\uadf8\ub7a8\uc744 \ub2e4\uc2dc \uc2e4\ud589\ud558\uc138\uc694.",
    "CloseChromePrompt": "\uacbd\uace0: Chrome\uc774 {0}\uc5d0\uc11c \uc2e4\ud589 \uc911\uc785\ub2c8\ub2e4. Enter \ud0a4\ub97c \ub204\ub974\uba74 \uc790\ub3d9\uc73c\ub85c \uc885\ub8cc\ub429\ub2c8\ub2e4. Chrome\uc5d0\uc11c \uc800\uc7a5\ud558\uc9c0 \uc54a\uc740 \uc791\uc5c5\uc774 \uc190\uc2e4\ub420 \uc218 \uc788\uc2b5\ub2c8\ub2e4.",
    "ChromeCloseFailed": "Chrome\uc744 \uc790\ub3d9\uc73c\ub85c \uc885\ub8cc\ud558\uc9c0 \ubabb\ud588\uc2b5\ub2c8\ub2e4. \uc9c1\uc811 \uc885\ub8cc\ud55c \ud6c4 \uc81c\uac70 \ud504\ub85c\uadf8\ub7a8\uc744 \ub2e4\uc2dc \uc2e4\ud589\ud558\uc138\uc694.",
    "Done": "\uc644\ub8cc\ub418\uc5c8\uc2b5\ub2c8\ub2e4. \ub2e4\uc74c\uc5d0 \uc2dc\uc791\ud558\uba74 Chrome\uc774 \uae30\ubcf8 \ud0ed \ud45c\uc2dc\uc904\ub85c \ub3cc\uc544\uac11\ub2c8\ub2e4."
  },
  "zh_CN": {
    "NotInstalled": "\u5c1a\u672a\u5b89\u88c5 ArborTab \u539f\u751f\u6a21\u5757\u3002",
    "WillRemove": "\u5c06\u79fb\u9664\uff1a",
    "BridgeAndRegistration": "{0}\uff08\u53ca\u5176\u539f\u751f\u6d88\u606f\u6ce8\u518c\u9879\uff09",
    "ConfirmTitle": "\u786e\u8ba4\u79fb\u9664",
    "ContinuePrompt": "\u662f\u5426\u7ee7\u7eed\uff1f",
    "ChoiceYes": "&\u662f",
    "ChoiceNo": "&\u5426",
    "Cancelled": "\u5df2\u53d6\u6d88\u3002",
    "BridgeInUse": "\u5df2\u6ce8\u9500\u6865\u63a5\u7a0b\u5e8f\uff1b{0} \u6b63\u5728\u4f7f\u7528\uff0c\u5c06\u4fdd\u7559\u5230 Chrome \u9000\u51fa",
    "Removed": "\u5df2\u79fb\u9664\uff1a{0}",
    "ChromeRunningNonInteractive": "Chrome \u6b63\u4ece {0} \u8fd0\u884c\uff1b\u8bf7\u9000\u51fa\u540e\u91cd\u65b0\u8fd0\u884c\u5378\u8f7d\u7a0b\u5e8f\u3002",
    "CloseChromePrompt": "\u8b66\u544a\uff1aChrome \u6b63\u4ece {0} \u8fd0\u884c\u3002\u6309 Enter \u952e\u540e\u5c06\u81ea\u52a8\u5173\u95ed Chrome\uff0c\u672a\u4fdd\u5b58\u7684\u5185\u5bb9\u53ef\u80fd\u4f1a\u4e22\u5931\u3002",
    "ChromeCloseFailed": "\u65e0\u6cd5\u81ea\u52a8\u5173\u95ed Chrome\u3002\u8bf7\u624b\u52a8\u9000\u51fa Chrome\uff0c\u7136\u540e\u91cd\u65b0\u8fd0\u884c\u5378\u8f7d\u7a0b\u5e8f\u3002",
    "Done": "\u5b8c\u6210\u3002\u4e0b\u6b21\u542f\u52a8\u540e\uff0cChrome \u5c06\u6062\u590d\u4f7f\u7528\u81ea\u8eab\u7684\u6807\u7b7e\u680f\u3002"
  },
  "zh_TW": {
    "NotInstalled": "\u5c1a\u672a\u5b89\u88dd ArborTab \u539f\u751f\u6a21\u7d44\u3002",
    "WillRemove": "\u5c07\u79fb\u9664\uff1a",
    "BridgeAndRegistration": "{0}\uff08\u53ca\u5176\u539f\u751f\u8a0a\u606f\u8a3b\u518a\u9805\u76ee\uff09",
    "ConfirmTitle": "\u78ba\u8a8d\u79fb\u9664",
    "ContinuePrompt": "\u662f\u5426\u7e7c\u7e8c\uff1f",
    "ChoiceYes": "&\u662f",
    "ChoiceNo": "&\u5426",
    "Cancelled": "\u5df2\u53d6\u6d88\u3002",
    "BridgeInUse": "\u5df2\u53d6\u6d88\u8a3b\u518a\u6a4b\u63a5\u7a0b\u5f0f\uff1b{0} \u6b63\u5728\u4f7f\u7528\uff0c\u5c07\u4fdd\u7559\u5230 Chrome \u7d50\u675f",
    "Removed": "\u5df2\u79fb\u9664\uff1a{0}",
    "ChromeRunningNonInteractive": "Chrome \u6b63\u5f9e {0} \u57f7\u884c\uff1b\u8acb\u7d50\u675f\u5f8c\u91cd\u65b0\u57f7\u884c\u89e3\u9664\u5b89\u88dd\u7a0b\u5f0f\u3002",
    "CloseChromePrompt": "\u8b66\u544a\uff1aChrome \u6b63\u5f9e {0} \u57f7\u884c\u3002\u6309 Enter \u9375\u5f8c\u5c07\u81ea\u52d5\u95dc\u9589 Chrome\uff0c\u5c1a\u672a\u5132\u5b58\u7684\u5167\u5bb9\u53ef\u80fd\u6703\u907a\u5931\u3002",
    "ChromeCloseFailed": "\u7121\u6cd5\u81ea\u52d5\u95dc\u9589 Chrome\u3002\u8acb\u624b\u52d5\u7d50\u675f Chrome\uff0c\u7136\u5f8c\u91cd\u65b0\u57f7\u884c\u89e3\u9664\u5b89\u88dd\u7a0b\u5f0f\u3002",
    "Done": "\u5b8c\u6210\u3002\u4e0b\u6b21\u555f\u52d5\u5f8c\uff0cChrome \u5c07\u6062\u5fa9\u4f7f\u7528\u672c\u8eab\u7684\u5206\u9801\u5217\u3002"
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
$ScriptPath = $MyInvocation.MyCommand.Path
if (-not $ScriptPath) {
  # Running from `irm | iex`: elevation needs a file, so save the latest copy and run that.
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor
    [Net.SecurityProtocolType]::Tls12
  $file = Join-Path $env:TEMP ("arbortab-uninstall-" + [Guid]::NewGuid().ToString('N') + '.ps1')
  Invoke-WebRequest -UseBasicParsing -OutFile $file `
    -Uri 'https://github.com/EvATive7/chrome-plugin-arbortab/releases/latest/download/uninstall.ps1'
  $arguments = @{}
  if ($Purge) { $arguments.Purge = $true }
  $arguments.Language = $Language
  if ($Yes) { $arguments.Yes = $true }
  & $file @arguments
  return
}
$dataDir = Join-Path $env:LOCALAPPDATA 'ArborTab'
$record = Join-Path $dataDir 'install.json'
$bridgeDir = Join-Path $dataDir 'bridge'
$hostKey = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\com.arbortab.bridge'
$hasBridge = -not $SkipBridge -and ((Test-Path $hostKey) -or (Test-Path $bridgeDir))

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
  Write-Host (Msg 'CloseChromePrompt' @($dir)) -ForegroundColor Red
  [void](Read-Host)
  Stop-ChromeProcesses $chrome
}

$paths = @()
if (Test-Path $record) {
  $paths = @((Get-Content $record -Raw | ConvertFrom-Json).paths)
}
# Also look in the usual places, in case the record was lost.
foreach ($dir in @(
    (Join-Path $env:ProgramFiles 'Google\Chrome\Application'),
    (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application'),
    (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application'))) {
  if ($dir) { $paths += (Join-Path $dir 'version.dll') }
}
$paths = @($paths | Where-Object { (Test-Path $_) -and (Get-Item $_).VersionInfo.ProductName -eq 'ArborTab' } |
  Select-Object -Unique)

if ($paths.Count -eq 0 -and -not $hasBridge -and -not $Purge) {
  Write-Host (Msg 'NotInstalled')
  exit 0
}
Write-Host (Msg 'WillRemove')
$paths | ForEach-Object { Write-Host "  $_" }
if ($hasBridge) { Write-Host "  $(Msg 'BridgeAndRegistration' @($bridgeDir))" }
if ($Purge) { Write-Host "  $dataDir" }
if (-not $Yes) {
  $choices = @(
    (New-Object System.Management.Automation.Host.ChoiceDescription (Msg 'ChoiceYes')),
    (New-Object System.Management.Automation.Host.ChoiceDescription (Msg 'ChoiceNo'))
  )
  if ($Host.UI.PromptForChoice((Msg 'ConfirmTitle'), (Msg 'ContinuePrompt'), $choices, 1) -ne 0) {
    Write-Host (Msg 'Cancelled')
    exit 1
  }
}

# Close Chrome while this console can still warn the user. This also releases the bridge before
# its per-user files and registration are removed.
foreach ($path in $paths) { Ensure-ChromeClosed (Split-Path -Parent $path) }

# Per user, so remove the bridge before any elevation.
if ($hasBridge) {
  Remove-Item -Path $hostKey -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $bridgeDir -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path $bridgeDir) {
    Write-Host "  $(Msg 'BridgeInUse' @($bridgeDir))" -ForegroundColor Yellow
  } else {
    Write-Host "  $(Msg 'Removed' @($bridgeDir))" -ForegroundColor Green
  }
}

$needsAdmin = $paths | Where-Object { -not (Test-Writable (Split-Path -Parent $_)) }
if ($needsAdmin -and -not (Test-Admin)) {
  $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"", '-Yes', '-SkipBridge', '-Language', "`"$Language`"")
  if ($Purge) { $arguments += '-Purge' }
  $process = Start-Process powershell -Verb RunAs -ArgumentList $arguments -Wait -PassThru
  exit $process.ExitCode
}

foreach ($path in $paths) {
  Remove-Item -LiteralPath $path -Force
  Write-Host "  $(Msg 'Removed' @($path))" -ForegroundColor Green
}
if ($Purge) {
  Remove-Item -LiteralPath $dataDir -Recurse -Force -ErrorAction SilentlyContinue
} elseif (Test-Path $record) {
  Remove-Item -LiteralPath $record -Force
}
Write-Host (Msg 'Done') -ForegroundColor Green
exit 0
