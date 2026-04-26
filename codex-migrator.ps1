<#
.SYNOPSIS
    Migrador portátil de configuración Codex CLI/App para Windows.

.DESCRIPTION
    Modo importar:
      - Detecta configuración de Codex CLI/App, MCPs, skills, plugins y herramientas locales.
      - Permite confirmar/corregir MCPs custom/locales autodetectados.
      - Genera un bundle ZIP con manifiesto, reporte, logs y secretos cifrados.

    Modo instalar:
      - Instala Codex App/CLI si faltan usando la última versión disponible.
      - Restaura configuración, MCPs, skills, plugins y herramientas locales.
      - Resuelve conflictos elemento por elemento.

.PARAMETER Modo
    Operación principal del migrador.
    Valores válidos:
      - importar: genera un bundle portable desde el equipo origen.
      - instalar: restaura un bundle en el equipo destino.

.PARAMETER Output
    Ruta del archivo ZIP que se generará en modo importar.
    Si no se indica, se genera codex-bundle-YYYYMMDD-HHMM.zip en el directorio actual.

.PARAMETER Bundle
    Ruta del archivo ZIP generado por importar. Es obligatorio en modo instalar.

.PARAMETER PreferReinstall
    Reservado para flujos donde se prefiera reinstalar herramientas reproducibles por npm/uv/winget
    antes que restaurar copias locales. El manifiesto mantiene la estrategia detectada por MCP.

.PARAMETER NonInteractive
    Ejecuta con decisiones por defecto seguras:
      - importa nuevos elementos sin conflicto;
      - mantiene elementos existentes en conflictos;
      - empaqueta MCPs locales solo si la ruta existe y es claramente asociable;
      - no solicita confirmaciones.

.PARAMETER IncludeSessions
    Incluye historial/sesiones de Codex. Por defecto se excluyen logs históricos, sesiones,
    caches pesadas y bases SQLite de estado.

.PARAMETER VerboseLog
    Muestra mensajes DEBUG en consola además de escribirlos al log.

.PARAMETER SecretPassword
    Contraseña para cifrar/descifrar secretos. Útil para automatización.
    Si no se indica y el modo es interactivo, se solicitará por consola.

.PARAMETER Help
    Muestra ayuda práctica de uso sin ejecutar importación ni instalación.
    Este parámetro también funciona desde Windows PowerShell 5.1.

.EXAMPLE
    .\codex-migrator.ps1 -Help

    Muestra la ayuda rápida del migrador.

.EXAMPLE
    .\codex-migrator.ps1 importar -Output .\codex-bundle.zip

    Exporta la configuración Codex del equipo actual, solicitando confirmaciones y contraseña.

.EXAMPLE
    .\codex-migrator.ps1 instalar -Bundle .\codex-bundle.zip

    Instala/restaura la configuración Codex en el equipo destino desde el bundle.

.EXAMPLE
    .\codex-migrator.ps1 importar -Output .\codex-bundle.zip -NonInteractive -SecretPassword "MI_CLAVE"

    Exportación automatizada sin prompts. Los secretos se cifran con la contraseña indicada.

.EXAMPLE
    .\codex-migrator.ps1 instalar -Bundle .\codex-bundle.zip -NonInteractive -SecretPassword "MI_CLAVE"

    Instalación automatizada sin prompts, manteniendo elementos existentes en conflictos.

.NOTES
    Autor: TR12218 CHRISTIAN ENRIQUE HUICHO PRADO
    Creación: 24/04/2026
    Requerimiento: Migración portátil de configuración Codex CLI/App entre equipos Windows.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('importar', 'instalar')]
    [string]$Modo,

    [Parameter()]
    [string]$Output,

    [Parameter()]
    [string]$Bundle,

    [Parameter()]
    [switch]$PreferReinstall,

    [Parameter()]
    [switch]$NonInteractive,

    [Parameter()]
    [switch]$IncludeSessions,

    [Parameter()]
    [switch]$VerboseLog,

    # Útil para automatización. Si no se indica, se solicita de forma interactiva.
    [Parameter()]
    [string]$SecretPassword,

    [Parameter()]
    [switch]$Help
)

function Get-SelfForwardArguments {
    # Reconstruye argumentos para relanzar el mismo script en pwsh sin perder parámetros.
    $forward = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Modo)) { $forward.Add('-Modo'); $forward.Add($Modo) }
    if (-not [string]::IsNullOrWhiteSpace($Output)) { $forward.Add('-Output'); $forward.Add($Output) }
    if (-not [string]::IsNullOrWhiteSpace($Bundle)) { $forward.Add('-Bundle'); $forward.Add($Bundle) }
    if ($PreferReinstall) { $forward.Add('-PreferReinstall') }
    if ($NonInteractive) { $forward.Add('-NonInteractive') }
    if ($IncludeSessions) { $forward.Add('-IncludeSessions') }
    if ($VerboseLog) { $forward.Add('-VerboseLog') }
    if (-not [string]::IsNullOrWhiteSpace($SecretPassword)) { $forward.Add('-SecretPassword'); $forward.Add($SecretPassword) }
    if ($Help) { $forward.Add('-Help') }
    return $forward.ToArray()
}

function Get-PwshCandidate {
    $cmd = Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }

    $candidates = @(
        (Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'PowerShell\7\pwsh.exe'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\powershell\pwsh.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

    return ($candidates | Select-Object -First 1)
}

function Invoke-SelfWithPwsh {
    param([Parameter(Mandatory)][string]$PwshPath)
    $forward = Get-SelfForwardArguments
    Write-Host "Relanzando migrador con PowerShell 7: $PwshPath" -ForegroundColor Cyan
    & $PwshPath -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @forward
    exit $LASTEXITCODE
}

function Ensure-RequiredPowerShellRuntime {
    # La ayuda rápida no necesita APIs de PowerShell 7, así que puede mostrarse en Windows PowerShell 5.1.
    if ($Help) { return }
    if ($PSVersionTable.PSVersion.Major -ge 7) { return }

    Write-Host ''
    Write-Host "Este script está optimizado para PowerShell 7. Estás usando Windows PowerShell $($PSVersionTable.PSVersion)." -ForegroundColor Yellow
    Write-Host 'PowerShell 7 es necesario para cifrado AES-256-GCM y varias APIs modernas usadas por el migrador.' -ForegroundColor Yellow

    $pwsh = Get-PwshCandidate
    if ($pwsh) {
        if ($NonInteractive) {
            Invoke-SelfWithPwsh -PwshPath $pwsh
        }
        $answer = Read-Host 'PowerShell 7 ya está instalado. ¿Deseas relanzar este script con pwsh ahora? [S/n]'
        if ([string]::IsNullOrWhiteSpace($answer) -or $answer.Trim().ToLowerInvariant() -in @('s','si','sí','y','yes')) {
            Invoke-SelfWithPwsh -PwshPath $pwsh
        }
        throw 'Ejecución cancelada: se requiere PowerShell 7 para continuar con importar/instalar.'
    }

    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'PowerShell 7 no está instalado y winget no está disponible. Instala PowerShell 7 manualmente o ejecuta este script desde pwsh.'
    }

    $install = if ($NonInteractive) { 's' } else { Read-Host 'PowerShell 7 no está instalado. ¿Deseas instalarlo ahora con winget? [S/n]' }
    if ([string]::IsNullOrWhiteSpace($install) -or $install.Trim().ToLowerInvariant() -in @('s','si','sí','y','yes')) {
        Write-Host 'Instalando PowerShell 7 con winget...' -ForegroundColor Cyan
        & winget install --id Microsoft.PowerShell --source winget --accept-package-agreements --accept-source-agreements
        $pwsh = Get-PwshCandidate
        if ($pwsh) {
            Invoke-SelfWithPwsh -PwshPath $pwsh
        }
        throw 'PowerShell 7 se solicitó por winget, pero pwsh aún no está disponible en esta sesión. Abre una nueva terminal e intenta nuevamente.'
    }

    throw 'Ejecución cancelada: se requiere PowerShell 7 para continuar con importar/instalar.'
}

Ensure-RequiredPowerShellRuntime

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Estado global simple para logs y rutas de ejecución.
$script:Run = [ordered]@{
    StartedAt = Get-Date
    Timestamp = (Get-Date -Format 'yyyyMMdd-HHmmss')
    LogPath   = $null
    ErrorPath = $null
    Verbose   = [bool]$VerboseLog
}

function New-Directory {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Initialize-Logs {
    param(
        [Parameter(Mandatory)][string]$Operation,
        [Parameter()][string]$BaseDir = (Join-Path (Get-Location).Path 'logs')
    )

    New-Directory -Path $BaseDir
    $script:Run.LogPath = Join-Path $BaseDir "$Operation-$($script:Run.Timestamp).log"
    $script:Run.ErrorPath = Join-Path $BaseDir "$Operation-errors-$($script:Run.Timestamp).log"
    "[$(Get-Date -Format o)] Inicio operación: $Operation" | Set-Content -LiteralPath $script:Run.LogPath -Encoding UTF8
    "[$(Get-Date -Format o)] Inicio log de errores: $Operation" | Set-Content -LiteralPath $script:Run.ErrorPath -Encoding UTF8
}

function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][ValidateSet('INFO','WARN','ERROR','DEBUG','OK')][string]$Level = 'INFO'
    )

    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format o), $Level, $Message
    if ($script:Run.LogPath) { Add-Content -LiteralPath $script:Run.LogPath -Value $line -Encoding UTF8 }
    if ($Level -eq 'ERROR' -and $script:Run.ErrorPath) {
        Add-Content -LiteralPath $script:Run.ErrorPath -Value $line -Encoding UTF8
    }
    if ($Level -ne 'DEBUG' -or $script:Run.Verbose) {
        $color = switch ($Level) {
            'OK'    { 'Green' }
            'WARN'  { 'Yellow' }
            'ERROR' { 'Red' }
            'DEBUG' { 'DarkGray' }
            default { 'Gray' }
        }
        Write-Host $Message -ForegroundColor $color
    }
}

