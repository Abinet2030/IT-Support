# IT-HELPER - Portable Windows IT Toolkit - Version 1
# Diagnostic tools are read-only unless a repair function asks for confirmation.

Set-StrictMode -Version 2
$ErrorActionPreference = 'Continue'
$ToolkitRoot = $PSScriptRoot
$ReportFolder = Join-Path $ToolkitRoot '10-REPORTS'
if (-not (Test-Path $ReportFolder)) { New-Item -ItemType Directory -Path $ReportFolder -Force | Out-Null }

$Script:ToolkitSession = [ordered]@{
    Ticket = ''
    Customer = ''
    Consent = $false
    Notes = ''
}
$Script:ToolkitActionLog = [System.Collections.Generic.List[string]]::new()

function Add-ToolkitActionLog {
    param([string]$Action)
    $Script:ToolkitActionLog.Add("$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $Action")
}

function Write-Title {
    param([string]$Text)
    Write-Host "`n=================================================" -ForegroundColor Cyan
    Write-Host "  $Text" -ForegroundColor Yellow
    Write-Host "=================================================" -ForegroundColor Cyan
}

function Confirm-Action {
    param([string]$Message)
    $answer = Read-Host "$Message`nType YES to continue"
    return ($answer -eq 'YES')
}

function Wait-Toolkit {
    Read-Host "`nPress Enter to return to the menu" | Out-Null
}

function Get-ToolkitPCInfo {
    Write-Title 'PC INFORMATION'
    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS

    [PSCustomObject]@{
        ComputerName = $env:COMPUTERNAME
        UserName = $env:USERNAME
        Manufacturer = $cs.Manufacturer
        Model = $cs.Model
        Windows = $os.Caption
        Version = $os.Version
        Architecture = $os.OSArchitecture
        CPU = $cpu.Name
        CPUCores = $cpu.NumberOfCores
        CPUThreads = $cpu.ThreadCount
        BIOS = $bios.SMBIOSBIOSVersion
        RAM_GB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 2)
        BootTime = $os.LastBootUpTime
    } | Format-List
}

function Test-ToolkitPerformance {
    Write-Title 'PERFORMANCE CHECK'
    $processes = Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 ProcessName, Id,
        @{Name='CPU(s)';Expression={[math]::Round($_.CPU, 2)}},
        @{Name='Memory(MB)';Expression={[math]::Round($_.WorkingSet64 / 1MB, 1)}}
    $processes | Format-Table -AutoSize

    Write-Host 'Top memory details:' -ForegroundColor Yellow
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 ProcessName, Id,
        @{Name='Memory(MB)';Expression={[math]::Round($_.WorkingSet64 / 1MB, 1)}} |
        Format-Table -AutoSize
}

function Test-ToolkitStartupPrograms {
    Write-Title 'STARTUP PROGRAMS'
    Get-CimInstance Win32_StartupCommand |
        Select-Object Name, Command, Location, User | Format-Table -AutoSize
}

function Test-ToolkitDisks {
    Write-Title 'DISK AND STORAGE CHECK'
    Get-PhysicalDisk | Select-Object DeviceID, FriendlyName, MediaType, HealthStatus, OperationalStatus, Size |
        Format-Table -AutoSize

    Get-Volume | Select-Object DriveLetter, FileSystemLabel, FileSystem, HealthStatus, 
        @{Name='Size(GB)';Expression={[math]::Round($_.Size / 1GB, 2)}},
        @{Name='Free(GB)';Expression={[math]::Round($_.SizeRemaining / 1GB, 2)}},
        @{Name='FreePercent';Expression={if ($_.Size) {[math]::Round(($_.SizeRemaining / $_.Size) * 100, 1)} else {0}}} |
        Format-Table -AutoSize
}

function Test-ToolkitNetwork {
    Write-Title 'NETWORK DIAGNOSIS'

    Write-Host 'Network configuration:' -ForegroundColor Yellow
    Get-NetIPConfiguration | Format-Table -AutoSize

    Write-Host 'Adapters:' -ForegroundColor Yellow
    Get-NetAdapter | Select-Object Name, InterfaceDescription, Status, LinkSpeed | Format-Table -AutoSize

    Write-Host 'Gateway test:' -ForegroundColor Yellow
    $gateway = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
    $gatewayWorks = $false
    if ($gateway) {
        $gatewayWorks = [bool](Test-Connection -ComputerName $gateway -Count 2 -Quiet -ErrorAction SilentlyContinue)
        if ($gatewayWorks) { Write-Host "Gateway ${gateway}: reachable" -ForegroundColor Green }
        else { Write-Warning "Gateway ${gateway}: unreachable" }
    }
    else { Write-Warning 'No default gateway found.' }

    Write-Host 'Internet test (8.8.8.8):' -ForegroundColor Yellow
    $internetWorks = [bool](Test-Connection -ComputerName '8.8.8.8' -Count 2 -Quiet -ErrorAction SilentlyContinue)
    if ($internetWorks) { Write-Host '8.8.8.8: reachable' -ForegroundColor Green }
    else { Write-Warning '8.8.8.8: unreachable' }

    Write-Host 'DNS test:' -ForegroundColor Yellow
    $dnsWorks = $false
    try {
        $dnsResult = Resolve-DnsName 'google.com' -Type A -ErrorAction Stop
        $dnsResult | Select-Object -First 5 Name, IPAddress | Format-Table -AutoSize
        $dnsWorks = $dnsResult.Count -gt 0
    }
    catch { Write-Warning 'DNS resolution failed. A record for google.com could not be resolved.' }

    Write-Host 'DNS configuration:' -ForegroundColor Yellow
    Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.ServerAddresses.Count -gt 0 } |
        Select-Object InterfaceAlias, ServerAddresses | Format-Table -AutoSize

    Write-Host 'Diagnosis:' -ForegroundColor Cyan
    if ($gatewayWorks -and $internetWorks -and -not $dnsWorks) {
        Write-Warning 'DNS issue detected: internet IP routing works, but google.com cannot be resolved.'
        Write-Host 'Next steps: run Flush DNS (menu 21), then test an alternative DNS such as 1.1.1.1 or 8.8.8.8.' -ForegroundColor Yellow
    }
    elseif (-not $gatewayWorks) {
        Write-Warning 'Local network issue detected: the default gateway is not reachable.'
        Write-Host 'Next steps: check the cable/Wi-Fi, router, IP address, and adapter status.' -ForegroundColor Yellow
    }
    elseif (-not $internetWorks) {
        Write-Warning 'Internet routing issue detected: the local gateway is reachable, but 8.8.8.8 is unreachable.'
        Write-Host 'Next steps: check the modem/router, ISP connection, firewall, or VPN.' -ForegroundColor Yellow
    }
    elseif ($dnsWorks) {
        Write-Host 'Gateway, internet IP test, and DNS resolution all appear to be working.' -ForegroundColor Green
    }
}

