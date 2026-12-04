@echo off & set "INV_DIR=%~dp0" & powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=Get-Content -LiteralPath '%~f0' -Raw; Invoke-Expression $s.Substring($s.IndexOf('#PS-START'))" & echo. & pause & exit /b
#PS-START
# ---------------------------------------------------------------
# PC Inventory collector (Windows, read-only, no install needed)
# Output: <COMPUTERNAME>_inventory.json next to this file.
# Nothing is uploaded; send the JSON to whoever collects them.
# ---------------------------------------------------------------
$ErrorActionPreference = 'SilentlyContinue'
Write-Host 'Collecting inventory, please wait...' -ForegroundColor Cyan

function Safe($sb) { try { & $sb } catch { $null } }

$cs   = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$cpu  = @(Get-CimInstance Win32_Processor)
$os   = Get-CimInstance Win32_OperatingSystem
$mem  = @(Get-CimInstance Win32_PhysicalMemory)

$ramModules = @($mem | ForEach-Object {
  [ordered]@{ capacityGB = [math]::Round($_.Capacity / 1GB); speedMHz = $_.Speed; manufacturer = ("$($_.Manufacturer)").Trim() }
})

$physDisks = @(Safe { Get-PhysicalDisk | ForEach-Object {
  [ordered]@{ model = ("$($_.FriendlyName)").Trim(); sizeGB = [math]::Round($_.Size / 1GB); type = "$($_.MediaType)"; health = "$($_.HealthStatus)" }
} })

$volumes = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
  [ordered]@{ drive = $_.DeviceID; label = $_.VolumeName; sizeGB = [math]::Round($_.Size / 1GB, 1); freeGB = [math]::Round($_.FreeSpace / 1GB, 1) }
})

$gpus = @(Get-CimInstance Win32_VideoController | ForEach-Object {
  [ordered]@{ name = $_.Name; driverVersion = $_.DriverVersion; vramGB = $(if ($_.AdapterRAM) { [math]::Round($_.AdapterRAM / 1GB, 1) } else { $null }) }
})

$nics = @(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True' | ForEach-Object {
  [ordered]@{
    name = $_.Description
    mac  = $_.MACAddress
    ipv4 = @($_.IPAddress | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' })
    gateway = @($_.DefaultIPGateway | Where-Object { $_ })
    dhcp = [bool]$_.DHCPEnabled
  }
})

$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
$software = @(Get-ItemProperty $keys | Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
  Sort-Object DisplayName -Unique | ForEach-Object {
    [ordered]@{ name = $_.DisplayName; version = "$($_.DisplayVersion)"; publisher = "$($_.Publisher)" }
  })

$data = [ordered]@{
  schema      = 1
  collectedAt = (Get-Date).ToString('s')
  hostname    = $env:COMPUTERNAME
  domain      = $cs.Domain
  currentUser = "$env:USERDOMAIN\$env:USERNAME"
  manufacturer = $cs.Manufacturer
  model       = $cs.Model
  serial      = $bios.SerialNumber
  biosVersion = $bios.SMBIOSBIOSVersion
  cpu         = [ordered]@{ name = (($cpu | ForEach-Object { $_.Name }) -join ', ').Trim(); cores = ($cpu | Measure-Object NumberOfCores -Sum).Sum; threads = ($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum }
  ramGB       = [math]::Round($cs.TotalPhysicalMemory / 1GB)
  ramModules  = $ramModules
  os          = [ordered]@{ name = $os.Caption; version = $os.Version; build = $os.BuildNumber; arch = $os.OSArchitecture; installDate = $(if ($os.InstallDate) { $os.InstallDate.ToString('s') } else { $null }); lastBoot = $(if ($os.LastBootUpTime) { $os.LastBootUpTime.ToString('s') } else { $null }) }
  physicalDisks = $physDisks
  volumes     = $volumes
  gpus        = $gpus
  network     = $nics
  software    = $software
}

$out = Join-Path $env:INV_DIR ("{0}_inventory.json" -f $env:COMPUTERNAME)
$json = $data | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($out, $json, (New-Object System.Text.UTF8Encoding $false))

Write-Host ''
Write-Host "Done: $out" -ForegroundColor Green
Write-Host "Computer: $($data.hostname)  |  RAM: $($data.ramGB) GB  |  Software: $($software.Count)"
Write-Host 'Send this JSON file to the person collecting inventory.'
