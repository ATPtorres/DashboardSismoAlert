param(
    [string]$Port = "AUTO",
    [int]$Baud = 115200,
    [string]$ConfigFile = "",
    [string]$OutFile = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# Salida por archivo cuando -OutFile esta definido.
# Motivo: en Windows el pipe de proc_open() de PHP no admode lectura no bloqueante
# (stream_set_blocking falla y stream_select reporta "legible" sin que lo este), asi que
# fread() se colgaba hasta 30 s. El colector lee este archivo por el final, que nunca bloquea.
# Sin -OutFile se escribe a la consola (modo manual / Monitor serie de pruebas).
function Write-StreamLine {
    param([string]$Line)
    if ($script:OutFile) {
        try {
            $enc = New-Object System.Text.UTF8Encoding($false)
            # Techo de 4 MB: a 4 lineas/s el archivo creceria ~200 MB/dia. Como el lector
            # es el unico escritor, truncarlo es seguro; el colector detecta que el archivo
            # se achico (offset > tamano) y vuelve a leer desde el inicio.
            if ((Test-Path -LiteralPath $script:OutFile) -and (Get-Item -LiteralPath $script:OutFile).Length -gt 4MB) {
                [System.IO.File]::WriteAllText($script:OutFile, '', $enc)
            }
            [System.IO.File]::AppendAllText($script:OutFile, $Line + "`r`n", $enc)
        } catch {
            # Un fallo de escritura nunca debe tumbar el lector: el serie sigue leyendose.
        }
    } else {
        [Console]::Out.WriteLine($Line)
        [Console]::Out.Flush()
    }
}

function Emit-Status {
    param([string]$Status, [string]$PortName, [string]$Detail)
    $obj = @{
        _collectorStatus = $Status
        port = if ($PortName) { $PortName } else { $null }
        detail = $Detail
    } | ConvertTo-Json -Compress
    Write-StreamLine -Line $obj
}

function Get-DesiredPort {
    param([string]$DefaultPort, [string]$CfgPath)
    if ($CfgPath -and (Test-Path -LiteralPath $CfgPath)) {
        try {
            $cfg = Get-Content -LiteralPath $CfgPath -Raw | ConvertFrom-Json
            if ($cfg.port -and ($cfg.port -eq "AUTO" -or $cfg.port -match '^COM\d+$')) {
                return [string]$cfg.port
            }
        } catch {}
    }
    if ($DefaultPort) { return $DefaultPort }
    return "AUTO"
}

function Find-Esp32Port {
    try {
        $pnp = Get-CimInstance Win32_PnPEntity -Filter "Name LIKE '%(COM%)'" -ErrorAction SilentlyContinue
        if ($pnp) {
            foreach ($dev in $pnp) {
                $name = [string]$dev.Name
                $mfg = [string]$dev.Manufacturer
                if ($name -match '(CP210|CH340|CH341|CH9102|Silicon Labs|Espressif|USB-SERIAL|USB Serial|Prolific|FTDI|PL2303|UART|JTAG)' -or $mfg -match '(Silicon Labs|wch\.cn|Espressif|FTDI|Prolific)') {
                    if ($name -match '\((COM\d+)\)') {
                        return $Matches[1]
                    }
                }
            }
        }
    } catch {}

    # No se adivina un puerto genérico: COM1, puertos de placa base o Bluetooth no
    # son el ESP32. Si el adaptador no se detecta por PnP, fija SERIAL_PORT=COMx.
    # Devolver null permite seguir esperando y detectar el dispositivo al enchufarlo.
    return $null
}

$lastStatus = ""
while ($true) {
    $desired = Get-DesiredPort -DefaultPort $Port -CfgPath $ConfigFile
    $targetPort = if ($desired -eq "AUTO") { Find-Esp32Port } else { $desired }

    if (-not $targetPort) {
        if ($lastStatus -ne "SIN DISPOSITIVO") {
            Emit-Status -Status "SIN DISPOSITIVO" -PortName "" -Detail "Ningun puerto serial ESP32 detectado"
            $lastStatus = "SIN DISPOSITIVO"
        }
        Start-Sleep -Milliseconds 1500
        continue
    }

    $sp = $null
    try {
        $sp = New-Object System.IO.Ports.SerialPort($targetPort, $Baud, [System.IO.Ports.Parity]::None, 8, [System.IO.Ports.StopBits]::One)
        $sp.ReadTimeout = 500
        $sp.DtrEnable = $false
        $sp.RtsEnable = $false
        $sp.NewLine = "`n"
        $sp.Open()

        Emit-Status -Status "CONECTADO" -PortName $targetPort -Detail "Puerto $targetPort abierto a $Baud bps"
        $lastStatus = "CONECTADO"
        $lastDataAt = Get-Date
        $lastSinDatosAt = [DateTime]::MinValue
        $lastScanAt = Get-Date

        while ($sp.IsOpen) {
            $newDesired = Get-DesiredPort -DefaultPort $Port -CfgPath $ConfigFile
            if ($newDesired -ne $desired) {
                break
            }

            # En modo AUTO, si aparece otro puerto USB-serial (p. ej. el ESP32 se
            # enchufó después de abrir un puerto equivocado), se cierra y reabre.
            if ($desired -eq "AUTO" -and ((Get-Date) - $lastScanAt).TotalMilliseconds -ge 3000) {
                $lastScanAt = Get-Date
                $hinted = Find-Esp32Port
                if ($hinted -and $hinted -ne $targetPort) {
                    break
                }
            }

            try {
                $line = $sp.ReadLine().Trim()
                if ($line.StartsWith("{") -and $line.EndsWith("}")) {
                    Write-StreamLine -Line $line
                    $lastDataAt = Get-Date
                    $lastStatus = "RECIBIENDO TELEMETRÍA"
                }
            } catch [System.TimeoutException] {
                $elapsed = ((Get-Date) - $lastDataAt).TotalMilliseconds
                # Se repite cada 2 s para que el colector pueda medir el tiempo sin datos.
                if ($elapsed -ge 3500 -and ((Get-Date) - $lastSinDatosAt).TotalMilliseconds -ge 2000) {
                    Emit-Status -Status "SIN DATOS" -PortName $targetPort -Detail ("Puerto abierto sin telemetria desde hace {0:N1} s" -f ($elapsed / 1000))
                    $lastStatus = "SIN DATOS"
                    $lastSinDatosAt = Get-Date
                }
            }
        }
    } catch {
        $msg = $_.Exception.Message
        if ($lastStatus -ne "ERROR DE COMUNICACIÓN") {
            Emit-Status -Status "ERROR DE COMUNICACIÓN" -PortName $targetPort -Detail $msg
            $lastStatus = "ERROR DE COMUNICACIÓN"
        }
        Start-Sleep -Milliseconds 1500
    } finally {
        if ($sp) {
            try { if ($sp.IsOpen) { $sp.Close() } } catch {}
            try { $sp.Dispose() } catch {}
        }
    }
}