function Test-ToolkitUptime {
    Write-Title 'UPTIME AND LAST BOOT'
    $os = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    [PSCustomObject]@{
        LastBoot = $os.LastBootUpTime
        UptimeDays = [math]::Round($uptime.TotalDays, 2)
        UptimeHours = [math]::Round($uptime.TotalHours, 1)
    } | Format-List
}

function Test-ToolkitEvents {
    Write-Title 'EVENT VIEWER CRITICAL AND ERROR EVENTS'
    Get-WinEvent -FilterHashtable @{LogName='System','Application'; Level=1,2} -MaxEvents 20 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, LogName, ProviderName, Id, LevelDisplayName,
        @{Name='Message';Expression={$_.Message.Substring(0,[math]::Min(220,$_.Message.Length))}} |
        Format-Table -Wrap -AutoSize

    $dumps = Join-Path $env:SystemRoot 'Minidump'
    if (Test-Path $dumps) {
        Write-Host "Recent dump files: $dumps" -ForegroundColor Yellow
        Get-ChildItem $dumps -Filter '*.dmp' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 10 Name,LastWriteTime,Length |
            Format-Table -AutoSize
    }
}

function Test-ToolkitWindowsUpdate {
    Write-Title 'WINDOWS UPDATE STATUS'
    $rebootRequired = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    [PSCustomObject]@{
        PendingReboot = $rebootRequired
        LastInstallDate = (Get-CimInstance Win32_QuickFixEngineering -ErrorAction SilentlyContinue |
            Sort-Object InstalledOn -Descending | Select-Object -First 1).InstalledOn
    } | Format-List

    Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WindowsUpdateClient'; Id=20,19} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated,Id,LevelDisplayName,Message | Format-Table -Wrap -AutoSize
}

function Get-ToolkitSoftware {
    Write-Title 'INSTALLED SOFTWARE'
    $paths = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $paths -ErrorAction SilentlyContinue |
        Where-Object DisplayName |
        Sort-Object DisplayName |
        Select-Object DisplayName, DisplayVersion, Publisher, InstallDate |
        Format-Table -AutoSize
}

function Test-ToolkitWiFi {
    Write-Title 'WI-FI REPORT'
    netsh wlan show interfaces
    Write-Host 'Saved Wi-Fi profiles:' -ForegroundColor Yellow
    netsh wlan show profiles

    $reportPath = Join-Path $ReportFolder 'wlan-report.html'
    netsh wlan show wlanreport /output:$reportPath | Out-Null
    if (Test-Path $reportPath) { Write-Host "Wi-Fi report saved to: $reportPath" -ForegroundColor Green }
}

function Test-ToolkitTempFiles {
    Write-Title 'TEMP AND CACHE SPACE PREVIEW'
    $paths = @($env:TEMP, "$env:WINDIR\Temp", "$env:LOCALAPPDATA\Microsoft\Windows\INetCache")
    foreach ($path in $paths | Select-Object -Unique) {
        if (Test-Path $path) {
            $bytes = (Get-ChildItem $path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            [PSCustomObject]@{
                Path=$path
                SizeMB=[math]::Round(($bytes / 1MB),2)
            } | Format-Table -AutoSize
        }
    }
}

function Test-ToolkitBitLocker {
    Write-Title 'BITLOCKER STATUS'
    try { Get-BitLockerVolume | Select-Object MountPoint, VolumeStatus, EncryptionMethod, ProtectionStatus, ConversionStatus | Format-Table -AutoSize }
    catch { Write-Warning 'BitLocker management information is unavailable.' }
}

function Test-ToolkitLocalSecurity {
    Write-Title 'LOCAL ADMINS AND OPEN SHARES'
    try {
        Get-CimInstance Win32_UserAccount -Filter 'LocalAccount=True' |
            Select-Object Name,Disabled,Lockout,SID | Format-Table -AutoSize
        Write-Host 'Local Administrators:' -ForegroundColor Yellow
        Get-LocalGroupMember -Group 'Administrators' -ErrorAction Stop |
            Select-Object Name,PrincipalSource,ObjectClass | Format-Table -AutoSize
    } catch { Write-Warning 'Local account information could not be read.' }

    Write-Host 'Open shares:' -ForegroundColor Yellow
    Get-SmbShare | Where-Object Name -NotLike '*$' |
        Select-Object Name,Path,Description | Format-Table -AutoSize
}

function Get-ToolkitDrivers {
    Write-Title 'DRIVER AND DEVICE CHECK'
    pnputil /enum-drivers

    Write-Host '`nDevices reporting a problem:' -ForegroundColor Yellow
    Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 } |
        Select-Object Name, DeviceID, ConfigManagerErrorCode, Status | Format-Table -AutoSize
}

