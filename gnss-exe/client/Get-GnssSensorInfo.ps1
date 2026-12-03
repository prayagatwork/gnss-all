param(
    [string]$PortName = "",
    [int[]]$BaudRates = @(9600, 115200, 38400, 57600, 4800),
    [int]$CaptureSeconds = 25,
    [string]$OutputPath = ""
)

$ErrorActionPreference = "Continue"

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $OutputPath = Join-Path (Get-Location) "gnss_sensor_result_$stamp.txt"
}

$lines = New-Object 'System.Collections.Generic.List[string]'
$rawNmea = New-Object 'System.Collections.Generic.List[string]'

function Add-ReportLine {
    param([string]$Text = "")
    $script:lines.Add($Text) | Out-Null
}

function Add-Section {
    param([string]$Title)
    Add-ReportLine ""
    Add-ReportLine "============================================================"
    Add-ReportLine $Title
    Add-ReportLine "============================================================"
}

function Convert-NmeaCoordinate {
    param(
        [string]$Value,
        [string]$Direction
    )

    if ([string]::IsNullOrWhiteSpace($Value) -or [string]::IsNullOrWhiteSpace($Direction)) {
        return $null
    }

    try {
        $raw = [double]::Parse($Value, [System.Globalization.CultureInfo]::InvariantCulture)
        $degrees = [math]::Floor($raw / 100)
        $minutes = $raw - ($degrees * 100)
        $decimal = $degrees + ($minutes / 60)
        if ($Direction -eq "S" -or $Direction -eq "W") {
            $decimal = -1 * $decimal
        }
        return [math]::Round($decimal, 8)
    }
    catch {
        return $null
    }
}

function Get-NmeaBody {
    param([string]$Sentence)
    if ([string]::IsNullOrWhiteSpace($Sentence)) {
        return $null
    }

    $clean = $Sentence.Trim()
    $dollar = $clean.IndexOf('$')
    if ($dollar -ge 0) {
        $clean = $clean.Substring($dollar)
    }

    if (-not $clean.StartsWith('$')) {
        return $null
    }

    $star = $clean.IndexOf('*')
    if ($star -gt 0) {
        $clean = $clean.Substring(1, $star - 1)
    }
    else {
        $clean = $clean.Substring(1)
    }

    return $clean
}

function Test-NmeaChecksum {
    param([string]$Sentence)

    $clean = $Sentence.Trim()
    $dollar = $clean.IndexOf('$')
    if ($dollar -ge 0) {
        $clean = $clean.Substring($dollar)
    }

    if (-not $clean.StartsWith('$') -or -not $clean.Contains('*')) {
        return "not present"
    }

    try {
        $star = $clean.IndexOf('*')
        $body = $clean.Substring(1, $star - 1)
        $expected = $clean.Substring($star + 1, 2).ToUpperInvariant()
        $actualValue = 0
        foreach ($ch in $body.ToCharArray()) {
            $actualValue = $actualValue -bxor [byte][char]$ch
        }
        $actual = "{0:X2}" -f $actualValue
        if ($actual -eq $expected) {
            return "ok"
        }
        return "bad expected=$expected actual=$actual"
    }
    catch {
        return "bad"
    }
}