function Write-ErrorLog {
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    Write-Log -Level ERROR -Message $Message
    if ($ErrorRecord -and $script:Run.ErrorPath) {
        Add-Content -LiteralPath $script:Run.ErrorPath -Value ($ErrorRecord | Out-String) -Encoding UTF8
    }
}

function Get-BundleFingerprint {
    param([Parameter(Mandatory)][string]$BundlePath)

    $item = Get-Item -LiteralPath $BundlePath -Force
    $hash = (Get-FileHash -LiteralPath $BundlePath -Algorithm SHA256).Hash
    return [pscustomobject]@{
        sha256       = $hash
        length       = $item.Length
        lastWriteUtc = $item.LastWriteTimeUtc.ToString('o')
    }
}

function Get-BundleCacheDirectory {
    param([Parameter(Mandatory)][string]$BundleSha256)

    $base = if ($env:LOCALAPPDATA) {
        Join-Path $env:LOCALAPPDATA 'CodexMigrator\install-cache'
    } else {
        Join-Path ([System.IO.Path]::GetTempPath()) 'CodexMigrator\install-cache'
    }
    return (Join-Path $base $BundleSha256.ToLowerInvariant())
}

function Test-ExtractedBundleCache {
    param(
        [Parameter(Mandatory)][string]$ExtractRoot,
        [Parameter(Mandatory)]$Fingerprint
    )

    $statePath = Join-Path $ExtractRoot '.extract-state.json'
    $manifestPath = Join-Path $ExtractRoot 'manifest.json'
    if (-not (Test-Path -LiteralPath $statePath) -or -not (Test-Path -LiteralPath $manifestPath)) {
        return $false
    }

    try {
        $state = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($state.bundleSha256 -ne $Fingerprint.sha256 -or [int64]$state.bundleLength -ne [int64]$Fingerprint.length) {
            return $false
        }

        $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($entry in @($manifest.fileHashes)) {
            $file = Join-Path $ExtractRoot ($entry.path -replace '/', '\')
            if (-not (Test-Path -LiteralPath $file)) { return $false }
            $actualLength = (Get-Item -LiteralPath $file -Force).Length
            if ([int64]$actualLength -ne [int64]$entry.bytes) { return $false }
        }
        return $true
    } catch {
        Write-Log -Level WARN -Message "No se pudo validar cache de extracción: $($_.Exception.Message)"
        return $false
    }
}

function Expand-BundleWithCache {
    param(
        [Parameter(Mandatory)][string]$BundlePath,
        [Parameter(Mandatory)]$Fingerprint
    )

    $extractRoot = Get-BundleCacheDirectory -BundleSha256 $Fingerprint.sha256
    if (Test-ExtractedBundleCache -ExtractRoot $extractRoot -Fingerprint $Fingerprint) {
        Write-Log -Level OK -Message "Se reutiliza extracción previa validada: $extractRoot"
        return $extractRoot
    }

    if (Test-Path -LiteralPath $extractRoot) {
        Write-Log -Level WARN -Message "Cache de extracción inválida o incompleta. Se regenerará: $extractRoot"
        Remove-Item -LiteralPath $extractRoot -Recurse -Force
    }

    New-Directory -Path $extractRoot
    Write-Log -Message "Desempaquetando bundle en cache: $extractRoot"
    Expand-Archive -LiteralPath $BundlePath -DestinationPath $extractRoot -Force

    $state = [ordered]@{
        bundleSha256  = $Fingerprint.sha256
        bundleLength  = $Fingerprint.length
        bundleMTimeUtc= $Fingerprint.lastWriteUtc
        extractedAt   = (Get-Date -Format o)
    }
    $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $extractRoot '.extract-state.json') -Encoding UTF8

    if (-not (Test-ExtractedBundleCache -ExtractRoot $extractRoot -Fingerprint $Fingerprint)) {
        throw 'La extracción del bundle terminó, pero la validación posterior falló.'
    }

    return $extractRoot
}

function Show-UserHelp {
    $scriptName = Split-Path -Leaf $PSCommandPath
    $text = @"

Migrador portátil de configuración Codex CLI/App
================================================

USO RÁPIDO
----------
  Exportar desde el equipo origen:
    .\$scriptName importar -Output .\codex-bundle.zip

  Instalar/restaurar en el equipo destino:
    .\$scriptName instalar -Bundle .\codex-bundle.zip

  Ver ayuda completa de PowerShell:
    Get-Help .\$scriptName -Detailed


MODOS
-----
  importar
    Detecta Codex CLI/App, MCPs, skills, plugins, configuración y herramientas locales.
    Genera un ZIP portable con manifiesto, reporte, logs y secretos cifrados.

  instalar
    Restaura el ZIP en otro Windows.
    Si Codex App o Codex CLI faltan, intenta instalar la última versión disponible.


PARÁMETROS IMPORTANTES
----------------------
  -Output <ruta.zip>
    Archivo ZIP de salida para el modo importar.

  -Bundle <ruta.zip>
    Archivo ZIP de entrada para el modo instalar.

  -SecretPassword <texto>
    Contraseña para cifrar/descifrar secretos.
    Si no se indica en modo interactivo, el script la pedirá por consola.

  -NonInteractive
    Usa decisiones por defecto seguras:
      * mantiene MCPs/skills/plugins existentes si hay conflicto;
      * importa elementos nuevos;
      * empaqueta MCPs locales solo si la ruta existe y es clara;
      * no pregunta confirmaciones.

  -IncludeSessions
    Incluye sesiones/historial de Codex. Normalmente NO lo necesitas.

  -VerboseLog
    Muestra más detalle en consola y en logs.

  -Help
    Muestra esta ayuda.


QUÉ SE EXPORTA
--------------
  * Configuración Codex detectada dinámicamente.
  * MCPs listados por Codex CLI/App, incluyendo los que no tengan archivos locales.
  * MCPs custom/locales confirmados o corregidos por el usuario.
  * Skills de .codex y .agents.
  * Plugins.
  * vendor_imports.
  * Herramientas locales de MCPs cuando existan.
  * Secretos cifrados: auth.json, config.toml y bloques/env sensibles.


QUÉ NO SE EXPORTA POR DEFECTO
-----------------------------
  * Logs históricos.
  * Sesiones.
  * Caches pesadas.
  * Bases SQLite de estado.

  Para incluir sesiones/historial usa:
    .\$scriptName importar -Output .\codex-bundle.zip -IncludeSessions


CONFLICTOS EN INSTALACIÓN
-------------------------
  Si ya existe un MCP, skill o plugin en el destino, el script pregunta uno por uno:
    * sobrescribir;
    * mantener;
    * en MCPs, también puede importar con nombre alternativo <mcp>-imported.

  En modo -NonInteractive se mantiene lo existente y se importan solo elementos nuevos.


CONTRASEÑA Y REANUDACIÓN
------------------------
  Durante instalación interactiva tienes hasta 3 intentos para ingresar la contraseña correcta.

  Si la instalación se cancela por contraseña inválida después de copiar archivos no cifrados:
    * los archivos ya copiados permanecen;
    * la siguiente ejecución con el mismo bundle reutiliza la extracción validada;
    * no vuelve a copiar payload no sensible si ya quedó marcado como restaurado;
    * solo vuelve a pedir la contraseña para completar config/auth/secretos cifrados.


LOGS
----
  Cada ejecución genera:
    logs\import-YYYYMMDD-HHMMSS.log
    logs\import-errors-YYYYMMDD-HHMMSS.log

  o:
    logs\install-YYYYMMDD-HHMMSS.log
    logs\install-errors-YYYYMMDD-HHMMSS.log

  Los logs de error son exclusivos para fallos/excepciones.


EJEMPLOS
--------
  Exportación interactiva:
    .\$scriptName importar -Output .\codex-bundle.zip

  Instalación interactiva:
    .\$scriptName instalar -Bundle .\codex-bundle.zip

  Exportación automatizada:
    .\$scriptName importar -Output .\codex-bundle.zip -NonInteractive -SecretPassword "MI_CLAVE"

  Instalación automatizada:
    .\$scriptName instalar -Bundle .\codex-bundle.zip -NonInteractive -SecretPassword "MI_CLAVE"

  Exportación con logs más detallados:
    .\$scriptName importar -Output .\codex-bundle.zip -VerboseLog


FLUJO RECOMENDADO
-----------------
  1. En tu PC origen:
       .\$scriptName importar -Output .\codex-bundle.zip

  2. Copia codex-bundle.zip y este script a la laptop destino.

  3. En la laptop destino:
       .\$scriptName instalar -Bundle .\codex-bundle.zip

  4. Abre Codex App/CLI y valida que los MCPs aparezcan correctamente.


POWERSHELL
----------
  El migrador está optimizado para PowerShell 7 por el cifrado AES-256-GCM y APIs modernas.
  Si lo ejecutas desde Windows PowerShell 5.1, intentará:
    1. relanzarse automáticamente con pwsh si PowerShell 7 ya existe;
    2. preguntarte si deseas instalar PowerShell 7 con winget si no existe.

"@
    Write-Host $text
}

function Get-SafeName {
    param([Parameter(Mandatory)][string]$Name)
    return (($Name -replace '[^\p{L}\p{Nd}\.\-_]+', '_').Trim('_'))
}

