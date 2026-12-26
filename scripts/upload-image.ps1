[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Tag
)

$ErrorActionPreference = 'Stop'

function Write-Log {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR')]
        [string]$Level,
        [Parameter(Mandatory)]
        [string]$Message
    )

    $color = switch ($Level) {
        'OK' { 'Green' }
        'WARN' { 'Yellow' }
        'ERROR' { 'Red' }
        default { 'Cyan' }
    }

    Write-Host "[$(Get-Date -Format 'HH:mm:ss')] " -NoNewline -ForegroundColor DarkGray
    Write-Host "[$Level] " -NoNewline -ForegroundColor $color
    Write-Host $Message
}

$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$dockerfilePath = Join-Path $projectRoot 'Dockerfile'
$workspaceRoot = Split-Path -Parent $projectRoot
$animeGlassRoot = Join-Path $workspaceRoot 'anime-glass'
$envPath = Join-Path $animeGlassRoot '.env'
$defaultImageName = 'zot.pedromartz.com/anime-glass/jikan-rest'
$defaultTag = '4.2.4'
$registryUsername = 'appuru'

function Get-DotEnvValue {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match "^\s*$([regex]::Escape($Name))\s*=(.*)$") {
            $value = $Matches[1].Trim()
            if ($value.Length -ge 2) {
                $first = $value[0]
                $last = $value[$value.Length - 1]
                if (($first -eq '"' -and $last -eq '"') -or
                    ($first -eq "'" -and $last -eq "'")) {
                    $value = $value.Substring(1, $value.Length - 2)
                }
            }

            return $value
        }
    }

    return $null
}

function Invoke-JikanDockerCommand {
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments
    )

    & $script:dockerPath @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Docker terminó con código $LASTEXITCODE."
    }
}

function Invoke-JikanDockerRegistryLogin {
    param(
        [Parameter(Mandatory)]
        [string]$RegistryHost,
        [Parameter(Mandatory)]
        [string]$Username,
        [Parameter(Mandatory)]
        [string]$Password
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $script:dockerPath
    $startInfo.Arguments = "login --username $Username --password-stdin $RegistryHost"
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) {
        throw "No se pudo iniciar Docker para autenticar en $RegistryHost."
    }

    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.StandardInput.Write($Password)
    $process.StandardInput.Close()
    $process.WaitForExit()

    $null = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    if ($process.ExitCode -ne 0) {
        $details = if ($stderr) { " $($stderr.Trim())" } else { '' }
        throw "Docker login terminó con código $($process.ExitCode).$details"
    }

    if ($stderr) {
        Write-Log WARN "Docker: $($stderr.Trim())"
    }
}

Write-Host ''
Write-Host ' Publicación de imagen Docker de Jikan' -ForegroundColor White
Write-Host ' ─────────────────────────────────────' -ForegroundColor DarkGray

try {
    Write-Log INFO 'Validando configuración de publicación…'

    if ([string]::IsNullOrWhiteSpace($Tag)) {
        $Tag = $defaultTag
    }
    if ($Tag -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$') {
        throw "El tag de Docker no es válido: $Tag"
    }

    $imageName = if ([string]::IsNullOrWhiteSpace($env:IMAGE_NAME)) {
        $defaultImageName
    }
    else {
        $env:IMAGE_NAME.Trim()
    }
    $registryHost = ($imageName -split '/', 2)[0]
    if ($registryHost -notmatch '^[A-Za-z0-9.-]+(?::\d+)?$') {
        throw "No se pudo determinar un registry válido desde IMAGE_NAME: $imageName"
    }
    if (-not (Test-Path -LiteralPath $dockerfilePath -PathType Leaf)) {
        throw "No se encontró el Dockerfile: $dockerfilePath"
    }

    $dockerCommand = Get-Command docker -CommandType Application -ErrorAction Stop |
        Select-Object -First 1
    $dockerPath = [string]$dockerCommand.Path
    if ([string]::IsNullOrWhiteSpace($dockerPath)) {
        throw 'No se pudo resolver la ruta del ejecutable de Docker.'
    }

    $fullImageName = "${imageName}:$Tag"
    Write-Log OK "Imagen destino: $fullImageName"
    Write-Log INFO "Dockerfile: $dockerfilePath"
    Write-Log INFO "Contexto de build: $projectRoot"

    $registryPassword = $env:REGISTRY_PASSWORD
    if ([string]::IsNullOrEmpty($registryPassword)) {
        $registryPassword = Get-DotEnvValue -Path $envPath -Name 'REGISTRY_PASSWORD'
    }
    if (-not [string]::IsNullOrEmpty($registryPassword)) {
        Write-Log OK 'Credencial del registry cargada desde el entorno o anime-glass/.env.'
    }
    if ([string]::IsNullOrEmpty($registryPassword)) {
        Write-Log WARN 'No se encontró REGISTRY_PASSWORD; se solicitará de forma segura.'
        $securePassword = Read-Host "Ingrese la contraseña del registry $registryHost" -AsSecureString
        $passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
        try {
            $registryPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
        }
    }
    if ([string]::IsNullOrEmpty($registryPassword)) {
        throw 'Debe ingresar una contraseña válida.'
    }

    Write-Log INFO "Construyendo $fullImageName…"
    Invoke-JikanDockerCommand -Arguments @(
        'build',
        '--file', $dockerfilePath,
        '--tag', $fullImageName,
        $projectRoot
    )
    Write-Log OK 'Imagen construida.'

    Write-Log INFO "Autenticando en $registryHost…"
    Invoke-JikanDockerRegistryLogin `
        -RegistryHost $registryHost `
        -Username $registryUsername `
        -Password $registryPassword
    $registryPassword = $null
    Write-Log OK "Autenticación correcta en $registryHost."

    Write-Log INFO "Publicando $fullImageName…"
    Invoke-JikanDockerCommand -Arguments @('push', $fullImageName)

    Write-Log OK "Publicación completada: $fullImageName"
}
catch {
    Write-Log ERROR $_.Exception.Message
    throw
}
finally {
    $registryPassword = $null
}