function Parse-Nmea {
    param([System.Collections.Generic.List[string]]$Sentences)

    $summary = [ordered]@{
        TotalLines = $Sentences.Count
        ValidChecksum = 0
        BadChecksum = 0
        MissingChecksum = 0
        Talkers = @{}
        SentenceTypes = @{}
        LatestLatitude = $null
        LatestLongitude = $null
        LatestUtcTime = ""
        LatestDate = ""
        RmcStatus = ""
        RmcMode = ""
        RmcNavigationStatus = ""
        GgaFixQuality = ""
        GgaSatellitesUsed = ""
        GgaHdop = ""
        GgaAltitudeMeters = ""
        GgaGeoidSeparationMeters = ""
        GsaFixType = ""
        GsaUsedSatellites = New-Object 'System.Collections.Generic.HashSet[string]'
        GsaPdop = ""
        GsaHdop = ""
        GsaVdop = ""
        SatellitesInViewByTalker = @{}
        SatellitesWithSignal = New-Object 'System.Collections.Generic.HashSet[string]'
        SatellitesWithoutSignal = New-Object 'System.Collections.Generic.HashSet[string]'
        MaxCn0 = $null
        AntennaStatusMessages = New-Object 'System.Collections.Generic.List[string]'
    }

    foreach ($sentence in $Sentences) {
        $checksum = Test-NmeaChecksum $sentence
        if ($checksum -eq "ok") {
            $summary.ValidChecksum++
        }
        elseif ($checksum -eq "not present") {
            $summary.MissingChecksum++
        }
        else {
            $summary.BadChecksum++
        }

        $body = Get-NmeaBody $sentence
        if ($null -eq $body) {
            continue
        }

        $parts = $body.Split(',')
        if ($parts.Count -eq 0) {
            continue
        }

        $id = $parts[0]
        if ($id.Length -ge 2) {
            $talker = $id.Substring(0, 2)
            if (-not $summary.Talkers.Contains($talker)) {
                $summary.Talkers[$talker] = 0
            }
            $summary.Talkers[$talker]++
        }

        $type = $id
        if ($id.Length -ge 5 -and -not $id.StartsWith("P")) {
            $type = $id.Substring($id.Length - 3)
        }

        if (-not $summary.SentenceTypes.Contains($type)) {
            $summary.SentenceTypes[$type] = 0
        }
        $summary.SentenceTypes[$type]++

        switch ($type) {
            "RMC" {
                if ($parts.Count -ge 10) {
                    $summary.LatestUtcTime = $parts[1]
                    $summary.RmcStatus = $parts[2]
                    $lat = Convert-NmeaCoordinate $parts[3] $parts[4]
                    $lon = Convert-NmeaCoordinate $parts[5] $parts[6]
                    if ($null -ne $lat) { $summary.LatestLatitude = $lat }
                    if ($null -ne $lon) { $summary.LatestLongitude = $lon }
                    $summary.LatestDate = $parts[9]
                    if ($parts.Count -ge 13) { $summary.RmcMode = $parts[12] }
                    if ($parts.Count -ge 14) { $summary.RmcNavigationStatus = $parts[13] }
                }
            }
            "GGA" {
                if ($parts.Count -ge 10) {
                    $summary.LatestUtcTime = $parts[1]
                    $lat = Convert-NmeaCoordinate $parts[2] $parts[3]
                    $lon = Convert-NmeaCoordinate $parts[4] $parts[5]
                    if ($null -ne $lat) { $summary.LatestLatitude = $lat }
                    if ($null -ne $lon) { $summary.LatestLongitude = $lon }
                    $summary.GgaFixQuality = $parts[6]
                    $summary.GgaSatellitesUsed = $parts[7]
                    $summary.GgaHdop = $parts[8]
                    $summary.GgaAltitudeMeters = $parts[9]
                    if ($parts.Count -ge 12) { $summary.GgaGeoidSeparationMeters = $parts[11] }
                }
            }
            "GSA" {
                if ($parts.Count -ge 18) {
                    $summary.GsaFixType = $parts[2]
                    for ($i = 3; $i -le 14; $i++) {
                        if (-not [string]::IsNullOrWhiteSpace($parts[$i])) {
                            $summary.GsaUsedSatellites.Add($parts[$i]) | Out-Null
                        }
                    }
                    $summary.GsaPdop = $parts[15]
                    $summary.GsaHdop = $parts[16]
                    $summary.GsaVdop = $parts[17]
                }
            }
            "GSV" {
                if ($parts.Count -ge 4) {
                    $talker = $id.Substring(0, 2)
                    $inView = $parts[3]
                    if (-not [string]::IsNullOrWhiteSpace($inView)) {
                        $summary.SatellitesInViewByTalker[$talker] = $inView
                    }

                    $idx = 4
                    while (($idx + 3) -lt $parts.Count) {
                        $sv = $parts[$idx]
                        $cn0 = $parts[$idx + 3]
                        if (-not [string]::IsNullOrWhiteSpace($sv)) {
                            $key = "$talker-$sv"
                            if ([string]::IsNullOrWhiteSpace($cn0)) {
                                $summary.SatellitesWithoutSignal.Add($key) | Out-Null
                            }
                            else {
                                $summary.SatellitesWithSignal.Add($key) | Out-Null
                                try {
                                    $cn0Value = [int]$cn0
                                    if ($null -eq $summary.MaxCn0 -or $cn0Value -gt $summary.MaxCn0) {
                                        $summary.MaxCn0 = $cn0Value
                                    }
                                }
                                catch {}
                            }
                        }
                        $idx += 4
                    }
                }
            }
            default {
                if ($id -eq "PQTMANTENNASTATUS") {
                    $summary.AntennaStatusMessages.Add($sentence.Trim()) | Out-Null
                }
            }
        }
    }

    return $summary
}

function Write-KeyValue {
    param(
        [string]$Key,
        [object]$Value
    )
    if ($null -eq $Value -or "$Value" -eq "") {
        Add-ReportLine ("{0}: {1}" -f $Key, "not found")
    }
    else {
        Add-ReportLine ("{0}: {1}" -f $Key, $Value)
    }
}