function Normalize-WindowsPathLiteral {
    param([AllowNull()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $Value }
    # TOML con comillas dobles suele representar C:\ruta como C:\\ruta.
    # Para validar/copiar en Windows necesitamos la ruta real con un solo separador.
    return ($Value -replace '\\\\', '\')
}

function ConvertTo-PortablePath {
    param([AllowNull()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }

    $portable = $Path
    $tokens = [ordered]@{
        '${USERPROFILE}'     = $env:USERPROFILE
        '${APPDATA}'         = $env:APPDATA
        '${LOCALAPPDATA}'    = $env:LOCALAPPDATA
        '${PROGRAMFILES}'    = $env:ProgramFiles
        '${PROGRAMFILESX86}' = ${env:ProgramFiles(x86)}
        '${PROGRAMDATA}'     = $env:ProgramData
    }

    foreach ($entry in $tokens.GetEnumerator()) {
        if (-not [string]::IsNullOrWhiteSpace($entry.Value) -and
            $portable.StartsWith($entry.Value, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $entry.Key + $portable.Substring($entry.Value.Length)
        }
    }
    return $portable
}

function ConvertFrom-PortablePath {
    param([AllowNull()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }

    $expanded = $Path
    $tokens = [ordered]@{
        '${USERPROFILE}'     = $env:USERPROFILE
        '${APPDATA}'         = $env:APPDATA
        '${LOCALAPPDATA}'    = $env:LOCALAPPDATA
        '${PROGRAMFILES}'    = $env:ProgramFiles
        '${PROGRAMFILESX86}' = ${env:ProgramFiles(x86)}
        '${PROGRAMDATA}'     = $env:ProgramData
    }

    foreach ($entry in $tokens.GetEnumerator()) {
        if (-not [string]::IsNullOrWhiteSpace($entry.Value)) {
            $expanded = $expanded.Replace($entry.Key, $entry.Value)
        }
    }
    return $expanded
}

function Get-CommandSummary {
    param([Parameter(Mandatory)][string[]]$Names)
    $items = @()
    foreach ($name in $Names) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
        $items += [pscustomobject]@{
            name    = $name
            found   = [bool]$cmd
            source  = if ($cmd) { ConvertTo-PortablePath $cmd.Source } else { $null }
            version = if ($cmd -and $cmd.Version) { $cmd.Version.ToString() } else { $null }
        }
    }
    return $items
}

function Invoke-CapturedCommand {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter()][string[]]$Arguments = @(),
        [Parameter()][int]$TimeoutSeconds = 30
    )

    $cmd = Get-Command $FilePath -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { return $null }

    try {
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $cmd.Source
        foreach ($arg in $Arguments) { [void]$psi.ArgumentList.Add($arg) }
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $p = [System.Diagnostics.Process]::Start($psi)
        if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
            try { $p.Kill() } catch {}
            return [pscustomobject]@{ exitCode = 124; stdout = ''; stderr = 'timeout' }
        }
        return [pscustomobject]@{
            exitCode = $p.ExitCode
            stdout   = $p.StandardOutput.ReadToEnd()
            stderr   = $p.StandardError.ReadToEnd()
        }
    } catch {
        Write-ErrorLog -Message "Error ejecutando $FilePath $($Arguments -join ' ')" -ErrorRecord $_
        return $null
    }
}

function Get-CodexHomeCandidates {
    $candidates = New-Object System.Collections.Generic.List[string]

    if ($env:CODEX_HOME) { [void]$candidates.Add($env:CODEX_HOME) }
    if ($env:USERPROFILE) { [void]$candidates.Add((Join-Path $env:USERPROFILE '.codex')) }
    if ($env:APPDATA) { [void]$candidates.Add((Join-Path $env:APPDATA 'Codex')) }
    if ($env:LOCALAPPDATA) {
        [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'Codex'))
        [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'OpenAI\Codex'))
        $pkgRoot = Join-Path $env:LOCALAPPDATA 'Packages'
        if (Test-Path -LiteralPath $pkgRoot) {
            Get-ChildItem -LiteralPath $pkgRoot -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match 'OpenAI\.Codex|Codex' } |
                ForEach-Object {
                    [void]$candidates.Add((Join-Path $_.FullName 'LocalCache\Roaming\Codex'))
                    [void]$candidates.Add((Join-Path $_.FullName 'LocalCache\.codex'))
                }
        }
    }

    return $candidates |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique |
        ForEach-Object {
            [pscustomobject]@{
                path   = $_
                exists = Test-Path -LiteralPath $_
            }
        }
}

function Get-CodexConfigFiles {
    $files = New-Object System.Collections.Generic.List[string]
    foreach ($candidate in Get-CodexHomeCandidates) {
        if ($candidate.exists) {
            foreach ($name in @('config.toml','settings.toml','mcp.json')) {
                $p = Join-Path $candidate.path $name
                if (Test-Path -LiteralPath $p) { [void]$files.Add($p) }
            }
        }
    }

    # Búsqueda acotada en directorios estándar para no recorrer todo el disco.
    foreach ($root in @($env:APPDATA, $env:LOCALAPPDATA)) {
        if ($root -and (Test-Path -LiteralPath $root)) {
            Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match 'Codex|OpenAI' } |
                ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -Recurse -File -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -in @('config.toml','settings.toml','mcp.json') } |
                        ForEach-Object { [void]$files.Add($_.FullName) }
                }
        }
    }

    return $files | Select-Object -Unique
}

function Get-CodexInstallInfo {
    $cli = Get-Command codex -ErrorAction SilentlyContinue | Select-Object -First 1
    $cliVersion = $null
    if ($cli) {
        $v = Invoke-CapturedCommand -FilePath 'codex' -Arguments @('--version') -TimeoutSeconds 10
        if ($v) { $cliVersion = (($v.stdout + $v.stderr).Trim()) }
    }

    $appx = $null
    try {
        $appx = Get-AppxPackage -Name '*OpenAI.Codex*' -ErrorAction SilentlyContinue | Select-Object -First 1
    } catch {
        Write-Log -Level DEBUG -Message "Get-AppxPackage no disponible o sin datos de Codex App."
    }

    $wingetCodex = $null
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        $wg = Invoke-CapturedCommand -FilePath 'winget' -Arguments @('list','--name','Codex') -TimeoutSeconds 60
        if ($wg -and $wg.exitCode -eq 0) { $wingetCodex = $wg.stdout }
    }

    return [pscustomobject]@{
        cli = [pscustomobject]@{
            found   = [bool]$cli
            source  = if ($cli) { ConvertTo-PortablePath $cli.Source } else { $null }
            version = $cliVersion
        }
        app = [pscustomobject]@{
            found          = [bool]$appx -or -not [string]::IsNullOrWhiteSpace($wingetCodex)
            appxName       = if ($appx) { $appx.Name } else { $null }
            appxVersion    = if ($appx) { $appx.Version.ToString() } else { $null }
            installLocation= if ($appx) { ConvertTo-PortablePath $appx.InstallLocation } else { $null }
            wingetSummary  = $wingetCodex
        }
    }
}

