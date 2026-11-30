// SPDX-License-Identifier: MIT
import Foundation

/// Guiones de PowerShell que se ejecutan dentro de Windows.
///
/// Se escriben solo con caracteres ASCII y con marca BOM UTF-8 para que
/// Windows PowerShell 5.1 los lea correctamente en cualquier idioma.
///
/// - `firstlogon.ps1`: se ejecuta una vez, en el primer inicio de sesión.
///   Activa el lector de pantalla, instala los controladores virtio,
///   instala NVDA si se eligió, registra el agente y borra los archivos
///   de instalación que contienen la contraseña.
/// - `agent.ps1`: agente ligero que se inicia en cada sesión. Comunica
///   a Umbral el estado de Windows, sincroniza el portapapeles de texto y
///   ejecuta las órdenes de mantenimiento (ampliar C:).
public enum GuestScripts {
    /// Configuración que leen los guiones (sin contraseñas).
    public static func configJSON(for config: VMConfiguration) -> String {
        let obj: [String: Any] = [
            "port": Int(config.bridgePort),
            "token": config.bridgeToken,
            "screenReader": config.screenReader.rawValue,
            "clipboard": config.clipboardSharing,
            "language": config.windowsLanguage
        ]
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    public static let firstLogon = #"""
    # Umbral - primer inicio de sesion
    $ErrorActionPreference = 'Continue'
    $ProgressPreference = 'SilentlyContinue'
    $src = $PSScriptRoot
    $dst = Join-Path $env:ProgramData 'Umbral'
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    Start-Transcript -Path (Join-Path $dst 'firstlogon.log') -Append | Out-Null
    $cfg = Get-Content -Raw -Path (Join-Path $src 'umbral-config.json') | ConvertFrom-Json
    $base = 'http://10.0.2.2:' + $cfg.port
    $headers = @{ 'X-Umbral-Token' = $cfg.token }

    function Send-Status([string]$s) {
      try {
        Invoke-RestMethod -Uri ($base + '/status') -Method Post -Headers $headers -Body $s -ContentType 'text/plain; charset=utf-8' -TimeoutSec 5 -UseBasicParsing | Out-Null
        return $true
      } catch { return $false }
    }

    # 1. Narrador inmediatamente, tambien en la pantalla de inicio de sesion
    $acc = 'Software\Microsoft\Windows NT\CurrentVersion\Accessibility'
    reg.exe add ("HKCU\" + $acc) /v Configuration /t REG_SZ /d narrator /f | Out-Null
    reg.exe add ("HKLM\" + $acc) /v Configuration /t REG_SZ /d narrator /f | Out-Null
    if (-not (Get-Process -Name Narrator -ErrorAction SilentlyContinue)) { Start-Process narrator.exe }

    # 2. Copiar los guiones de Umbral al disco
    Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
    # Los archivos copiados de un CD son de solo lectura: el agente no podria actualizarse
    Get-ChildItem -Path $dst -Recurse -File | ForEach-Object { $_.Attributes = 'Normal' }

    # 3. Ajustes adecuados para una maquina virtual
    powercfg.exe /hibernate off
    powercfg.exe /change standby-timeout-ac 0
    powercfg.exe /change monitor-timeout-ac 0

    # 4. Controladores virtio (red, globo de memoria, serie, aleatorio)
    $virtio = $null
    foreach ($d in (Get-PSDrive -PSProvider FileSystem)) {
      if (Test-Path (Join-Path $d.Root 'NetKVM\w11\ARM64')) { $virtio = $d.Root; break }
    }
    if ($virtio) {
      # Confiar en el editor de los controladores para que no aparezca ningun dialogo
      $cat = Get-ChildItem -Path (Join-Path $virtio 'NetKVM\w11\ARM64') -Filter *.cat | Select-Object -First 1
      if ($cat) {
        $sig = Get-AuthenticodeSignature -FilePath $cat.FullName
        if ($sig.SignerCertificate) {
          $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('TrustedPublisher', 'LocalMachine')
          $store.Open('ReadWrite'); $store.Add($sig.SignerCertificate); $store.Close()
        }
      }
      foreach ($drv in @('NetKVM', 'Balloon', 'vioserial', 'viorng', 'pvpanic')) {
        $path = Join-Path $virtio ($drv + '\w11\ARM64')
        if (Test-Path $path) {
          pnputil.exe /add-driver (Join-Path $path '*.inf') /subdirs /install | Out-Host
        }
      }
    } else {
      Write-Output 'virtio-win no encontrado'
    }

    # 5. Esperar a la red y avisar a Umbral
    $online = $false
    for ($i = 0; $i -lt 90; $i++) {
      if (Send-Status 'drivers-installed') { $online = $true; break }
      Start-Sleep -Seconds 2
    }

    # 6. NVDA (opcional)
    if ($cfg.screenReader -eq 'nvda' -and $online) {
      Send-Status 'nvda-downloading' | Out-Null
      try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $url = $null
        foreach ($check in @('https://api.nvaccess.org/nvdaUpdateCheck', 'https://www.nvaccess.org/nvdaUpdateCheck')) {
          if ($url) { break }
          try {
            $info = Invoke-WebRequest -Uri ($check + '?versionType=stable&version=2019.1&autoCheck=False&x64=True') -UseBasicParsing -TimeoutSec 30
            foreach ($line in ($info.Content -split "`n")) {
              if ($line -match '^launcherUrl:\s*(\S+)') { $url = $Matches[1] }
            }
            if (-not $url -and $info.Content -match '"launcherUrl"\s*:\s*"([^"]+)"') { $url = $Matches[1] }
          } catch {}
        }
        if (-not $url) {
          $page = Invoke-WebRequest -Uri 'https://www.nvaccess.org/download/' -UseBasicParsing -TimeoutSec 30
          if ($page.Content -match '(https://download\.nvaccess\.org/releases/[0-9.]+/nvda_[0-9.]+\.exe)') { $url = $Matches[1] }
        }
        if ($url -and $url.StartsWith('https://')) {
          $exe = Join-Path $dst 'nvda_installer.exe'
          Invoke-WebRequest -Uri $url -OutFile $exe -UseBasicParsing -TimeoutSec 600
          $sig = Get-AuthenticodeSignature -FilePath $exe
          if ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'NV Access') {
            Send-Status 'nvda-installing' | Out-Null
            Start-Process -FilePath $exe -ArgumentList '--install-silent', '--enable-start-on-logon=True' -Wait
            $nvda = @("$env:ProgramFiles\NVDA\nvda.exe", "${env:ProgramFiles(x86)}\NVDA\nvda.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($nvda) {
              Set-ItemProperty -Path ('HKCU:\' + $acc) -Name Configuration -Value '' -ErrorAction SilentlyContinue
              Set-ItemProperty -Path ('HKLM:\' + $acc) -Name Configuration -Value '' -ErrorAction SilentlyContinue
              Stop-Process -Name Narrator -Force -ErrorAction SilentlyContinue
              Start-Process -FilePath $nvda
              Send-Status 'nvda-ready' | Out-Null
            } else { Send-Status 'nvda-failed' | Out-Null }
          } else {
            Send-Status 'nvda-bad-signature' | Out-Null
          }
          Remove-Item -Force $exe -ErrorAction SilentlyContinue
        } else { Send-Status 'nvda-failed' | Out-Null }
      } catch {
        Write-Output $_
        Send-Status 'nvda-failed' | Out-Null
      }
    } elseif ($cfg.screenReader -eq 'nvda') {
      Send-Status 'nvda-failed' | Out-Null
    }

    # 7. Agente de Umbral en cada inicio de sesion (con privilegios elevados,
    #    sin ventana visible)
    $agent = Join-Path $dst 'agent.ps1'
    # La ruta no contiene espacios, asi que no necesita comillas.
    $cmd = 'conhost.exe --headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File ' + $agent
    $user = $env:USERDOMAIN + '\' + $env:USERNAME
    schtasks.exe /Create /TN 'Umbral\Agente' /TR $cmd /SC ONLOGON /RU $user /RL HIGHEST /IT /F | Out-Host
    schtasks.exe /Run /TN 'Umbral\Agente' | Out-Host

    # 8. Borrar los archivos que contienen la contrasena
    foreach ($f in @("$env:WINDIR\Panther\unattend.xml", "$env:WINDIR\Panther\Unattend\unattend.xml", "$env:WINDIR\System32\Sysprep\unattend.xml")) {
      Remove-Item -Force -ErrorAction SilentlyContinue $f
    }
    $wl = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    Set-ItemProperty -Path $wl -Name AutoAdminLogon -Value '0' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path $wl -Name DefaultPassword -ErrorAction SilentlyContinue

    # 9. Listo
    Send-Status 'ready' | Out-Null
    Stop-Transcript | Out-Null
    """#

    /// Versión del agente. Al cambiarla, los agentes antiguos se actualizan
    /// solos en cuanto Umbral se lo indica.
    public static let agentVersion = 5

    public static let agent = #"""
    # Umbral - agente de sesion (version 5)
    param([switch]$Send, [switch]$Open, [switch]$Print, [switch]$OpenLink, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Files)
    $AgentVersion = 5
    $ErrorActionPreference = 'SilentlyContinue'
    $ProgressPreference = 'SilentlyContinue'
    $cfg = Get-Content -Raw -Path (Join-Path $PSScriptRoot 'umbral-config.json') | ConvertFrom-Json
    $base = 'http://10.0.2.2:' + $cfg.port
    $headers = @{ 'X-Umbral-Token' = $cfg.token }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $spanish = ([string]$cfg.language).StartsWith('es')

    function Post([string]$path, [string]$body) {
      try {
        Invoke-RestMethod -Uri ($base + $path) -Method Post -Headers $headers -Body $utf8.GetBytes($body) -ContentType 'text/plain; charset=utf-8' -TimeoutSec 5 -UseBasicParsing | Out-Null
      } catch {}
    }

    # Enviar archivos o carpetas al Mac (menu Enviar a)
    function Send-ToMac([string[]]$paths, [string]$action) {
      foreach ($p in $paths) {
        if (-not $p) { continue }
        $item = Get-Item -LiteralPath $p -Force
        if (-not $item) { continue }
        $file = $item.FullName
        $name = $item.Name
        $tmp = $null
        if ($item.PSIsContainer) {
          $tmp = Join-Path $env:TEMP ('umbral-' + [guid]::NewGuid().ToString() + '.zip')
          Compress-Archive -LiteralPath $file -DestinationPath $tmp -Force
          $file = $tmp
          $name = $name + '.zip'
        }
        $b64 = [Convert]::ToBase64String($utf8.GetBytes($name))
        $uri = $base + '/upload?name=' + [Uri]::EscapeDataString($b64) + '&action=' + $action
        try {
          Invoke-WebRequest -Uri $uri -Method Post -Headers $headers -InFile $file -ContentType 'application/octet-stream' -TimeoutSec 7200 -UseBasicParsing | Out-Null
        } catch { Post '/status' 'send-failed' }
        if ($tmp) { Remove-Item -Force -LiteralPath $tmp }
      }
    }

    # Abrir en el navegador del Mac el enlace copiado en Windows
    if ($OpenLink) {
      $t = ''
      try { $t = [string](Get-Clipboard -Raw) } catch {}
      if ($t -match '(https?://[^\s"<>]+)') {
        Post '/open-url' $Matches[1]
      } else {
        Post '/status' 'no-link'
      }
      exit 0
    }

    if ($Send) {
      $action = 'save'
      if ($Open) { $action = 'open' }
      if ($Print) { $action = 'print' }
      Send-ToMac $Files $action
      exit 0
    }

    # Una sola instancia
    $created = $false
    $mutex = New-Object System.Threading.Mutex($true, 'Global\UmbralAgent', [ref]$created)
    if (-not $created) { exit 0 }

    function Install-SendTo {
      try {
        $sendTo = [Environment]::GetFolderPath('SendTo')
        $sh = New-Object -ComObject WScript.Shell
        $items = @(@('Mac (Umbral)', '-Send'), @('Mac and open it (Umbral)', '-Send -Open'), @('Mac printer (Umbral)', '-Send -Print'))
        if ($spanish) { $items = @(@('Mac (Umbral)', '-Send'), @('Abrir en el Mac (Umbral)', '-Send -Open'), @('Imprimir en el Mac (Umbral)', '-Send -Print')) }
        foreach ($e in $items) {
          $lnk = $sh.CreateShortcut((Join-Path $sendTo ($e[0] + '.lnk')))
          $lnk.TargetPath = (Join-Path $env:WINDIR 'System32\conhost.exe')
          $lnk.Arguments = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File ' + $PSCommandPath + ' ' + $e[1]
          $lnk.WindowStyle = 7
          $lnk.Save()
        }
        # Acceso en el menu Inicio con atajo Control+Alt+Mayusculas+M
        $name = 'Open link on the Mac (Umbral)'
        if ($spanish) { $name = 'Abrir enlace en el Mac (Umbral)' }
        $programs = [Environment]::GetFolderPath('Programs')
        $lnk = $sh.CreateShortcut((Join-Path $programs ($name + '.lnk')))
        $lnk.TargetPath = (Join-Path $env:WINDIR 'System32\conhost.exe')
        $lnk.Arguments = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File ' + $PSCommandPath + ' -OpenLink'
        $lnk.WindowStyle = 7
        $lnk.Hotkey = 'CTRL+ALT+SHIFT+M'
        $lnk.Save()
      } catch {}
    }

    # Portapapeles con imagenes
    $clipApi = $false
    try {
      Add-Type -AssemblyName System.Windows.Forms, System.Drawing
      Add-Type -Namespace Umbral -Name Native -MemberDefinition '[DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();'
      $clipApi = $true
    } catch {}

    function Send-ClipboardImage {
      try {
        $img = [System.Windows.Forms.Clipboard]::GetImage()
        if (-not $img) { return }
        $ms = New-Object System.IO.MemoryStream
        $img.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $img.Dispose()
        $bytes = $ms.ToArray()
        $ms.Dispose()
        if ($bytes.Length -gt 33554432) { return }
        $b64 = [Convert]::ToBase64String($utf8.GetBytes('imagen.png'))
        $uri = $base + '/upload?name=' + [Uri]::EscapeDataString($b64) + '&action=clipboard'
        Invoke-WebRequest -Uri $uri -Method Post -Headers $headers -Body $bytes -ContentType 'application/octet-stream' -TimeoutSec 60 -UseBasicParsing | Out-Null
      } catch {}
    }

    function Receive-ClipboardImage {
      $tmp = Join-Path $env:TEMP ('umbral-clip-' + [guid]::NewGuid().ToString() + '.png')
      try {
        Invoke-WebRequest -Uri ($base + '/clipboard-image') -Headers $headers -OutFile $tmp -TimeoutSec 60 -UseBasicParsing
        $img = [System.Drawing.Image]::FromFile($tmp)
        [System.Windows.Forms.Clipboard]::SetImage($img)
        $img.Dispose()
      } catch {}
      Remove-Item -Force -LiteralPath $tmp
    }

    # Archivos enviados desde el Mac: Escritorio, carpeta "Desde el Mac"
    function Receive-Files($list) {
      $folder = 'From Mac'
      if ($spanish) { $folder = 'Desde el Mac' }
      $dir = Join-Path ([Environment]::GetFolderPath('Desktop')) $folder
      New-Item -ItemType Directory -Force -Path $dir | Out-Null
      foreach ($f in $list) {
        $name = $utf8.GetString([Convert]::FromBase64String($f.name))
        foreach ($c in [IO.Path]::GetInvalidFileNameChars()) { $name = $name.Replace([string]$c, '_') }
        $stem = [IO.Path]::GetFileNameWithoutExtension($name)
        $ext = [IO.Path]::GetExtension($name)
        $target = Join-Path $dir $name
        $n = 2
        while ([IO.File]::Exists($target) -or [IO.Directory]::Exists($target)) {
          $target = Join-Path $dir ($stem + ' (' + $n + ')' + $ext)
          $n++
        }
        $part = Join-Path $dir ('.umbral-' + $f.id + '.part')
        try {
          Invoke-WebRequest -Uri ($base + '/file?id=' + $f.id) -Headers $headers -OutFile $part -TimeoutSec 7200 -UseBasicParsing
          if ((Get-Item -LiteralPath $part -Force).Length -eq [int64]$f.size) {
            [IO.File]::Move($part, $target)
            Post '/file-received' $f.id
            if ($f.run) {
              # Instalador u otro programa enviado para abrirlo en Windows
              try { Start-Process -FilePath $target -WorkingDirectory $dir } catch { Post '/status' 'run-failed' }
            }
          } else {
            Remove-Item -Force -LiteralPath $part
          }
        } catch { Remove-Item -Force -LiteralPath $part }
      }
    }

    # Sustituirse por la version que ofrece Umbral
    function Update-Agent {
      try {
        $new = Join-Path $PSScriptRoot 'agent.new.ps1'
        Invoke-WebRequest -Uri ($base + '/agent') -Headers $headers -OutFile $new -TimeoutSec 30 -UseBasicParsing
        if ((Get-Item -LiteralPath $new).Length -gt 1000) {
          (Get-Item -LiteralPath $PSCommandPath -Force).Attributes = 'Normal'
          Move-Item -Force -LiteralPath $new -Destination $PSCommandPath
          $mutex.ReleaseMutex()
          $mutex.Dispose()
          Start-Process -FilePath (Join-Path $env:WINDIR 'System32\conhost.exe') -ArgumentList ('--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File ' + $PSCommandPath)
          exit 0
        }
      } catch {}
    }

    function Expand-SystemDrive {
      try {
        Update-HostStorageCache
        $max = (Get-PartitionSupportedSize -DriveLetter C).SizeMax
        $part = Get-Partition -DriveLetter C
        if ($max -gt ($part.Size + 104857600)) {
          Resize-Partition -DriveLetter C -Size $max
          Post '/status' 'partition-extended'
        } else {
          Post '/status' 'partition-nochange'
        }
      } catch { Post '/status' 'partition-failed' }
    }

    # Poner en hora Windows con la hora del Mac (tras pausar o dormir el Mac)
    function Set-HostTime([string]$ms) {
      try {
        $when = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$ms).LocalDateTime
        Set-Date -Date $when | Out-Null
        Post '/status' 'time-synced'
      } catch {}
    }

    # Aplicaciones del menu Inicio, para abrirlas desde el Mac
    function Send-Apps {
      try {
        $apps = @(Get-StartApps | Select-Object Name, AppID)
        $json = ConvertTo-Json -InputObject $apps -Compress
        Post '/apps' ([Convert]::ToBase64String($utf8.GetBytes($json)))
      } catch {}
    }

    function Start-App([string]$b64) {
      try {
        $id = $utf8.GetString([Convert]::FromBase64String($b64))
        # Con explorer.exe la aplicacion se abre sin privilegios elevados
        Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList ('shell:AppsFolder\' + $id)
      } catch {}
    }

    Install-SendTo
    $lastGuest = $null
    try { $lastGuest = Get-Clipboard -Raw } catch {}
    $hostSeq = -1
    $imgSeq = -1
    $lastClipSeq = 0
    if ($clipApi) { $lastClipSeq = [Umbral.Native]::GetClipboardSequenceNumber() }
    Post '/status' 'agent-started'

    while ($true) {
      try {
        $r = Invoke-RestMethod -Uri ($base + '/poll?seq=' + $hostSeq + '&v=' + $AgentVersion) -Headers $headers -TimeoutSec 5 -UseBasicParsing
        if ($r) {
          if ($r.agentVersion -and ([int]$r.agentVersion -gt $AgentVersion)) { Update-Agent }
          if ($hostSeq -ge 0 -and $r.seq -gt $hostSeq -and $r.clip) {
            $text = $utf8.GetString([Convert]::FromBase64String($r.clip))
            Set-Clipboard -Value $text
            $lastGuest = $text
          }
          $hostSeq = [int]$r.seq
          if ($clipApi -and $cfg.clipboard -and $null -ne $r.imageSeq) {
            if ($imgSeq -ge 0 -and [int]$r.imageSeq -gt $imgSeq) {
              Receive-ClipboardImage
              $lastClipSeq = [Umbral.Native]::GetClipboardSequenceNumber()
            }
            $imgSeq = [int]$r.imageSeq
          }
          if ($r.command -eq 'extend-c') { Expand-SystemDrive }
          if ([string]$r.command -like 'set-time:*') { Set-HostTime ([string]$r.command).Substring(9) }
          if ($r.command -eq 'list-apps') { Send-Apps }
          if ([string]$r.command -like 'launch:*') { Start-App ([string]$r.command).Substring(7) }
          if ($r.files) { Receive-Files $r.files }
        }
        if ($cfg.clipboard) {
          $changed = $true
          if ($clipApi) {
            $now = [Umbral.Native]::GetClipboardSequenceNumber()
            $changed = ($now -ne $lastClipSeq)
            $lastClipSeq = $now
          }
          if ($changed) {
            $cur = $null
            try { $cur = Get-Clipboard -Raw } catch {}
            if ($cur) {
              if ($cur -ne $lastGuest) {
                $lastGuest = $cur
                Post '/clipboard' ([Convert]::ToBase64String($utf8.GetBytes($cur)))
              }
            } elseif ($clipApi -and [System.Windows.Forms.Clipboard]::ContainsImage()) {
              Send-ClipboardImage
            }
          }
        }
      } catch {}
      Start-Sleep -Milliseconds 800
    }
    """#

    /// Guion opcional para conectar una carpeta compartida del Mac por SMB.
    public static let mapShare = #"""
    # Umbral - conectar una carpeta compartida del Mac (Compartir archivos de macOS)
    param([string]$Share = 'Compartida', [string]$Letter = 'Z')
    $user = Read-Host 'Nombre de usuario del Mac'
    net.exe use ($Letter + ':') ('\\10.0.2.2\' + $Share) /user:$user * /persistent:yes
    """#

    /// Codifica un guion en UTF-8 con BOM y finales de línea CRLF.
    public static func encode(_ script: String) -> Data {
        var data = Data([0xEF, 0xBB, 0xBF])
        let crlf = script.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        data.append(Data(crlf.utf8))
        return data
    }
}