Add-ReportLine "GNSS / External GPS Sensor Diagnostic Report"
Add-ReportLine ("Generated local time: {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"))
Add-ReportLine ("Output file: {0}" -f $OutputPath)

Add-Section "Computer Information"
try {
    $os = Get-CimInstance Win32_OperatingSystem
    $computer = Get-CimInstance Win32_ComputerSystem
    Write-KeyValue "Computer name" $env:COMPUTERNAME
    Write-KeyValue "User" $env:USERNAME
    Write-KeyValue "Manufacturer" $computer.Manufacturer
    Write-KeyValue "Model" $computer.Model
    Write-KeyValue "OS" $os.Caption
    Write-KeyValue "OS version" $os.Version
    Write-KeyValue "OS architecture" $os.OSArchitecture
}
catch {
    Add-ReportLine ("Computer info error: {0}" -f $_.Exception.Message)
}

Add-Section "Detected Serial / USB Devices"
$availablePorts = @()
try {
    $availablePorts = [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object
    if ($availablePorts.Count -eq 0) {
        Add-ReportLine "No COM ports were detected by Windows."
    }
    else {
        Add-ReportLine ("COM ports detected: {0}" -f ($availablePorts -join ", "))
    }
}
catch {
    Add-ReportLine ("Could not list COM ports: {0}" -f $_.Exception.Message)
}

try {
    $serialDevices = Get-CimInstance Win32_PnPEntity |
        Where-Object { $_.Name -match "\(COM\d+\)" -or $_.Name -match "USB|Serial|UART|GNSS|GPS|Quectel|u-blox|CH340|CP210|FTDI|Prolific" } |
        Sort-Object Name

    if ($serialDevices.Count -eq 0) {
        Add-ReportLine "No matching USB/serial Plug and Play device entries were found."
    }
    else {
        foreach ($device in $serialDevices) {
            Add-ReportLine ""
            Write-KeyValue "Name" $device.Name
            Write-KeyValue "Manufacturer" $device.Manufacturer
            Write-KeyValue "Status" $device.Status
            Write-KeyValue "PNPDeviceID" $device.PNPDeviceID
        }
    }
}
catch {
    Add-ReportLine ("Could not list Plug and Play devices: {0}" -f $_.Exception.Message)
}

if ([string]::IsNullOrWhiteSpace($PortName)) {
    if ($availablePorts.Count -eq 1) {
        $PortName = $availablePorts[0]
    }
    elseif ($availablePorts.Count -gt 1) {
        Write-Host ""
        Write-Host "Detected COM ports: $($availablePorts -join ', ')"
        $PortName = Read-Host "Enter the GNSS sensor COM port to capture, or press Enter to skip live capture"
    }
}

Add-Section "Live GNSS Capture"
if ([string]::IsNullOrWhiteSpace($PortName)) {
    Add-ReportLine "Live capture skipped because no COM port was selected."
}
else {
    Add-ReportLine ("Selected port: {0}" -f $PortName)
    Add-ReportLine ("Capture duration per baud rate: {0} seconds" -f $CaptureSeconds)
    Add-ReportLine ("Baud rates to try: {0}" -f ($BaudRates -join ", "))

    $successfulBaud = $null
    foreach ($baud in $BaudRates) {
        if ($rawNmea.Count -gt 0) {
            break
        }

        Add-ReportLine ""
        Add-ReportLine ("Trying {0} baud..." -f $baud)
        $port = $null
        try {
            $port = New-Object System.IO.Ports.SerialPort $PortName, $baud, "None", 8, "One"
            $port.ReadTimeout = 1000
            $port.NewLine = "`n"
            $port.Open()

            $deadline = (Get-Date).AddSeconds($CaptureSeconds)
            while ((Get-Date) -lt $deadline) {
                try {
                    $line = $port.ReadLine().Trim()
                    if (-not [string]::IsNullOrWhiteSpace($line)) {
                        $rawNmea.Add($line) | Out-Null
                    }
                }
                catch [System.TimeoutException] {
                }
            }

            if ($rawNmea.Count -gt 0) {
                $successfulBaud = $baud
                Add-ReportLine ("Captured {0} lines at {1} baud." -f $rawNmea.Count, $baud)
            }
            else {
                Add-ReportLine ("No readable data captured at {0} baud." -f $baud)
            }
        }
        catch {
            Add-ReportLine ("Capture error at {0} baud: {1}" -f $baud, $_.Exception.Message)
        }
        finally {
            if ($null -ne $port -and $port.IsOpen) {
                $port.Close()
            }
        }
    }

    Write-KeyValue "Successful baud rate" $successfulBaud
}

if ($rawNmea.Count -gt 0) {
    $summary = Parse-Nmea $rawNmea

    Add-Section "Parsed GNSS Summary"
    Write-KeyValue "Total raw lines captured" $summary.TotalLines
    Write-KeyValue "Checksum OK lines" $summary.ValidChecksum
    Write-KeyValue "Checksum bad lines" $summary.BadChecksum
    Write-KeyValue "Checksum missing lines" $summary.MissingChecksum
    Write-KeyValue "Sentence types" (($summary.SentenceTypes.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", ")
    Write-KeyValue "Talkers" (($summary.Talkers.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", ")

    Add-ReportLine ""
    Write-KeyValue "Latitude decimal degrees" $summary.LatestLatitude
    Write-KeyValue "Longitude decimal degrees" $summary.LatestLongitude
    Write-KeyValue "UTC time" $summary.LatestUtcTime
    Write-KeyValue "UTC date from RMC" $summary.LatestDate

    Add-ReportLine ""
    Write-KeyValue "RMC main status" $summary.RmcStatus
    Write-KeyValue "RMC mode" $summary.RmcMode
    Write-KeyValue "RMC navigation status" $summary.RmcNavigationStatus
    Write-KeyValue "GGA fix quality" $summary.GgaFixQuality
    Write-KeyValue "GGA satellites used" $summary.GgaSatellitesUsed
    Write-KeyValue "GGA HDOP" $summary.GgaHdop
    Write-KeyValue "GGA altitude meters" $summary.GgaAltitudeMeters
    Write-KeyValue "GGA geoid separation meters" $summary.GgaGeoidSeparationMeters

    Add-ReportLine ""
    Write-KeyValue "GSA fix type" $summary.GsaFixType
    Write-KeyValue "GSA satellites used" (($summary.GsaUsedSatellites | Sort-Object) -join ", ")
    Write-KeyValue "GSA PDOP" $summary.GsaPdop
    Write-KeyValue "GSA HDOP" $summary.GsaHdop
    Write-KeyValue "GSA VDOP" $summary.GsaVdop

    Add-ReportLine ""
    Write-KeyValue "Satellites in view by talker" (($summary.SatellitesInViewByTalker.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", ")
    Write-KeyValue "Satellites with signal/CN0" (($summary.SatellitesWithSignal | Sort-Object) -join ", ")
    Write-KeyValue "Satellites without signal/CN0" (($summary.SatellitesWithoutSignal | Sort-Object) -join ", ")
    Write-KeyValue "Max CN0/SNR seen" $summary.MaxCn0

    Add-ReportLine ""
    if ($summary.AntennaStatusMessages.Count -gt 0) {
        Add-ReportLine "Antenna status messages:"
        foreach ($msg in $summary.AntennaStatusMessages) {
            Add-ReportLine $msg
        }
    }
    else {
        Add-ReportLine "Antenna status messages: not found"
    }

    Add-Section "Raw GNSS Lines"
    foreach ($line in $rawNmea) {
        Add-ReportLine $line
    }
}
else {
    Add-Section "Parsed GNSS Summary"
    Add-ReportLine "No live GNSS/NMEA data was captured."
    Add-ReportLine "Possible reasons:"
    Add-ReportLine "- The sensor is not connected."
    Add-ReportLine "- The wrong COM port was selected."
    Add-ReportLine "- The sensor uses a baud rate not listed in this script."
    Add-ReportLine "- Another application already has the COM port open."
    Add-ReportLine "- The device needs its driver installed."
}

Add-Section "Fix Quality Reference"
Add-ReportLine "GGA fix quality common values:"
Add-ReportLine "0 = Invalid/no fix"
Add-ReportLine "1 = Standard standalone GNSS/GPS fix"
Add-ReportLine "2 = DGPS corrected fix"
Add-ReportLine "4 = RTK fixed"
Add-ReportLine "5 = RTK float"
Add-ReportLine ""
Add-ReportLine "RMC status: A usually means active/valid, V usually means void/warning."
Add-ReportLine "RMC mode: A usually means autonomous, D differential, E estimated, N not valid."
Add-ReportLine "Blank GSV CN0/SNR values usually mean the satellite is listed but not producing a usable tracked signal."

try {
    $lines | Set-Content -Path $OutputPath -Encoding UTF8
    Write-Host ""
    Write-Host "Done. Result file created:"
    Write-Host $OutputPath
}
catch {
    Write-Host "Could not write result file: $($_.Exception.Message)"
    exit 1
}