function Test-ToolkitSecurity {
    Write-Title 'SECURITY CHECK'
    try {
        Get-MpComputerStatus | Select-Object AMServiceEnabled, AntivirusEnabled, RealTimeProtectionEnabled,
            AntivirusSignatureLastUpdated, QuickScanAge, FullScanAge | Format-List
    }
    catch { Write-Warning 'Windows Defender status is unavailable on this computer.' }

    Write-Host 'Firewall profiles:' -ForegroundColor Yellow
    Get-NetFirewallProfile | Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction | Format-Table -AutoSize

    Write-Host 'Startup applications:' -ForegroundColor Yellow
    Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location, User | Format-Table -AutoSize
}

function Test-ToolkitPrinters {
    Write-Title 'PRINTER TROUBLESHOOTING'
    Get-Printer | Select-Object Name, ComputerName, PrinterStatus, PortName, DriverName, Shared |
        Format-Table -AutoSize

    Write-Host 'Print queues:' -ForegroundColor Yellow
    Get-PrintJob -ErrorAction SilentlyContinue | Select-Object PrinterName, ID, DocumentName, JobStatus, TotalPages |
        Format-Table -AutoSize
}

function Show-ToolkitSolutions {
    Write-Title 'PROBLEM SOLUTION DATABASE'
    $solutions = @{
        'no internet' = '1. Check the network cable or Wi-Fi. 2. Run Network diagnosis. 3. Confirm gateway ping. 4. Confirm DNS lookup. 5. If gateway works but internet does not, test the router/modem.'
        'slow pc' = '1. Review CPU/RAM/processes. 2. Disable unnecessary startup apps. 3. Check free disk space. 4. Check disk health. 5. Run malware scan.'
        'printer offline' = '1. Check power and cable/network connection. 2. Set the printer as default. 3. Restart the Print Spooler. 4. Remove stale print jobs. 5. Reinstall/update the driver.'
        'bluetooth' = '1. Check airplane mode. 2. Verify Bluetooth service is running. 3. Update Bluetooth and chipset drivers. 4. Remove and pair the device again.'
        'blue screen' = '1. Record the stop code and failing driver. 2. Open Event Viewer. 3. Check Windows Update and driver history. 4. Run SFC/DISM. 5. Test RAM and disk.'
    }

    $query = (Read-Host 'Search for no internet, slow pc, printer offline, bluetooth, or blue screen').ToLower()
    $match = $solutions.Keys | Where-Object { $_ -like "*$query*" } | Select-Object -First 1
    if ($match) {
        Write-Host "`n[$match]" -ForegroundColor Yellow
        Write-Host $solutions[$match]
    }
    elseif ($solutions.ContainsKey($query)) { Write-Host $solutions[$query] }
    else { Write-Warning 'No solution entry found.' }
}

function Start-ToolkitUtility {
    param([Parameter(Mandatory=$true)][string]$Name)
    $commands = @{
        TaskManager = 'taskmgr.exe'; DeviceManager = 'devmgmt.msc'; DiskManagement = 'diskmgmt.msc'
        Services = 'services.msc'; EventViewer = 'eventvwr.msc'; ControlPanel = 'control.exe'
        PrinterQueue = 'control.exe'; SystemInfo = 'msinfo32.exe'; WindowsUpdate = 'ms-settings:windowsupdate'
    }
    if ($Name -eq 'PrinterQueue') { Start-Process 'control.exe' -ArgumentList 'printers'; return }
    if ($commands.ContainsKey($Name)) { Start-Process $commands[$Name] }
}

function Invoke-ToolkitBatteryReport {
    Write-Title 'BATTERY HEALTH REPORT'
    $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if ($battery) {
        $battery | Select-Object Name, Status, EstimatedChargeRemaining, EstimatedRunTime | Format-List
        $reportPath = Join-Path $ReportFolder 'battery-report.html'
        & powercfg.exe /batteryreport /output $reportPath
        Write-Host "Full battery report: $reportPath" -ForegroundColor Green
    }
    else { Write-Warning 'No battery detected (likely a desktop computer).' }
}

function Invoke-ToolkitSFC {
    Write-Title 'SYSTEM FILE REPAIR'
    if (-not (Confirm-Action 'This will run SFC and may take several minutes. Administrative rights are recommended.')) { Write-Host 'Cancelled.'; return }
    Start-Process powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-Command','sfc /scannow; Read-Host "Repair complete. Press Enter to close"' -Verb RunAs
}