function Parse-TomlArrayStrings {
    param([AllowNull()][string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return @() }
    $values = @()
    foreach ($m in [regex]::Matches($Raw, "['""]((?:\\.|[^'""])+)['""]")) {
        $values += (Normalize-WindowsPathLiteral ($m.Groups[1].Value -replace '\\"','"' -replace "\\'","'"))
    }
    return $values
}

function Get-FirstMcpSegment {
    param([Parameter(Mandatory)][string]$Remainder)

    $text = $Remainder.Trim()
    if ($text.StartsWith('"') -or $text.StartsWith("'")) {
        $quote = $text[0]
        $end = $text.IndexOf($quote, 1)
        if ($end -gt 0) {
            $name = $text.Substring(1, $end - 1)
            $rest = $text.Substring($end + 1).TrimStart('.')
            return [pscustomobject]@{ name = $name; sub = $rest }
        }
    }

    $parts = $text.Split('.', 2)
    return [pscustomobject]@{
        name = $parts[0].Trim("'`"")
        sub  = if ($parts.Count -gt 1) { $parts[1] } else { '' }
    }
}

function Find-WindowsPathsInText {
    param([AllowNull()][string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }

    $paths = New-Object System.Collections.Generic.List[string]
    $patterns = @(
        '(?i)[A-Z]:\\[^''"`]\s,]+',
        '(?i)\\\\[^''"`]\s,]+\\[^''"`]\s,]+'
    )

    foreach ($pattern in $patterns) {
        foreach ($m in [regex]::Matches($Text, $pattern)) {
            $p = Normalize-WindowsPathLiteral ($m.Value.Trim().TrimEnd(';',',',']',')'))
            if ($p.Length -gt 2) { [void]$paths.Add($p) }
        }
    }

    return $paths | Select-Object -Unique
}

function Get-CommonDirectory {
    param([Parameter(Mandatory)][string[]]$Paths)
    $dirs = @()
    foreach ($p in $Paths) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $item = Get-Item -LiteralPath $p -Force
        $dirs += if ($item.PSIsContainer) { $item.FullName } else { $item.DirectoryName }
    }
    $dirs = @($dirs | Where-Object { $_ } | Select-Object -Unique)
    if (-not $dirs) { return $null }
    if ($dirs.Count -eq 1) { return $dirs[0] }

    $split = @($dirs | ForEach-Object { $_.TrimEnd('\').Split('\') })
    $min = ($split | ForEach-Object { $_.Count } | Measure-Object -Minimum).Minimum
    $common = @()
    for ($i = 0; $i -lt $min; $i++) {
        $candidate = $split[0][$i]
        if (@($split | Where-Object { $_[$i] -ne $candidate }).Count -gt 0) { break }
        $common += $candidate
    }
    if ($common.Count -eq 0) { return $null }
    return ($common -join '\')
}

function Infer-ToolBasePath {
    param(
        [Parameter(Mandatory)][string]$McpName,
        [Parameter()][string[]]$LocalPaths = @()
    )

    $existing = @($LocalPaths | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Unique)
    if (-not $existing) { return $null }

    # Caso común: un MCP apunta directamente a un script/exe local.
    # En ese escenario el proyecto empaquetable suele ser el directorio del archivo,
    # salvo que el archivo esté dentro de .venv/venv, donde conviene subir al proyecto.
    if ($existing.Count -eq 1) {
        $singleItem = Get-Item -LiteralPath $existing[0] -Force
        $singleDir = if ($singleItem.PSIsContainer) { $singleItem.FullName } else { $singleItem.DirectoryName }
        $venvSingle = [regex]::Match($singleDir, '^(.*?)(\\\.venv|\\venv)(\\|$)')
        if ($venvSingle.Success) { return $venvSingle.Groups[1].Value.TrimEnd('\') }
        return $singleDir
    }

    $common = Get-CommonDirectory -Paths $existing
    if (-not $common) { return $null }

    # Si cae dentro de un venv, subir al proyecto contenedor.
    $venvMatch = [regex]::Match($common, '^(.*?)(\\\.venv|\\venv)(\\|$)')
    if ($venvMatch.Success) { return $venvMatch.Groups[1].Value.TrimEnd('\') }

    # Si es vendor_imports, mantener una unidad empaquetable razonable.
    $vendorMatch = [regex]::Match($common, '^(.*?\\vendor_imports\\[^\\]+(?:\\[^\\]+)?)', 'IgnoreCase')
    if ($vendorMatch.Success) { return $vendorMatch.Groups[1].Value.TrimEnd('\') }

    # Si el nombre del MCP aparece en algún ancestro, usar ese ancestro.
    $safeName = [regex]::Escape(($McpName -replace '[_\-]+',''))
    $dir = Get-Item -LiteralPath $common -Force
    while ($dir) {
        $normalized = ($dir.Name -replace '[_\-]+','')
        if ($normalized -match $safeName -or $safeName -match [regex]::Escape($normalized)) {
            return $dir.FullName
        }
        $dir = $dir.Parent
    }

    return $common
}

function Get-McpStrategy {
    param(
        [AllowNull()][string]$Command,
        [Parameter()][string[]]$Args = @(),
        [Parameter()][string[]]$LocalPaths = @()
    )

    $cmd = if ($Command) { $Command.Trim('"').Trim("'") } else { '' }
    $argText = ($Args -join ' ')
    $allText = "$cmd $argText"
    $existingLocal = @($LocalPaths | Where-Object { Test-Path -LiteralPath $_ })
    $missingLocal = @($LocalPaths | Where-Object { -not (Test-Path -LiteralPath $_) })

    if ($existingLocal.Count -gt 0) { return 'bundle-local' }
    if ($missingLocal.Count -gt 0) { return 'missing' }
    if ($cmd -match '(?i)(^|\\)(npx|npm)(\.cmd|\.ps1|\.exe)?$' -or $allText -match '(?i)\bnpx\b|\bnpm\b') { return 'npm/npx' }
    if ($cmd -match '(?i)(^|\\)(uv|uvx)(\.exe)?$' -or $allText -match '(?i)\buvx?\b') { return 'uv/uvx' }
    if ($allText -match '(?i)https?://') { return 'remote' }
    if ($cmd -match '(?i)winget') { return 'winget' }
    return 'unknown'
}

function Get-McpDefinitionsFromToml {
    param([Parameter(Mandatory)][string]$ConfigPath)

    $raw = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8
    $lines = $raw -split "`r?`n"
    $mcps = [ordered]@{}
    $currentName = $null
    $currentSub = ''

    foreach ($line in $lines) {
        if ($line -match '^\s*\[(.+?)\]\s*$') {
            $section = $Matches[1]
            $currentName = $null
            $currentSub = ''
            if ($section -like 'mcp_servers.*') {
                $seg = Get-FirstMcpSegment -Remainder ($section.Substring('mcp_servers.'.Length))
                $currentName = $seg.name
                $currentSub = $seg.sub
                if (-not $mcps.Contains($currentName)) {
                    $mcps[$currentName] = [ordered]@{
                        name       = $currentName
                        sources    = @()
                        command    = $null
                        args       = @()
                        envKeys    = @()
                        tools      = @()
                        rawSections= @()
                        localPaths = @()
                        missingPaths = @()
                        confirmedAction = $null
                    }
                }
                $mcps[$currentName].rawSections += $section
                if ($currentSub -like 'tools.*') {
                    $toolName = ($currentSub -replace '^tools\.','')
                    if ($toolName -and $mcps[$currentName].tools -notcontains $toolName) {
                        $mcps[$currentName].tools += $toolName
                    }
                }
            }
            continue
        }

        if (-not $currentName) { continue }
        $item = $mcps[$currentName]
        if ($item.sources -notcontains $ConfigPath) { $item.sources += $ConfigPath }

        if ($line -match '^\s*command\s*=\s*(.+?)\s*$') {
            $value = Normalize-WindowsPathLiteral ($Matches[1].Trim().Trim('"').Trim("'"))
            $item.command = $value
            $item.localPaths += Find-WindowsPathsInText -Text $value
        } elseif ($line -match '^\s*args\s*=\s*(.+?)\s*$') {
            $rawArgs = $Matches[1].Trim()
            $item.args = Parse-TomlArrayStrings -Raw $rawArgs
            $item.localPaths += Find-WindowsPathsInText -Text $rawArgs
            foreach ($argValue in @($item.args)) {
                $item.localPaths += Find-WindowsPathsInText -Text $argValue
                if ($argValue -match '(?i)^[A-Z]:\\|^\\\\') {
                    $item.localPaths += $argValue
                }
            }
        } elseif ($currentSub -eq 'env' -and $line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=') {
            if ($item.envKeys -notcontains $Matches[1]) { $item.envKeys += $Matches[1] }
        } else {
            $item.localPaths += Find-WindowsPathsInText -Text $line
        }
    }

    $results = @()
    foreach ($mcp in $mcps.Values) {
        $mcp.localPaths = @($mcp.localPaths | Select-Object -Unique)
        $mcp.strategy = Get-McpStrategy -Command $mcp.command -Args $mcp.args -LocalPaths $mcp.localPaths
        $mcp.inferredBasePath = Infer-ToolBasePath -McpName $mcp.name -LocalPaths $mcp.localPaths
        $mcp.isCustomLocal = [bool]($mcp.strategy -eq 'bundle-local' -or $mcp.inferredBasePath)
        $results += [pscustomobject]$mcp
    }
    return $results
}

function Get-AllMcpDefinitions {
    param([Parameter(Mandatory)][string[]]$ConfigFiles)

    $byName = [ordered]@{}
    foreach ($file in $ConfigFiles) {
        if ($file -like '*.toml') {
            foreach ($mcp in Get-McpDefinitionsFromToml -ConfigPath $file) {
                if (-not $byName.Contains($mcp.name)) {
                    $byName[$mcp.name] = $mcp
                } else {
                    $existing = $byName[$mcp.name]
                    $existing.sources += @($mcp.sources) | Where-Object { $existing.sources -notcontains $_ }
                    $existing.localPaths += @($mcp.localPaths) | Where-Object { $existing.localPaths -notcontains $_ }
                    $existing.tools += @($mcp.tools) | Where-Object { $existing.tools -notcontains $_ }
                    if (-not $existing.command -and $mcp.command) { $existing.command = $mcp.command }
                    if (($existing.args.Count -eq 0) -and $mcp.args) { $existing.args = $mcp.args }
                    $existing.strategy = Get-McpStrategy -Command $existing.command -Args $existing.args -LocalPaths $existing.localPaths
                    $existing.inferredBasePath = Infer-ToolBasePath -McpName $existing.name -LocalPaths $existing.localPaths
                    $existing.isCustomLocal = [bool]($existing.strategy -eq 'bundle-local' -or $existing.inferredBasePath)
                }
            }
        }
    }
    return @($byName.Values)
}

function Read-Choice {
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter(Mandatory)][string[]]$Valid,
        [Parameter(Mandatory)][string]$Default
    )

    if ($NonInteractive) { return $Default }
    while ($true) {
        $answer = Read-Host "$Prompt [$($Valid -join '/')] default=$Default"
        if ([string]::IsNullOrWhiteSpace($answer)) { return $Default }
        if ($Valid -contains $answer.ToLowerInvariant()) { return $answer.ToLowerInvariant() }
        Write-Host "Opción inválida. Usa: $($Valid -join ', ')" -ForegroundColor Yellow
    }
}

function Confirm-CustomMcps {
    param([Parameter(Mandatory)][object[]]$Mcps)

    $confirmed = @()
    foreach ($mcp in $Mcps) {
        if (-not $mcp.isCustomLocal) {
            $confirmed += $mcp
            continue
        }

        Write-Host ''
        Write-Host "MCP custom/local autodetectado: $($mcp.name)" -ForegroundColor Cyan
        Write-Host "  Comando : $($mcp.command)"
        Write-Host "  Args    : $($mcp.args -join ' ')"
        Write-Host "  Base    : $($mcp.inferredBasePath)"
        Write-Host "  Rutas   : $($mcp.localPaths -join '; ')"

        $default = if ($mcp.inferredBasePath -and (Test-Path -LiteralPath $mcp.inferredBasePath)) { 'e' } else { 'm' }
        $choice = Read-Choice -Prompt 'Acción: e=empaquetar, r=reinstalable, m=remoto/no empaquetable, x=excluir, c=corregir ruta base' -Valid @('e','r','m','x','c') -Default $default

        switch ($choice) {
            'e' {
                $mcp.confirmedAction = 'bundle-local'
            }
            'r' {
                $mcp.confirmedAction = 'reinstall'
                $mcp.strategy = if ($mcp.strategy -in @('npm/npx','uv/uvx','winget')) { $mcp.strategy } else { 'unknown-reinstall' }
            }
            'm' {
                $mcp.confirmedAction = 'remote'
                $mcp.strategy = 'remote'
            }
            'x' {
                $mcp.confirmedAction = 'exclude'
            }
            'c' {
                if (-not $NonInteractive) {
                    $newBase = Read-Host 'Nueva ruta base para empaquetar'
                    if (-not [string]::IsNullOrWhiteSpace($newBase)) {
                        $mcp.inferredBasePath = $newBase
                        $mcp.confirmedAction = if (Test-Path -LiteralPath $newBase) { 'bundle-local' } else { 'missing' }
                        $mcp.strategy = $mcp.confirmedAction
                    }
                }
            }
        }

        if ($mcp.confirmedAction -ne 'exclude') { $confirmed += $mcp }
    }
    return $confirmed
}

function Get-PlainPassword {
    if ($SecretPassword) { return $SecretPassword }
    if ($NonInteractive) { return $null }

    $secure = Read-Host 'Contraseña para cifrar/descifrar secretos del bundle' -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        if ($bstr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    }
}

function Protect-Bytes {
    param(
        [Parameter(Mandatory)][byte[]]$Bytes,
        [Parameter(Mandatory)][string]$Password
    )

    $salt = [byte[]]::new(16)
    $nonce = [byte[]]::new(12)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($salt)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($nonce)

    $iterations = 250000
    $kdf = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
        $Password,
        $salt,
        $iterations,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256
    )
    $key = $kdf.GetBytes(32)
    $cipher = [byte[]]::new($Bytes.Length)
    $tag = [byte[]]::new(16)
    $aes = [System.Security.Cryptography.AesGcm]::new($key)
    try {
        $aes.Encrypt($nonce, $Bytes, $cipher, $tag)
    } finally {
        $aes.Dispose()
        [Array]::Clear($key, 0, $key.Length)
    }

    return [pscustomobject]@{
        alg        = 'AES-256-GCM'
        kdf        = 'PBKDF2-SHA256'
        iterations = $iterations
        salt       = [Convert]::ToBase64String($salt)
        nonce      = [Convert]::ToBase64String($nonce)
        tag        = [Convert]::ToBase64String($tag)
        ciphertext = [Convert]::ToBase64String($cipher)
    }
}

function Unprotect-Bytes {
    param(
        [Parameter(Mandatory)]$Envelope,
        [Parameter(Mandatory)][string]$Password
    )

    $salt = [Convert]::FromBase64String($Envelope.salt)
    $nonce = [Convert]::FromBase64String($Envelope.nonce)
    $tag = [Convert]::FromBase64String($Envelope.tag)
    $cipher = [Convert]::FromBase64String($Envelope.ciphertext)

    $kdf = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
        $Password,
        $salt,
        [int]$Envelope.iterations,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256
    )
    $key = $kdf.GetBytes(32)
    $plain = [byte[]]::new($cipher.Length)
    $aes = [System.Security.Cryptography.AesGcm]::new($key)
    try {
        $aes.Decrypt($nonce, $cipher, $tag, $plain)
    } finally {
        $aes.Dispose()
        [Array]::Clear($key, 0, $key.Length)
    }
    return $plain
}

function Add-EncryptedFile {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$ArchiveRelPath,
        [Parameter(Mandatory)][string]$LogicalPath,
        [Parameter(Mandatory)][string]$Password,
        [Parameter(Mandatory)][System.Collections.IList]$EncryptedFiles
    )

    if (-not (Test-Path -LiteralPath $SourcePath)) { return }
    $bytes = [System.IO.File]::ReadAllBytes($SourcePath)
    $envelope = Protect-Bytes -Bytes $bytes -Password $Password
    $json = $envelope | ConvertTo-Json -Depth 10
    $target = Join-Path $script:StageRoot $ArchiveRelPath
    New-Directory -Path (Split-Path -Parent $target)
    Set-Content -LiteralPath $target -Value $json -Encoding UTF8
    $EncryptedFiles.Add([pscustomobject]@{
        logicalPath = $LogicalPath
        archivePath = $ArchiveRelPath.Replace('\','/')
        sourcePath  = ConvertTo-PortablePath $SourcePath
        sha256Plain = (Get-FileHash -LiteralPath $SourcePath -Algorithm SHA256).Hash
    }) | Out-Null
}

function Copy-ItemPortable {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter()][string[]]$ExcludeNames = @()
    )

    if (-not (Test-Path -LiteralPath $Source)) { return }
    $item = Get-Item -LiteralPath $Source -Force
    if (-not $item.PSIsContainer) {
        New-Directory -Path (Split-Path -Parent $Destination)
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
        return
    }

    # Ruta rápida: cuando no hay exclusiones, Copy-Item nativo es bastante más veloz
    # para árboles grandes como vendor_imports/plugins/cache.
    if (@($ExcludeNames).Count -eq 0) {
        New-Directory -Path (Split-Path -Parent $Destination)
        Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force
        return
    }

    New-Directory -Path $Destination
    foreach ($child in Get-ChildItem -LiteralPath $Source -Force -Recurse) {
        $relative = [System.IO.Path]::GetRelativePath($Source, $child.FullName)
        $parts = $relative -split '[\\/]'
        if (@($parts | Where-Object { $ExcludeNames -contains $_ }).Count -gt 0) { continue }

        $dest = Join-Path $Destination $relative
        if ($child.PSIsContainer) {
            New-Directory -Path $dest
        } else {
            New-Directory -Path (Split-Path -Parent $dest)
            Copy-Item -LiteralPath $child.FullName -Destination $dest -Force
        }
    }
}

function Add-ManifestFileHashes {
    param([Parameter(Mandatory)][string]$Root)
    $hashes = @()
    Get-ChildItem -LiteralPath $Root -Recurse -File -Force |
        Where-Object { $_.Name -notin @('manifest.json') } |
        ForEach-Object {
            $hashes += [pscustomobject]@{
                path   = ([System.IO.Path]::GetRelativePath($Root, $_.FullName)).Replace('\','/')
                sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                bytes  = $_.Length
            }
        }
    return $hashes
}

function New-ExportReport {
    param(
        [Parameter(Mandatory)]$Manifest,
        [Parameter(Mandatory)][string]$Path
    )

    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add("Reporte de exportación Codex Migrator")
    [void]$lines.Add("Fecha: $(Get-Date -Format o)")
    [void]$lines.Add("")
    [void]$lines.Add("Codex CLI origen: $($Manifest.codex.cli.version)")
    [void]$lines.Add("Codex App origen: $($Manifest.codex.app.appxName) $($Manifest.codex.app.appxVersion)")
    [void]$lines.Add("")
    [void]$lines.Add("MCPs detectados: $(@($Manifest.mcps).Count)")

    foreach ($mcp in $Manifest.mcps | Sort-Object name) {
        [void]$lines.Add("- $($mcp.name): estrategia=$($mcp.strategy), acción=$($mcp.confirmedAction), base=$($mcp.inferredBasePathPortable)")
        if (@($mcp.missingPaths).Count -gt 0) {
            [void]$lines.Add("  rutas faltantes: $($mcp.missingPaths -join '; ')")
        }
    }

    [void]$lines.Add("")
    [void]$lines.Add("Secretos cifrados: $(@($Manifest.encryptedFiles).Count)")
    [void]$lines.Add("Logs:")
    [void]$lines.Add("- $($script:Run.LogPath)")
    [void]$lines.Add("- $($script:Run.ErrorPath)")
    Set-Content -LiteralPath $Path -Value $lines -Encoding UTF8
}

function Export-CodexBundle {
    Initialize-Logs -Operation 'import'
    Write-Log -Message 'Iniciando importación/exportación de configuración Codex...'

    if (-not $Output) {
        $Output = Join-Path (Get-Location).Path "codex-bundle-$($script:Run.Timestamp).zip"
    }
    $Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)

    $password = Get-PlainPassword
    if (-not $password) { throw 'Se requiere contraseña para cifrar secretos del bundle.' }

    $tempBase = Join-Path ([System.IO.Path]::GetTempPath()) "codex-migrator-export-$($script:Run.Timestamp)"
    $script:StageRoot = Join-Path $tempBase 'bundle'
    New-Directory -Path $script:StageRoot

    $configFiles = @(Get-CodexConfigFiles)
    $codexHomes = @(Get-CodexHomeCandidates)
    $primaryCodexHome = ($codexHomes | Where-Object { $_.exists -and (Test-Path -LiteralPath (Join-Path $_.path 'config.toml')) } | Select-Object -First 1).path
    if (-not $primaryCodexHome) {
        $primaryCodexHome = ($codexHomes | Where-Object exists | Select-Object -First 1).path
    }
    if (-not $primaryCodexHome -and $env:USERPROFILE) {
        $primaryCodexHome = Join-Path $env:USERPROFILE '.codex'
    }

    Write-Log -Message "Codex home primario detectado: $primaryCodexHome"
    Write-Log -Message "Archivos de configuración detectados: $($configFiles -join '; ')"

    $mcps = @(Get-AllMcpDefinitions -ConfigFiles $configFiles)
    $mcps = @(Confirm-CustomMcps -Mcps $mcps)

    $encryptedFiles = [System.Collections.ArrayList]::new()
    $pathMappings = [System.Collections.ArrayList]::new()
    $toolEntries = [System.Collections.ArrayList]::new()

    # Configuración sensible principal: se cifra completa.
    foreach ($cfg in $configFiles) {
        $safe = Get-SafeName ((ConvertTo-PortablePath $cfg) -replace '[:\\/$\{\}]','_')
        Add-EncryptedFile -SourcePath $cfg -ArchiveRelPath "encrypted/$safe.enc.json" -LogicalPath "config:$safe" -Password $password -EncryptedFiles $encryptedFiles
    }

    if ($primaryCodexHome) {
        $auth = Join-Path $primaryCodexHome 'auth.json'
        if (Test-Path -LiteralPath $auth) {
            Add-EncryptedFile -SourcePath $auth -ArchiveRelPath 'encrypted/auth.enc.json' -LogicalPath '.codex/auth.json' -Password $password -EncryptedFiles $encryptedFiles
        }

        # Archivos y carpetas no sensibles o necesarios para operación.
        $codexPayload = Join-Path $script:StageRoot 'payload/codex'
        foreach ($entry in @('AGENTS.md','SYSTEM_PROMPT.md','rules','skills','plugins','vendor_imports','version.json')) {
            $src = Join-Path $primaryCodexHome $entry
            $dst = Join-Path $codexPayload $entry
            if (Test-Path -LiteralPath $src) {
                Write-Log -Message "Empaquetando .codex\$entry"
                Copy-ItemPortable -Source $src -Destination $dst
            }
        }

        if ($IncludeSessions) {
            foreach ($entry in @('sessions','archived_sessions','history.jsonl','session_index.jsonl')) {
                $src = Join-Path $primaryCodexHome $entry
                $dst = Join-Path $codexPayload $entry
                if (Test-Path -LiteralPath $src) {
                    Write-Log -Level WARN -Message "Empaquetando historial/sesiones por -IncludeSessions: $entry"
                    Copy-ItemPortable -Source $src -Destination $dst
                }
            }
        }
    }

    $agentsSkills = Join-Path $env:USERPROFILE '.agents\skills'
    if (Test-Path -LiteralPath $agentsSkills) {
        Write-Log -Message 'Empaquetando .agents\skills'
        Copy-ItemPortable -Source $agentsSkills -Destination (Join-Path $script:StageRoot 'payload/agents/skills')
    }

    # Empaquetar herramientas MCP locales/custom confirmadas.
    foreach ($mcp in $mcps) {
        $missing = @($mcp.localPaths | Where-Object { -not (Test-Path -LiteralPath $_) })
        $mcp.missingPaths = @($missing | ForEach-Object { ConvertTo-PortablePath $_ })
        $base = $mcp.inferredBasePath

        if ($mcp.confirmedAction -eq 'bundle-local' -or ($mcp.strategy -eq 'bundle-local' -and $base)) {
            if ($base -and (Test-Path -LiteralPath $base)) {
                $safeName = Get-SafeName $mcp.name
                $archiveRel = "payload/tools/$safeName"
                Write-Log -Message "Empaquetando MCP local $($mcp.name) desde $base"
                Copy-ItemPortable -Source $base -Destination (Join-Path $script:StageRoot $archiveRel)
                $toolEntries.Add([pscustomobject]@{
                    name                 = $mcp.name
                    sourceBasePortable   = ConvertTo-PortablePath $base
                    sourceBaseAbsolute   = $base
                    archivePath          = $archiveRel
                    targetRelativeToCodex= "migrated_tools/$safeName"
                }) | Out-Null
                $pathMappings.Add([pscustomobject]@{
                    sourcePortable = ConvertTo-PortablePath $base
                    sourceAbsolute = $base
                    targetKind     = 'codex-relative'
                    targetRelative = "migrated_tools/$safeName"
                }) | Out-Null
            } else {
                Write-Log -Level WARN -Message "No se pudo empaquetar MCP local $($mcp.name): ruta base no existe: $base"
            }
        }
    }

    $manifest = [ordered]@{
        schemaVersion   = 1
        createdAt       = (Get-Date -Format o)
        createdBy       = $env:USERNAME
        host            = $env:COMPUTERNAME
        codex           = Get-CodexInstallInfo
        codexHomes      = $codexHomes
        configFiles     = @($configFiles | ForEach-Object { ConvertTo-PortablePath $_ })
        commands        = Get-CommandSummary -Names @('codex','node','npm','npx','python','py','uv','uvx','git','winget','dotnet','cargo','dnx')
        mcps            = @($mcps | ForEach-Object {
            [pscustomobject]@{
                name                     = $_.name
                sources                  = @($_.sources | ForEach-Object { ConvertTo-PortablePath $_ })
                command                  = $_.command
                args                     = $_.args
                envKeys                  = $_.envKeys
                tools                    = $_.tools
                localPaths               = @($_.localPaths | ForEach-Object { ConvertTo-PortablePath $_ })
                missingPaths             = $_.missingPaths
                strategy                 = $_.strategy
                confirmedAction          = if ($_.confirmedAction) { $_.confirmedAction } else { $_.strategy }
                inferredBasePathPortable = ConvertTo-PortablePath $_.inferredBasePath
                isCustomLocal            = $_.isCustomLocal
            }
        })
        encryptedFiles  = $encryptedFiles
        tools           = $toolEntries
        pathMappings    = $pathMappings
        includeSessions = [bool]$IncludeSessions
    }

    $reportPath = Join-Path $script:StageRoot 'export-report.txt'
    New-ExportReport -Manifest $manifest -Path $reportPath
    $manifest.fileHashes = Add-ManifestFileHashes -Root $script:StageRoot
    $manifest | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $script:StageRoot 'manifest.json') -Encoding UTF8

    # Incluir logs de la importación dentro del bundle.
    New-Directory -Path (Join-Path $script:StageRoot 'logs')
    Copy-Item -LiteralPath $script:Run.LogPath -Destination (Join-Path $script:StageRoot 'logs/import.log') -Force
    Copy-Item -LiteralPath $script:Run.ErrorPath -Destination (Join-Path $script:StageRoot 'logs/import-errors.log') -Force

    if (Test-Path -LiteralPath $Output) { Remove-Item -LiteralPath $Output -Force }
    Compress-Archive -Path (Join-Path $script:StageRoot '*') -DestinationPath $Output -Force
    Write-Log -Level OK -Message "Bundle generado: $Output"
}

function Test-CodexAppInstalled {
    try {
        $appx = Get-AppxPackage -Name '*OpenAI.Codex*' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($appx) { return $true }
    } catch {}
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        $wg = Invoke-CapturedCommand -FilePath 'winget' -Arguments @('list','--name','Codex') -TimeoutSeconds 60
        if ($wg -and $wg.stdout -match '(?i)\bCodex\b') { return $true }
    }
    return $false
}

function Install-CommandIfMissing {
    param(
        [Parameter(Mandatory)][string]$CommandName,
        [Parameter(Mandatory)][string]$WingetId,
        [Parameter(Mandatory)][string]$DisplayName
    )

    if (Get-Command $CommandName -ErrorAction SilentlyContinue) {
        Write-Log -Level OK -Message "$DisplayName ya existe."
        return
    }

    $choice = Read-Choice -Prompt "$DisplayName no existe. ¿Instalar vía winget?" -Valid @('s','n') -Default 's'
    if ($choice -ne 's') {
        Write-Log -Level WARN -Message "$DisplayName faltante; instalación omitida por usuario."
        return
    }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Log -Level ERROR -Message "winget no disponible; no se puede instalar $DisplayName automáticamente."
        return
    }

    Write-Log -Message "Instalando $DisplayName vía winget: $WingetId"
    & winget install --id $WingetId --accept-package-agreements --accept-source-agreements
}

function Ensure-CodexRuntime {
    Write-Log -Message 'Validando Codex App/CLI y runtimes...'

    if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npm -ErrorAction SilentlyContinue)) {
        Install-CommandIfMissing -CommandName 'node' -WingetId 'OpenJS.NodeJS.LTS' -DisplayName 'Node.js LTS'
    }

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Install-CommandIfMissing -CommandName 'git' -WingetId 'Git.Git' -DisplayName 'Git'
    }

    if (-not (Get-Command python -ErrorAction SilentlyContinue) -and -not (Get-Command py -ErrorAction SilentlyContinue)) {
        Install-CommandIfMissing -CommandName 'python' -WingetId 'Python.Python.3.12' -DisplayName 'Python'
    }

    if (-not (Get-Command uv -ErrorAction SilentlyContinue) -and (Get-Command winget -ErrorAction SilentlyContinue)) {
        $choice = Read-Choice -Prompt 'uv no existe. ¿Instalar Astral uv vía winget?' -Valid @('s','n') -Default 's'
        if ($choice -eq 's') { & winget install --id Astral.uv --accept-package-agreements --accept-source-agreements }
    }

    if (-not (Test-CodexAppInstalled)) {
        $choice = Read-Choice -Prompt 'Codex App no existe. ¿Instalar última versión disponible desde Microsoft Store/winget?' -Valid @('s','n') -Default 's'
        if ($choice -eq 's') {
            if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
                Write-Log -Level ERROR -Message 'winget no disponible; no se puede instalar Codex App automáticamente.'
            } else {
                # Se busca dinámicamente; si winget no resuelve por nombre, se usa el ID oficial de Store como fallback.
                Write-Log -Message 'Instalando Codex App sin fijar versión.'
                & winget install --name Codex --source msstore --accept-package-agreements --accept-source-agreements
                if ($LASTEXITCODE -ne 0) {
                    Write-Log -Level WARN -Message 'Instalación por nombre falló; intentando ID oficial de Microsoft Store.'
                    & winget install --id 9PLM9XGG6VKS --source msstore --accept-package-agreements --accept-source-agreements
                }
            }
        }
    } else {
        Write-Log -Level OK -Message 'Codex App ya existe; no se reinstala.'
    }

    if (-not (Get-Command codex -ErrorAction SilentlyContinue)) {
        $choice = Read-Choice -Prompt 'Codex CLI no existe. ¿Instalar @openai/codex@latest?' -Valid @('s','n') -Default 's'
        if ($choice -eq 's') {
            if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
                Write-Log -Level ERROR -Message 'npm no disponible; no se puede instalar Codex CLI.'
            } else {
                Write-Log -Message 'Instalando Codex CLI última versión: npm install -g @openai/codex@latest'
                & npm install -g '@openai/codex@latest'
            }
        }
    } else {
        Write-Log -Level OK -Message 'Codex CLI ya existe; no se reinstala.'
    }
}

function Backup-IfExists {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $backup = "$Path.backup-$($script:Run.Timestamp)"
    Write-Log -Message "Creando backup: $backup"
    Copy-ItemPortable -Source $Path -Destination $backup
    return $backup
}

function Get-InstallStatePath {
    param([Parameter(Mandatory)][string]$CodexHome)
    return (Join-Path $CodexHome '.codex-migrator-install-state.json')
}

function Read-InstallState {
    param([Parameter(Mandatory)][string]$CodexHome)

    $statePath = Get-InstallStatePath -CodexHome $CodexHome
    if (-not (Test-Path -LiteralPath $statePath)) { return $null }
    try {
        return (Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        Write-Log -Level WARN -Message "No se pudo leer estado de instalación previo: $($_.Exception.Message)"
        return $null
    }
}

function Write-InstallState {
    param(
        [Parameter(Mandatory)][string]$CodexHome,
        [Parameter(Mandatory)]$State
    )

    New-Directory -Path $CodexHome
    $statePath = Get-InstallStatePath -CodexHome $CodexHome
    $State | Add-Member -NotePropertyName updatedAt -NotePropertyValue (Get-Date -Format o) -Force
    $State | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $statePath -Encoding UTF8
}

function Test-InstallStateForBundle {
    param(
        [Parameter()]$State,
        [Parameter(Mandatory)]$Fingerprint
    )

    if (-not $State) { return $false }
    $hashProp = $State.PSObject.Properties['bundleSha256']
    $lenProp = $State.PSObject.Properties['bundleLength']
    if (-not $hashProp -or -not $lenProp) { return $false }
    return ($hashProp.Value -eq $Fingerprint.sha256 -and [int64]$lenProp.Value -eq [int64]$Fingerprint.length)
}

function Copy-ChildrenWithPrompt {
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$TargetDir,
        [Parameter(Mandatory)][string]$Kind
    )

    if (-not (Test-Path -LiteralPath $SourceDir)) { return }
    New-Directory -Path $TargetDir

    foreach ($child in Get-ChildItem -LiteralPath $SourceDir -Force) {
        $target = Join-Path $TargetDir $child.Name
        if (Test-Path -LiteralPath $target) {
            Write-Host ''
            Write-Host "Conflicto $Kind`: $($child.Name)" -ForegroundColor Cyan
            Write-Host "  Destino existente: $target"
            Write-Host "  Importado       : $($child.FullName)"
            $choice = Read-Choice -Prompt '¿Sobrescribir este elemento?' -Valid @('s','n') -Default 'n'
            if ($choice -ne 's') {
                Write-Log -Message "Manteniendo $Kind existente: $($child.Name)"
                continue
            }
            Remove-Item -LiteralPath $target -Recurse -Force
        }
        Write-Log -Message "Restaurando $Kind`: $($child.Name)"
        Copy-ItemPortable -Source $child.FullName -Destination $target
    }
}