function Invoke-ToolkitDISM {
    Write-Title 'WINDOWS IMAGE REPAIR'
    if (-not (Confirm-Action 'This may download repair data and can take a long time. Continue?')) { Write-Host 'Cancelled.'; return }
    Start-Process powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-Command','DISM /Online /Cleanup-Image /RestoreHealth; Read-Host "Repair complete. Press Enter to close"' -Verb RunAs
}

function Invoke-ToolkitFlushDNS {
    Write-Title 'FLUSH DNS CACHE'
    if (-not (Confirm-Action 'This will clear the local DNS cache. Continue?')) { Write-Host 'Cancelled.'; return }
    ipconfig /flushdns
}

function Invoke-ToolkitResetNetwork {
    Write-Title 'NETWORK CONFIGURATION RESET'
    if (-not (Confirm-Action 'This will release and renew this PC network configuration. Continue?')) { Write-Host 'Cancelled.'; return }
    ipconfig /release
    ipconfig /renew
}

function Invoke-ToolkitQuickScan {
    Write-Title 'WINDOWS DEFENDER QUICK SCAN'
    if (-not (Confirm-Action 'Start a Windows Defender quick scan?')) { Write-Host 'Cancelled.'; return }
    Start-MpScan -ScanType QuickScan
}

function Invoke-ToolkitPrintSpooler {
    Write-Title 'PRINT SPOOLER RESTART'
    if (-not (Confirm-Action 'This restarts the print spooler and clears active queue service state. Continue?')) { Write-Host 'Cancelled.'; return }
    if (-not (Confirm-Action 'Final confirmation: restart Spooler now?')) { Write-Host 'Cancelled.'; return }
    Restart-Service -Name Spooler -Force
    Write-Host 'Print Spooler restarted.' -ForegroundColor Green
}

function Start-ToolkitSession {
    Write-Title 'NEW SUPPORT SESSION'
    $ticket = Read-Host 'Ticket number'
    $customer = Read-Host 'Customer name'
    $consentAnswer = Read-Host 'Does the customer consent to diagnostics and any requested repairs? (YES/NO)'

    $Script:ToolkitSession.Ticket = $ticket
    $Script:ToolkitSession.Customer = $customer
    $Script:ToolkitSession.Consent = ($consentAnswer.Trim().ToUpper() -eq 'YES')
    $Script:ToolkitSession.Notes = ''
    Add-ToolkitActionLog "Session started. Ticket=$ticket, Customer=$customer, Consent=$($Script:ToolkitSession.Consent)"

    if (-not $Script:ToolkitSession.Consent) {
        Write-Warning 'No consent recorded. Avoid sensitive and repair operations.'
    }
}

function Set-ToolkitTechnicianNotes {
    Write-Title 'TECHNICIAN NOTES'
    $notes = Read-Host 'Enter findings and work performed'
    $Script:ToolkitSession.Notes = $notes
    Add-ToolkitActionLog 'Technician notes updated'
}

function Confirm-ToolkitConsent {
    param([string]$RepairName)
    if (-not $Script:ToolkitSession.Consent) {
        if (-not (Confirm-Action "Customer consent has not been recorded. Run $RepairName anyway?")) { return $false }
    }
    return (Confirm-Action "Confirm $RepairName")
}

function Invoke-ToolkitRestorePoint {
    Write-Title 'CREATE SYSTEM RESTORE POINT'
    if (-not (Confirm-ToolkitConsent 'Create System Restore Point')) { Write-Host 'Cancelled.'; return }
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        Checkpoint-Computer -Description "IT-HELPER $((Get-Date).ToString('yyyy-MM-dd HH:mm'))" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Add-ToolkitActionLog 'System restore point created'
        Write-Host 'Restore point created.' -ForegroundColor Green
    } catch { Write-Warning "Restore point could not be created: $($_.Exception.Message)" }
}

function Invoke-ToolkitWindowsUpdateReset {
    Write-Title 'RESET WINDOWS UPDATE COMPONENTS'
    if (-not (Confirm-ToolkitConsent 'Reset Windows Update components')) { Write-Host 'Cancelled.'; return }
    Start-Process powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-Command',
        'Stop-Service wuauserv,bits,cryptsvc -Force -ErrorAction SilentlyContinue; Rename-Item $env:SystemRoot\SoftwareDistribution SoftwareDistribution.old -Force -ErrorAction SilentlyContinue; Rename-Item $env:SystemRoot\System32\catroot2 catroot2.old -Force -ErrorAction SilentlyContinue; Start-Service wuauserv,bits,cryptsvc -ErrorAction SilentlyContinue; Read-Host "Reset complete. Press Enter to close"' -Verb RunAs
    Add-ToolkitActionLog 'Windows Update components reset requested'
}

function Invoke-ToolkitClearTemp {
    Write-Title 'CLEAR TEMP FILES'
    Test-ToolkitTempFiles
    if (-not (Confirm-ToolkitConsent 'Clear temporary files')) { Write-Host 'Cancelled.'; return }

    $count = 0
    foreach ($path in @($env:TEMP,"$env:WINDIR\Temp","$env:LOCALAPPDATA\Microsoft\Windows\INetCache")) {
        if (Test-Path $path) {
            Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue |
                Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
            $count++
        }
    }
    Add-ToolkitActionLog 'Temporary files cleanup attempted'
    Write-Host "Cleanup attempted for $count locations." -ForegroundColor Green
}