function Get-McpBlocks {
    param([Parameter(Mandatory)][string]$Text)

    $lines = $Text -split "`r?`n"
    $blocks = [ordered]@{}
    $current = $null
    foreach ($line in $lines) {
        if ($line -match '^\s*\[(.+?)\]\s*$') {
            $section = $Matches[1]
            $current = $null
            if ($section -like 'mcp_servers.*') {
                $seg = Get-FirstMcpSegment -Remainder ($section.Substring('mcp_servers.'.Length))
                $current = $seg.name
                if (-not $blocks.Contains($current)) { $blocks[$current] = New-Object System.Collections.Generic.List[string] }
            }
        }
        if ($current) { [void]$blocks[$current].Add($line) }
    }
    return $blocks
}

function Remove-McpBlocks {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string[]]$Names
    )

    $lines = $Text -split "`r?`n"
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in $lines) {
        if ($line -match '^\s*\[(.+?)\]\s*$') {
            $section = $Matches[1]
            $skip = $false
            if ($section -like 'mcp_servers.*') {
                $seg = Get-FirstMcpSegment -Remainder ($section.Substring('mcp_servers.'.Length))
                if ($Names -contains $seg.name) { $skip = $true }
            }
        }
        if (-not $skip) { [void]$out.Add($line) }
    }
    return ($out -join [Environment]::NewLine)
}