function Invoke-ToolkitWinsockReset {
    Write-Title 'RESET WINSOCK'
    if (-not (Confirm-ToolkitConsent 'Reset Winsock')) { Write-Host 'Cancelled.'; return }
    netsh winsock reset
    Add-ToolkitActionLog 'Winsock reset completed; restart may be required'
}

function Invoke-ToolkitChkdskScan {
    Write-Title 'CHKDSK READ-ONLY SCAN'
    if (-not (Confirm-ToolkitConsent 'Scan the system volume with CHKDSK')) { Write-Host 'Cancelled.'; return }
    Start-Process cmd.exe -ArgumentList '/K','chkdsk C: /scan' -Verb RunAs
    Add-ToolkitActionLog 'CHKDSK read-only scan started'
}

function Invoke-ToolkitRepairSequence {
    Write-Title 'DISM THEN SFC REPAIR SEQUENCE'
    if (-not (Confirm-ToolkitConsent 'Run DISM, then SFC')) { Write-Host 'Cancelled.'; return }
    Invoke-ToolkitRestorePoint
    Start-Process powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-Command',
        'DISM /Online /Cleanup-Image /RestoreHealth; sfc /scannow; sfc /scannow; Read-Host "Repair sequence complete. Press Enter to close"' -Verb RunAs
    Add-ToolkitActionLog 'DISM followed by SFC repair sequence started'
}

function Invoke-ToolkitSaveWiFiPasswords {
    Write-Title 'SAVED WI-FI PASSWORDS'
    if (-not $Script:ToolkitSession.Consent) {
        if (-not (Confirm-Action 'No consent is recorded. Reveal saved passwords anyway?')) { Write-Host 'Cancelled.'; return }
    }
    Write-Warning 'Password display is sensitive. This action is recorded.'
    if (-not (Confirm-Action 'Reveal saved Wi-Fi passwords now?')) { Write-Host 'Cancelled.'; return }

    Add-ToolkitActionLog 'Saved Wi-Fi passwords requested with customer confirmation'
    $profiles = (netsh wlan show profiles) | Select-String 'All User Profile' |
        ForEach-Object { ($_ -split ':')[1].Trim() }
    foreach ($wlanName in $profiles) {
        $details = netsh wlan show profile name="$wlanName" key=clear
        $password = ($details | Select-String 'Key Content').Line
        [PSCustomObject]@{Profile=$wlanName; KeyContent=if($password){($password -split ':')[1].Trim()}else{'Not available'}} |
            Format-Table -AutoSize
    }
}

function Invoke-ToolkitIntegrityCheck {
    Write-Title 'TOOLKIT INTEGRITY CHECK'
    $hashFile = Join-Path $ToolkitRoot 'SHA256SUMS.txt'
    if (-not (Test-Path $hashFile)) {
        Write-Warning 'No SHA256SUMS.txt file exists. Generate it before USB deployment.'
        return
    }
    Get-FileHash -Path (Get-ChildItem $ToolkitRoot -Recurse -File -Exclude 'SHA256SUMS.txt' |
        Select-Object -ExpandProperty FullName) -Algorithm SHA256 -ErrorAction SilentlyContinue |
        Select-Object Path,Hash | Format-Table -AutoSize
}

function Export-ToolkitReport {
    Write-Title 'GENERATE DIAGNOSIS REPORT'
    $notes = if ($Script:ToolkitSession.Notes) { $Script:ToolkitSession.Notes } else { Read-Host 'Enter technician notes (optional)' }
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $computer = $env:COMPUTERNAME
    $reportPath = Join-Path $ReportFolder "${computer}-${timestamp}.txt"

    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1

    $report = New-Object System.Text.StringBuilder
    [void]$report.AppendLine('IT-HELPER DIAGNOSIS REPORT')
    [void]$report.AppendLine("Generated: $(Get-Date)")
    [void]$report.AppendLine("Computer: $computer")
    [void]$report.AppendLine("User: $env:USERNAME")
    [void]$report.AppendLine('')
    [void]$report.AppendLine('SYSTEM')
    [void]$report.AppendLine("Windows: $($os.Caption) $($os.OSArchitecture)")
    [void]$report.AppendLine("CPU: $($cpu.Name)")
    [void]$report.AppendLine("RAM GB: $([math]::Round($cs.TotalPhysicalMemory / 1GB, 2))")
    [void]$report.AppendLine("Manufacturer/Model: $($cs.Manufacturer) $($cs.Model)")
    [void]$report.AppendLine('')
    [void]$report.AppendLine('DISKS')
    foreach ($disk in (Get-PhysicalDisk)) { [void]$report.AppendLine("$($disk.FriendlyName): $($disk.HealthStatus) / $($disk.MediaType) / $([math]::Round($disk.Size / 1GB, 2)) GB") }
    [void]$report.AppendLine('')
    [void]$report.AppendLine('VOLUMES')
    foreach ($volume in (Get-Volume | Where-Object DriveLetter)) { [void]$report.AppendLine("$($volume.DriveLetter): $($volume.HealthStatus), $([math]::Round($volume.SizeRemaining / 1GB, 2)) GB free of $([math]::Round($volume.Size / 1GB, 2)) GB") }
    [void]$report.AppendLine('')
    [void]$report.AppendLine('NETWORK CONFIGURATION')
    foreach ($net in (Get-NetIPConfiguration)) { [void]$report.AppendLine("$($net.InterfaceAlias): IPv4=$($net.IPv4Address.IPAddress -join ', '), Gateway=$($net.IPv4DefaultGateway.NextHop -join ', ')") }
    [void]$report.AppendLine('')
    [void]$report.AppendLine('TECHNICIAN NOTES')
    [void]$report.AppendLine($notes)
    [void]$report.AppendLine('')
    [void]$report.AppendLine('ACTION LOG')
    foreach ($action in $Script:ToolkitActionLog) { [void]$report.AppendLine($action) }

    [System.IO.File]::WriteAllText($reportPath, $report.ToString(), [System.Text.UTF8Encoding]::new($false))

    $htmlPath = Join-Path $ReportFolder "${computer}-${timestamp}.html"
    $htmlBody = [System.Net.WebUtility]::HtmlEncode($report.ToString()).Replace("`r`n",'<br>').Replace("`n",'<br>')
    $healthColor = 'GRAY'
    $html = "<html><head><meta charset='utf-8'><title>IT-HELPER Diagnosis Report</title><style>body{font-family:Segoe UI,Arial;margin:30px;color:#1f2937}.card{border:1px solid #d1d5db;border-radius:8px;padding:20px}.health{font-weight:bold;color:#4b5563}</style></head><body><div class='card'><h1>IT-HELPER Diagnosis Report</h1><div class='health'>Health: $healthColor</div><pre>$htmlBody</pre></div></body></html>"
    [System.IO.File]::WriteAllText($htmlPath, $html, [System.Text.UTF8Encoding]::new($false))
    Write-Host "Reports saved:`n$reportPath`n$htmlPath" -ForegroundColor Green
}

function Show-ToolkitMenu {
    Clear-Host
    Write-Host ''
    Write-Host '   IT HELPER - PC SUPPORT TOOLKIT' -ForegroundColor Cyan
    Write-Host '   Portable Edition - Windows Diagnostics' -ForegroundColor DarkCyan
    if ($Script:ToolkitSession.Ticket) {
        Write-Host "   Ticket: $($Script:ToolkitSession.Ticket) | Customer: $($Script:ToolkitSession.Customer) | Consent: $($Script:ToolkitSession.Consent)" -ForegroundColor Green
    }
    Write-Host ''
    Write-Host ' DIAGNOSE (read-only)' -ForegroundColor Cyan
    Write-Host '  1. PC information        7. Top CPU/RAM processes'
    Write-Host '  2. Uptime and boot       8. Network layered test'
    Write-Host '  3. Event/blue-screen log 9. Wi-Fi report'
    Write-Host '  4. Windows Update        10. Temp/cache preview'
    Write-Host '  5. Installed software    11. BitLocker status'
    Write-Host '  6. Startup programs      12. Local admins/open shares'
    Write-Host ' 13. Disk diagnostics      14. Drivers/devices'
    Write-Host ' 15. Security status       16. Printer status'
    Write-Host ' 17. Battery report        18. Quick tools launcher'
    Write-Host ' 19. Problem database      40. Show saved Wi-Fi passwords'
    Write-Host ''
    Write-Host ' REPAIR (confirmation required)' -ForegroundColor Yellow
    Write-Host ' 20. Create restore point  26. Reset Winsock'
    Write-Host ' 21. Flush DNS            27. CHKDSK read-only scan'
    Write-Host ' 22. Network reset        28. Clear temp files'
    Write-Host ' 23. DISM + SFC sequence  29. Reset Windows Update'
    Write-Host ' 24. Defender quick scan  25. Restart print spooler'
    Write-Host ' 38. Defragment HDD       39. Partition / Format disk'
    Write-Host ''
    Write-Host ' SESSION AND REPORTS' -ForegroundColor Cyan
    Write-Host ' 30. New session/ticket    31. Technician notes'
    Write-Host ' 32. Generate TXT + HTML report'
    Write-Host ' 33. Remote support (Quick Assist)'
    Write-Host ' 34. Toolkit integrity check'
    Write-Host ' 35. Add problem/solution entry'
    Write-Host ' 36. Scan USB with Defender'
    Write-Host ''
    Write-Host ' POWER CONTROL' -ForegroundColor Yellow
    Write-Host '  37. Shut down / Restart / Boot menu'
    Write-Host '  0. Exit' -ForegroundColor Gray
}

function Show-QuickTools {
    Write-Title 'QUICK TOOLS'
    Write-Host '1 Task Manager'
    Write-Host '2 Device Manager'
    Write-Host '3 Disk Management'
    Write-Host '4 Services'
    Write-Host '5 Event Viewer'
    Write-Host '6 Control Panel'
    Write-Host '7 Printer Devices and Printers'
    Write-Host '8 System Information'
    Write-Host '9 Windows Update'
    Write-Host '0 Back'
    $choice = Read-Host 'Select'
    switch ($choice) {
        '1' { Start-ToolkitUtility TaskManager }
        '2' { Start-ToolkitUtility DeviceManager }
        '3' { Start-ToolkitUtility DiskManagement }
        '4' { Start-ToolkitUtility Services }
        '5' { Start-ToolkitUtility EventViewer }
        '6' { Start-ToolkitUtility ControlPanel }
        '7' { Start-ToolkitUtility PrinterQueue }
        '8' { Start-ToolkitUtility SystemInfo }
        '9' { Start-ToolkitUtility WindowsUpdate }
    }
}