function Rename-McpBlock {
    param(
        [Parameter(Mandatory)][string]$BlockText,
        [Parameter(Mandatory)][string]$OldName,
        [Parameter(Mandatory)][string]$NewName
    )

    $escaped = [regex]::Escape($OldName)
    $result = $BlockText
    $result = [regex]::Replace($result, "(\[mcp_servers\.)$escaped(?=[\].])", "`$1$NewName")
    $result = [regex]::Replace($result, "(\[mcp_servers\.)['""]$escaped['""](?=[\].])", "`$1$NewName")
    return $result
}

function Merge-McpConfig {
    param(
        [Parameter(Mandatory)][string]$ExistingText,
        [Parameter(Mandatory)][string]$ImportedText
    )

    $existingBlocks = Get-McpBlocks -Text $ExistingText
    $importedBlocks = Get-McpBlocks -Text $ImportedText
    $result = $ExistingText

    foreach ($name in $importedBlocks.Keys) {
        $blockText = ($importedBlocks[$name] -join [Environment]::NewLine).Trim()
        if ([string]::IsNullOrWhiteSpace($blockText)) { continue }

        if ($existingBlocks.Contains($name)) {
            Write-Host ''
            Write-Host "Conflicto MCP: $name" -ForegroundColor Cyan
            Write-Host '  El MCP existe en el destino y también viene en el bundle.'
            $choice = Read-Choice -Prompt 'Acción: s=sobrescribir, m=mantener, r=renombrar importado' -Valid @('s','m','r') -Default 'm'
            switch ($choice) {
                's' {
                    $result = Remove-McpBlocks -Text $result -Names @($name)
                    $result = $result.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine + $blockText + [Environment]::NewLine
                    Write-Log -Message "MCP sobrescrito: $name"
                }
                'm' {
                    Write-Log -Message "MCP mantenido en destino: $name"
                }
                'r' {
                    $newName = "$name-imported"
                    $renamed = Rename-McpBlock -BlockText $blockText -OldName $name -NewName $newName
                    $result = $result.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine + $renamed + [Environment]::NewLine
                    Write-Log -Message "MCP importado con nombre alternativo: $newName"
                }
            }
        } else {
            $result = $result.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine + $blockText + [Environment]::NewLine
            Write-Log -Message "MCP nuevo agregado: $name"
        }
    }

    return $result
}