function Start-ToolkitRemoteSupport {
    Write-Title 'REMOTE SUPPORT'
    Write-Host 'Choose Quick Assist, or press 2 for Remote Assistance.'
    $choice = Read-Host '1 Quick Assist, 2 msra.exe, 0 Back'
    if ($choice -eq '1') { Start-Process 'quickassist.exe' }
    elseif ($choice -eq '2') { Start-Process 'msra.exe' }
}

function Add-ToolkitSolution {
    Write-Title 'ADD PROBLEM/SOLUTION'
    $problem = Read-Host 'Problem keywords'
    $solution = Read-Host 'Troubleshooting steps'
    if ($problem -and $solution) {
        $entryFile = Join-Path $ToolkitRoot '12-MANUALS\custom-solutions.txt'
        Add-Content -Path $entryFile -Value "[$problem]`r`n$solution`r`n"
        Add-ToolkitActionLog "Problem solution added: $problem"
        Write-Host 'Solution saved.' -ForegroundColor Green
    }
}

function Invoke-ToolkitUSBScan {
    Write-Title 'SCAN USB TOOLKIT WITH WINDOWS DEFENDER'
    if (-not (Confirm-Action 'Scan this toolkit folder with Windows Defender now?')) { Write-Host 'Cancelled.'; return }
    try {
        Start-MpScan -ScanType CustomScan -ScanPath $ToolkitRoot
        Add-ToolkitActionLog 'Windows Defender USB toolkit scan completed'
        Write-Host 'Defender scan completed.' -ForegroundColor Green
    } catch { Write-Warning 'Windows Defender scan could not be started.' }
}

function Invoke-ToolkitPowerControl {
    Write-Title 'POWER CONTROL'
    Write-Host '1. Shut down PC'
    Write-Host '2. Restart PC'
    Write-Host '3. Restart to Windows boot/advanced startup menu'
    Write-Host '0. Back'
    $choice = Read-Host 'Select'

    switch ($choice) {
        '1' {
            if (-not (Confirm-ToolkitConsent 'Shut down the PC')) { Write-Host 'Cancelled.'; return }
            Add-ToolkitActionLog 'PC shutdown requested'
            Stop-Computer -Force
        }
        '2' {
            if (-not (Confirm-ToolkitConsent 'Restart the PC')) { Write-Host 'Cancelled.'; return }
            Add-ToolkitActionLog 'PC restart requested'
            Restart-Computer -Force
        }
        '3' {
            if (-not (Confirm-ToolkitConsent 'Restart to the Windows advanced startup/boot menu')) { Write-Host 'Cancelled.'; return }
            Add-ToolkitActionLog 'Restart to Windows advanced startup/boot menu requested'
            shutdown.exe /r /o /f /t 0
        }
    }
}

function Invoke-ToolkitDefragment {
    Write-Title 'DEFRAGMENT HDD'

    $hddCount = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object MediaType -eq 'HDD').Count
    if ($hddCount -eq 0) {
        Write-Warning 'No HDD was detected. Defragmentation is not needed for SSD storage.'
        return
    }

    Write-Host "Detected HDD drive(s): $hddCount" -ForegroundColor Green
    Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object MediaType -eq 'HDD' |
        Select-Object DeviceID, FriendlyName, HealthStatus, MediaType, Size | Format-Table -AutoSize

    $driveLetter = (Read-Host 'Enter drive letter to defragment (example: C)').Trim().TrimEnd(':').ToUpper()
    if (-not $driveLetter) { $driveLetter = $env:SystemDrive.TrimEnd(':') }

    $volume = Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue
    if (-not $volume) {
        Write-Warning "Drive $driveLetter is not available."
        return
    }
    if ($volume.FileSystem -ne 'NTFS') {
        Write-Warning "Drive $driveLetter uses $($volume.FileSystem). Defragmentation requires NTFS."
        return
    }

    if (-not (Confirm-ToolkitConsent "Defragment drive $driveLetter`: (HDD)")) { Write-Host 'Cancelled.'; return }

    try {
        Write-Host "Defragmenting drive $driveLetter`:. This may take a long time..." -ForegroundColor Yellow
        Optimize-Volume -DriveLetter $driveLetter -DefragOnly -Verbose -ErrorAction Stop
        Add-ToolkitActionLog "HDD defragmentation completed for drive $driveLetter`:"
        Write-Host "Drive $driveLetter`: defragmentation completed." -ForegroundColor Green
    }
    catch {
        Write-Warning "Defragmentation failed: $($_.Exception.Message)"
    }
}

function Invoke-ToolkitDiskUtilities {
    Write-Title 'DISK PARTITION AND FORMAT'
    Write-Host '1. Open Disk Management (partition/create/extend/shrink/delete)'
    Write-Host '2. Format a selected drive'
    Write-Host '0. Back'
    $choice = Read-Host 'Select'

    if ($choice -eq '1') {
        Start-Process 'diskmgmt.msc'
        Add-ToolkitActionLog 'Disk Management opened'
        return
    }

    if ($choice -ne '2') { return }

    Write-Host 'Available volumes:' -ForegroundColor Yellow
    Get-Volume | Where-Object DriveLetter |
        Select-Object DriveLetter, FileSystemLabel, FileSystem, HealthStatus,
            @{Name='Size(GB)';Expression={[math]::Round($_.Size / 1GB, 2)}} |
        Format-Table -AutoSize

    $driveLetter = (Read-Host 'Enter the drive letter to format (example: D)').Trim().TrimEnd(':').ToUpper()
    if (-not $driveLetter) { Write-Warning 'No drive letter entered.'; return }

    $systemDrive = $env:SystemDrive.TrimEnd(':').ToUpper()
    if ($driveLetter -eq $systemDrive) {
        Write-Warning 'The Windows system drive cannot be formatted by this tool.'
        return
    }

    $volume = Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue
    if (-not $volume) { Write-Warning "Drive $driveLetter is not available."; return }

    $fileSystem = (Read-Host 'Enter file system: NTFS, exFAT, or FAT32').Trim().ToUpper()
    if ($fileSystem -notin @('NTFS','EXFAT','FAT32')) { Write-Warning 'Invalid file system.'; return }

    $label = Read-Host 'Enter volume label (optional)'

    if (-not (Confirm-ToolkitConsent "PERMANENTLY format drive $driveLetter`:`nType= $fileSystem, Label=$label")) { Write-Host 'Cancelled.'; return }
    if (-not (Confirm-Action "FINAL CONFIRMATION: erase ALL data on drive $driveLetter`: now?`nType YES to continue")) { Write-Host 'Cancelled.'; return }

    try {
        Format-Volume -DriveLetter $driveLetter -FileSystem $fileSystem -NewFileSystemLabel $label -Confirm:$false -Force -ErrorAction Stop
        Add-ToolkitActionLog "Drive $driveLetter`: formatted as $fileSystem"
        Write-Host "Drive $driveLetter`: formatted as $fileSystem." -ForegroundColor Green
    }
    catch {
        Write-Warning "Format failed: $($_.Exception.Message)`nClose files and programs using the drive, then try again as Administrator."
    }
}

while ($true) {
    Show-ToolkitMenu
    $choice = Read-Host '`nSelect a menu number'
    switch ($choice) {
        '1' { Get-ToolkitPCInfo; Wait-Toolkit }
        '2' { Test-ToolkitUptime; Wait-Toolkit }
        '3' { Test-ToolkitEvents; Wait-Toolkit }
        '4' { Test-ToolkitWindowsUpdate; Wait-Toolkit }
        '5' { Get-ToolkitSoftware; Wait-Toolkit }
        '6' { Test-ToolkitStartupPrograms; Wait-Toolkit }
        '7' { Test-ToolkitPerformance; Wait-Toolkit }
        '8' { Test-ToolkitNetwork; Wait-Toolkit }
        '9' { Test-ToolkitWiFi; Wait-Toolkit }
        '10' { Test-ToolkitTempFiles; Wait-Toolkit }
        '11' { Test-ToolkitBitLocker; Wait-Toolkit }
        '12' { Test-ToolkitLocalSecurity; Wait-Toolkit }
        '13' { Test-ToolkitDisks; Wait-Toolkit }
        '14' { Get-ToolkitDrivers; Wait-Toolkit }
        '15' { Test-ToolkitSecurity; Wait-Toolkit }
        '16' { Test-ToolkitPrinters; Wait-Toolkit }
        '17' { Invoke-ToolkitBatteryReport; Wait-Toolkit }
        '18' { Show-QuickTools }
        '19' { Show-ToolkitSolutions; Wait-Toolkit }
        '20' { Invoke-ToolkitRestorePoint; Wait-Toolkit }
        '21' { Invoke-ToolkitFlushDNS; Wait-Toolkit }
        '22' { Invoke-ToolkitResetNetwork; Wait-Toolkit }
        '23' { Invoke-ToolkitRepairSequence; Wait-Toolkit }
        '24' { Invoke-ToolkitQuickScan; Wait-Toolkit }
        '25' { Invoke-ToolkitPrintSpooler; Wait-Toolkit }
        '26' { Invoke-ToolkitWinsockReset; Wait-Toolkit }
        '27' { Invoke-ToolkitChkdskScan; Wait-Toolkit }
        '28' { Invoke-ToolkitClearTemp; Wait-Toolkit }
        '29' { Invoke-ToolkitWindowsUpdateReset; Wait-Toolkit }
        '30' { Start-ToolkitSession }
        '31' { Set-ToolkitTechnicianNotes }
        '32' { Export-ToolkitReport; Wait-Toolkit }
        '33' { Start-ToolkitRemoteSupport }
        '34' { Invoke-ToolkitIntegrityCheck; Wait-Toolkit }
        '35' { Add-ToolkitSolution; Wait-Toolkit }
        '36' { Invoke-ToolkitUSBScan; Wait-Toolkit }
        '37' { Invoke-ToolkitPowerControl; Wait-Toolkit }
        '38' { Invoke-ToolkitDefragment; Wait-Toolkit }
        '39' { Invoke-ToolkitDiskUtilities; Wait-Toolkit }
        '40' { Invoke-ToolkitSaveWiFiPasswords; Wait-Toolkit }
        '0' { Write-Host 'Goodbye.' -ForegroundColor Cyan; break }
        default { Write-Warning 'Invalid menu option.'; Start-Sleep -Milliseconds 700 }
    }
}