function Rewrite-ImportedPaths {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)]$Manifest,
        [Parameter(Mandatory)][string]$CodexHome
    )

    $rewritten = $Text

    foreach ($mapping in @($Manifest.pathMappings)) {
        $sourceAbs = $mapping.sourceAbsolute
        $sourcePortable = $mapping.sourcePortable
        $target = if ($mapping.targetKind -eq 'codex-relative') {
            Join-Path $CodexHome $mapping.targetRelative
        } else {
            ConvertFrom-PortablePath $mapping.targetRelative
        }
        if ($sourceAbs) {
            $rewritten = $rewritten.Replace($sourceAbs, $target)
            $rewritten = $rewritten.Replace($sourceAbs.Replace('\','\\'), $target.Replace('\','\\'))
        }
        if ($sourcePortable) {
            $rewritten = $rewritten.Replace($sourcePortable, $target)
            $rewritten = $rewritten.Replace($sourcePortable.Replace('\','\\'), $target.Replace('\','\\'))
        }
    }

    # Expandir tokens portables residuales.
    $rewritten = ConvertFrom-PortablePath $rewritten
    return $rewritten
}

function Restore-EncryptedFileContent {
    param(
        [Parameter(Mandatory)][string]$BundleRoot,
        [Parameter(Mandatory)]$EncryptedFile,
        [Parameter(Mandatory)][string]$Password
    )

    $archivePath = Join-Path $BundleRoot ($EncryptedFile.archivePath -replace '/', '\')
    $envelope = Get-Content -LiteralPath $archivePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $bytes = Unprotect-Bytes -Envelope $envelope -Password $Password
    return [System.Text.Encoding]::UTF8.GetString($bytes)
}

function Get-ValidatedBundlePassword {
    param(
        [Parameter(Mandatory)][string]$BundleRoot,
        [Parameter(Mandatory)]$Manifest,
        [Parameter()][int]$MaxAttempts = 3
    )

    $encrypted = @($Manifest.encryptedFiles)
    if ($encrypted.Count -eq 0) { return $null }

    # Si la contraseña llega por parámetro, no la repetimos interactivamente: se valida una vez.
    if ($SecretPassword) {
        try {
            [void](Restore-EncryptedFileContent -BundleRoot $BundleRoot -EncryptedFile $encrypted[0] -Password $SecretPassword)
            return $SecretPassword
        } catch {
            Write-ErrorLog -Message 'La contraseña indicada en -SecretPassword no pudo descifrar el bundle.' -ErrorRecord $_
            throw 'Contraseña inválida para los secretos del bundle.'
        }
    }

    if ($NonInteractive) {
        Write-Log -Level WARN -Message 'El bundle contiene secretos cifrados, pero no se proporcionó -SecretPassword en modo -NonInteractive.'
        return $null
    }

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        $remaining = $MaxAttempts - $attempt
        $password = Get-PlainPassword
        if (-not $password) {
            Write-Log -Level WARN -Message "No se ingresó contraseña. Intentos restantes: $remaining"
            continue
        }

        try {
            [void](Restore-EncryptedFileContent -BundleRoot $BundleRoot -EncryptedFile $encrypted[0] -Password $password)
            if ($attempt -gt 1) {
                Write-Log -Level OK -Message 'Contraseña correcta. Continuando restauración de secretos.'
            }
            return $password
        } catch {
            if ($remaining -gt 0) {
                Write-Log -Level WARN -Message "Contraseña inválida. Te quedan $remaining intento(s)."
            } else {
                Write-ErrorLog -Message 'Se agotaron los 3 intentos de contraseña para descifrar el bundle.' -ErrorRecord $_
            }
        }
    }

    throw 'Proceso cancelado: contraseña inválida luego de 3 intentos.'
}

function Import-CodexBundle {
    Initialize-Logs -Operation 'install'
    if (-not $Bundle) { throw 'Debes indicar -Bundle para el modo instalar.' }
    $bundlePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Bundle)
    if (-not (Test-Path -LiteralPath $bundlePath)) { throw "Bundle no existe: $bundlePath" }

    Write-Log -Message "Instalando desde bundle: $bundlePath"
    $fingerprint = Get-BundleFingerprint -BundlePath $bundlePath
    Write-Log -Message "Fingerprint bundle SHA-256: $($fingerprint.sha256)"
    Ensure-CodexRuntime

    $extractRoot = Expand-BundleWithCache -BundlePath $bundlePath -Fingerprint $fingerprint

    $manifestPath = Join-Path $extractRoot 'manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { throw 'El bundle no contiene manifest.json.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
    $agentsHome = Join-Path $env:USERPROFILE '.agents'
    New-Directory -Path $codexHome
    New-Directory -Path $agentsHome

    $installState = Read-InstallState -CodexHome $codexHome
    $sameBundleState = Test-InstallStateForBundle -State $installState -Fingerprint $fingerprint
    $payloadAlreadyRestored = $false
    $secretsAlreadyRestored = $false
    if ($sameBundleState) {
        $payloadProp = $installState.PSObject.Properties['payloadRestored']
        $secretsProp = $installState.PSObject.Properties['secretsRestored']
        $payloadAlreadyRestored = [bool]($payloadProp -and $payloadProp.Value)
        $secretsAlreadyRestored = [bool]($secretsProp -and $secretsProp.Value)
    }

    if ($payloadAlreadyRestored) {
        Write-Log -Level OK -Message 'Este mismo bundle ya restauró payload no sensible previamente. Se omite copia repetida y se continúa con secretos pendientes.'
    } else {
        Backup-IfExists -Path $codexHome | Out-Null
        Backup-IfExists -Path $agentsHome | Out-Null

        # Restaurar payload no sensible con resolución granular.
        $payloadCodex = Join-Path $extractRoot 'payload/codex'
        if (Test-Path -LiteralPath $payloadCodex) {
            Copy-ChildrenWithPrompt -SourceDir (Join-Path $payloadCodex 'skills') -TargetDir (Join-Path $codexHome 'skills') -Kind 'skill Codex'
            Copy-ChildrenWithPrompt -SourceDir (Join-Path $payloadCodex 'plugins') -TargetDir (Join-Path $codexHome 'plugins') -Kind 'plugin Codex'
            Copy-ChildrenWithPrompt -SourceDir (Join-Path $payloadCodex 'rules') -TargetDir (Join-Path $codexHome 'rules') -Kind 'regla Codex'
            Copy-ChildrenWithPrompt -SourceDir (Join-Path $payloadCodex 'vendor_imports') -TargetDir (Join-Path $codexHome 'vendor_imports') -Kind 'vendor_import'

            foreach ($file in @('AGENTS.md','SYSTEM_PROMPT.md','version.json')) {
                $src = Join-Path $payloadCodex $file
                if (Test-Path -LiteralPath $src) {
                    $dst = Join-Path $codexHome $file
                    if (Test-Path -LiteralPath $dst) {
                        $choice = Read-Choice -Prompt "$file ya existe. ¿Sobrescribir?" -Valid @('s','n') -Default 'n'
                        if ($choice -ne 's') { continue }
                    }
                    Copy-Item -LiteralPath $src -Destination $dst -Force
                    Write-Log -Message "Archivo restaurado: $dst"
                }
            }
        }

        $payloadAgentsSkills = Join-Path $extractRoot 'payload/agents/skills'
        if (Test-Path -LiteralPath $payloadAgentsSkills) {
            Copy-ChildrenWithPrompt -SourceDir $payloadAgentsSkills -TargetDir (Join-Path $agentsHome 'skills') -Kind 'skill global'
        }

        # Restaurar herramientas locales/custom.
        foreach ($tool in @($manifest.tools)) {
            $src = Join-Path $extractRoot ($tool.archivePath -replace '/', '\')
            $dst = Join-Path $codexHome $tool.targetRelativeToCodex
            if (Test-Path -LiteralPath $src) {
                if (Test-Path -LiteralPath $dst) {
                    $choice = Read-Choice -Prompt "Herramienta MCP local $($tool.name) ya existe. ¿Sobrescribir?" -Valid @('s','n') -Default 'n'
                    if ($choice -ne 's') { continue }
                    Remove-Item -LiteralPath $dst -Recurse -Force
                }
                Copy-ItemPortable -Source $src -Destination $dst
                Write-Log -Message "Herramienta MCP restaurada: $($tool.name) => $dst"
            }
        }

        $installState = [pscustomobject]@{
            bundleSha256    = $fingerprint.sha256
            bundleLength    = $fingerprint.length
            payloadRestored = $true
            secretsRestored = $false
            sourceBundle    = $bundlePath
            updatedAt       = (Get-Date -Format o)
        }
        Write-InstallState -CodexHome $codexHome -State $installState
        Write-Log -Level OK -Message 'Estado de instalación guardado: payload no sensible restaurado.'
    }

    $password = $null
    if (@($manifest.encryptedFiles).Count -gt 0) {
        if ($secretsAlreadyRestored) {
            Write-Log -Level OK -Message 'Los secretos/configuración cifrada de este bundle ya fueron restaurados previamente. Se omite descifrado.'
        } else {
            $password = Get-ValidatedBundlePassword -BundleRoot $extractRoot -Manifest $manifest -MaxAttempts 3
            if (-not $password) {
                Write-Log -Level WARN -Message 'No se proporcionó contraseña; se omite restauración de secretos/configuración cifrada.'
            }
        }
    }

    if ($password) {
        $encryptedFailures = 0
        foreach ($enc in @($manifest.encryptedFiles)) {
            try {
                if ($enc.logicalPath -like 'config:*') {
                    $importedConfig = Restore-EncryptedFileContent -BundleRoot $extractRoot -EncryptedFile $enc -Password $password
                    $importedConfig = Rewrite-ImportedPaths -Text $importedConfig -Manifest $manifest -CodexHome $codexHome
                    $targetConfig = Join-Path $codexHome 'config.toml'
                    if (Test-Path -LiteralPath $targetConfig) {
                        $existing = Get-Content -LiteralPath $targetConfig -Raw -Encoding UTF8
                        $merged = Merge-McpConfig -ExistingText $existing -ImportedText $importedConfig
                        Set-Content -LiteralPath $targetConfig -Value $merged -Encoding UTF8
                    } else {
                        Set-Content -LiteralPath $targetConfig -Value $importedConfig -Encoding UTF8
                    }
                    Write-Log -Level OK -Message "Configuración restaurada/mezclada: $targetConfig"
                } elseif ($enc.logicalPath -eq '.codex/auth.json') {
                    $targetAuth = Join-Path $codexHome 'auth.json'
                    if (Test-Path -LiteralPath $targetAuth) {
                        $choice = Read-Choice -Prompt 'auth.json ya existe. ¿Sobrescribir sesión/tokens de Codex?' -Valid @('s','n') -Default 'n'
                        if ($choice -ne 's') { continue }
                    }
                    $content = Restore-EncryptedFileContent -BundleRoot $extractRoot -EncryptedFile $enc -Password $password
                    Set-Content -LiteralPath $targetAuth -Value $content -Encoding UTF8
                    Write-Log -Level OK -Message 'auth.json restaurado.'
                }
            } catch {
                $encryptedFailures++
                Write-ErrorLog -Message "Error restaurando archivo cifrado $($enc.logicalPath)" -ErrorRecord $_
            }
        }
        if ($encryptedFailures -eq 0) {
            $installState = Read-InstallState -CodexHome $codexHome
            if (-not $installState) {
                $installState = [pscustomobject]@{
                    bundleSha256    = $fingerprint.sha256
                    bundleLength    = $fingerprint.length
                    payloadRestored = $payloadAlreadyRestored
                    secretsRestored = $false
                    sourceBundle    = $bundlePath
                    updatedAt       = (Get-Date -Format o)
                }
            }
            $installState | Add-Member -NotePropertyName bundleSha256 -NotePropertyValue $fingerprint.sha256 -Force
            $installState | Add-Member -NotePropertyName bundleLength -NotePropertyValue $fingerprint.length -Force
            $installState | Add-Member -NotePropertyName secretsRestored -NotePropertyValue $true -Force
            Write-InstallState -CodexHome $codexHome -State $installState
            Write-Log -Level OK -Message 'Estado de instalación actualizado: secretos/configuración cifrada restaurados.'
        }
    }

    # Validaciones finales.
    Write-Log -Message 'Validando instalación final...'
    $codexVersion = Invoke-CapturedCommand -FilePath 'codex' -Arguments @('--version') -TimeoutSeconds 15
    if ($codexVersion) {
        Write-Log -Level OK -Message "codex --version => $(($codexVersion.stdout + $codexVersion.stderr).Trim())"
    } else {
        Write-Log -Level WARN -Message 'No se pudo ejecutar codex --version.'
    }

    if (Test-CodexAppInstalled) {
        Write-Log -Level OK -Message 'Codex App detectada.'
    } else {
        Write-Log -Level WARN -Message 'Codex App no detectada después de instalación/restauración.'
    }

    $targetConfigFinal = Join-Path $codexHome 'config.toml'
    if (Test-Path -LiteralPath $targetConfigFinal) {
        $finalText = Get-Content -LiteralPath $targetConfigFinal -Raw -Encoding UTF8
        $finalMcps = @(Get-McpDefinitionsFromToml -ConfigPath $targetConfigFinal)
        $broken = @()
        foreach ($mcp in $finalMcps) {
            foreach ($p in @($mcp.localPaths)) {
                if ($p -match '^[A-Za-z]:\\' -and -not (Test-Path -LiteralPath $p)) {
                    $broken += "$($mcp.name): $p"
                }
            }
        }
        if ($broken.Count -gt 0) {
            Write-Log -Level WARN -Message "MCPs con rutas locales faltantes:`n$($broken -join [Environment]::NewLine)"
        } else {
            Write-Log -Level OK -Message "Rutas MCP locales validadas en $targetConfigFinal"
        }
    }

    Write-Log -Level OK -Message 'Instalación/restauración finalizada.'
}

if ($Help -or [string]::IsNullOrWhiteSpace($Modo)) {
    Show-UserHelp
    return
}

try {
    switch ($Modo) {
        'importar' { Export-CodexBundle }
        'instalar' { Import-CodexBundle }
    }
} catch {
    if (-not $script:Run.LogPath) { Initialize-Logs -Operation $Modo }
    Write-ErrorLog -Message "Fallo fatal: $($_.Exception.Message)" -ErrorRecord $_
    throw
}
