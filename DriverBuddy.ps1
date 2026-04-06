param(
    [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:ScriptPath = if ($PSCommandPath) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

trap {
    $message = $_.Exception.Message

    try {
        [System.Windows.Forms.MessageBox]::Show(
            ('DriverBuddy ran into an unexpected error.{0}{0}{1}' -f [Environment]::NewLine, $message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    catch {
    }

    Write-Error $_
    break
}

function Get-WindowsPowerShellPath {
    return Join-Path -Path $env:WINDIR -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Start-StaRelaunch {
    $arguments = @(
        '-NoProfile'
        '-NoLogo'
        '-ExecutionPolicy'
        'Bypass'
        '-STA'
        '-File'
        ('"{0}"' -f $script:ScriptPath)
    )

    Start-Process -FilePath (Get-WindowsPowerShellPath) -ArgumentList $arguments -WorkingDirectory (Split-Path -Parent $script:ScriptPath) | Out-Null
}

function Start-AdminRelaunch {
    $arguments = @(
        '-NoProfile'
        '-NoLogo'
        '-ExecutionPolicy'
        'Bypass'
        '-STA'
        '-File'
        ('"{0}"' -f $script:ScriptPath)
    )

    Start-Process -FilePath (Get-WindowsPowerShellPath) -ArgumentList $arguments -WorkingDirectory (Split-Path -Parent $script:ScriptPath) -Verb RunAs | Out-Null
}

function Format-Bytes {
    param(
        [long]$Bytes
    )

    if ($Bytes -lt 1KB) {
        return '{0} B' -f $Bytes
    }

    if ($Bytes -lt 1MB) {
        return '{0:N1} KB' -f ($Bytes / 1KB)
    }

    if ($Bytes -lt 1GB) {
        return '{0:N1} MB' -f ($Bytes / 1MB)
    }

    return '{0:N2} GB' -f ($Bytes / 1GB)
}

function Convert-DriverDateValue {
    param(
        $Value
    )

    if (-not $Value) {
        return ''
    }

    try {
        if ($Value -is [datetime]) {
            return $Value.ToString('yyyy-MM-dd')
        }

        return ([Management.ManagementDateTimeConverter]::ToDateTime([string]$Value)).ToString('yyyy-MM-dd')
    }
    catch {
        return [string]$Value
    }
}

function Convert-OperationResultCode {
    param(
        [int]$Code
    )

    switch ($Code) {
        0 { 'Not started' }
        1 { 'In progress' }
        2 { 'Succeeded' }
        3 { 'Succeeded with errors' }
        4 { 'Failed' }
        5 { 'Aborted' }
        default { 'Unknown' }
    }
}

function Convert-RebootBehavior {
    param(
        [int]$Code
    )

    switch ($Code) {
        0 { 'No reboot expected' }
        1 { 'Reboot required' }
        2 { 'May request reboot' }
        default { 'Unknown' }
    }
}

function Get-NonEmptyText {
    param(
        $Value,
        [string]$Fallback = 'Unknown'
    )

    if ($null -eq $Value) {
        return $Fallback
    }

    $text = [string]$Value

    if ([string]::IsNullOrWhiteSpace($text)) {
        return $Fallback
    }

    return $text.Trim()
}

function Join-DisplayValues {
    param(
        [object[]]$Values,
        [string]$Separator = ', '
    )

    $items = @(
        $Values |
            ForEach-Object { if ($null -ne $_) { ([string]$_).Trim() } } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Select-Object -Unique
    )

    if ($items.Count -eq 0) {
        return 'Unknown'
    }

    return ($items -join $Separator)
}

function Get-FirstNonEmptyText {
    param(
        [object[]]$Values,
        [string]$Fallback = 'Unknown'
    )

    foreach ($value in $Values) {
        if ($null -eq $value) {
            continue
        }

        $text = ([string]$value).Trim()

        if (-not [string]::IsNullOrWhiteSpace($text)) {
            return $text
        }
    }

    return $Fallback
}

function Get-ManagementInstance {
    param(
        [string]$ClassName,
        [string]$Filter
    )

    try {
        if ($Filter) {
            return Get-CimInstance -ClassName $ClassName -Filter $Filter -ErrorAction Stop
        }

        return Get-CimInstance -ClassName $ClassName -ErrorAction Stop
    }
    catch {
        try {
            if ($Filter) {
                return Get-WmiObject -Class $ClassName -Filter $Filter -ErrorAction Stop
            }

            return Get-WmiObject -Class $ClassName -ErrorAction Stop
        }
        catch {
            return $null
        }
    }
}

function Get-ObjectPropertyValue {
    param(
        $Object,
        [string]$PropertyName
    )

    if ($null -eq $Object) {
        return $null
    }

    $property = $Object.PSObject.Properties[$PropertyName]

    if ($null -eq $property) {
        return $null
    }

    return $property.Value
}

function Get-RegistryPropertyValue {
    param(
        [string]$Path,
        [string]$Name
    )

    try {
        $item = Get-ItemProperty -LiteralPath $Path -ErrorAction Stop
        $property = $item.PSObject.Properties[$Name]

        if ($null -eq $property) {
            return $null
        }

        return $property.Value
    }
    catch {
        return $null
    }
}

function Convert-ChassisToPcKind {
    param(
        [int[]]$ChassisTypes,
        [int]$PcSystemType
    )

    $codes = @($ChassisTypes | Where-Object { $_ })

    if ($codes -contains 30) { return 'Tablet' }
    if ($codes -contains 31) { return 'Convertible laptop' }
    if ($codes -contains 32) { return 'Detachable laptop' }
    if ($codes -contains 13) { return 'All-in-one desktop' }
    if ($codes -contains 9 -or $codes -contains 10 -or $codes -contains 14) { return 'Laptop' }
    if ($codes -contains 8) { return 'Portable PC' }
    if ($codes -contains 3 -or $codes -contains 4 -or $codes -contains 5 -or $codes -contains 6 -or $codes -contains 7 -or $codes -contains 15 -or $codes -contains 16) { return 'Desktop' }

    switch ($PcSystemType) {
        1 { 'Desktop' }
        2 { 'Laptop' }
        3 { 'Workstation' }
        4 { 'Server' }
        5 { 'Server' }
        6 { 'Appliance PC' }
        7 { 'Performance server' }
        default { 'PC' }
    }
}

function Get-SystemSnapshot {
    $computer = @(Get-ManagementInstance -ClassName 'Win32_ComputerSystem') | Select-Object -First 1
    $os = @(Get-ManagementInstance -ClassName 'Win32_OperatingSystem') | Select-Object -First 1
    $bios = @(Get-ManagementInstance -ClassName 'Win32_BIOS') | Select-Object -First 1
    $cpu = @(Get-ManagementInstance -ClassName 'Win32_Processor') | Select-Object -First 1
    $enclosure = @(Get-ManagementInstance -ClassName 'Win32_SystemEnclosure') | Select-Object -First 1
    $baseBoard = @(Get-ManagementInstance -ClassName 'Win32_BaseBoard') | Select-Object -First 1
    $battery = @(Get-ManagementInstance -ClassName 'Win32_Battery') | Select-Object -First 1
    $gpus = @(Get-ManagementInstance -ClassName 'Win32_VideoController')
    $diskDrives = @(Get-ManagementInstance -ClassName 'Win32_DiskDrive')
    $systemDrive = $null
    $biosRegistryPath = 'HKLM:\HARDWARE\DESCRIPTION\System\BIOS'
    $cpuRegistryPath = 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0'
    $windowsRegistryPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'

    if ($env:SystemDrive) {
        $driveFilter = "DeviceID='{0}'" -f $env:SystemDrive.Replace('\', '\\')
        $systemDrive = @(Get-ManagementInstance -ClassName 'Win32_LogicalDisk' -Filter $driveFilter) | Select-Object -First 1
    }

    $chassisTypes = @((Get-ObjectPropertyValue -Object $enclosure -PropertyName 'ChassisTypes'))
    $pcSystemType = [int](Get-ObjectPropertyValue -Object $computer -PropertyName 'PCSystemType')
    $manufacturer = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $computer -PropertyName 'Manufacturer'),
        (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'SystemManufacturer')
    )
    $model = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $computer -PropertyName 'Model'),
        (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'SystemProductName'),
        (Get-RegistryPropertyValue -Path $windowsRegistryPath -Name 'SystemProductName')
    )
    $cpuName = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $cpu -PropertyName 'Name'),
        (Get-RegistryPropertyValue -Path $cpuRegistryPath -Name 'ProcessorNameString'),
        $env:PROCESSOR_IDENTIFIER
    )
    $totalPhysicalMemory = Get-ObjectPropertyValue -Object $computer -PropertyName 'TotalPhysicalMemory'
    $pcType = Convert-ChassisToPcKind -ChassisTypes $chassisTypes -PcSystemType $pcSystemType

    if ($pcType -eq 'PC' -and $null -ne $battery) {
        $pcType = 'Laptop'
    }

    $memoryText = if ($totalPhysicalMemory) { Format-Bytes ([int64]$totalPhysicalMemory) } else { 'Unknown' }
    $gpuText = Join-DisplayValues -Values ($gpus | ForEach-Object { Get-ObjectPropertyValue -Object $_ -PropertyName 'Name' })
    $diskText = if ($systemDrive) {
        '{0} total, {1} free on {2}' -f (Format-Bytes ([int64](Get-ObjectPropertyValue -Object $systemDrive -PropertyName 'Size'))), (Format-Bytes ([int64](Get-ObjectPropertyValue -Object $systemDrive -PropertyName 'FreeSpace'))), (Get-ObjectPropertyValue -Object $systemDrive -PropertyName 'DeviceID')
    }
    elseif ($env:SystemDrive) {
        $systemDriveName = $env:SystemDrive.TrimEnd(':')
        $driveInfo = Get-PSDrive -Name $systemDriveName -PSProvider FileSystem -ErrorAction SilentlyContinue

        if ($driveInfo) {
            '{0} used, {1} free on {2}' -f (Format-Bytes ([int64]($driveInfo.Used))), (Format-Bytes ([int64]($driveInfo.Free))), $env:SystemDrive
        }
        else {
            'Unknown'
        }
    }
    elseif ($diskDrives.Count -gt 0) {
        $largestDisk = $diskDrives | Sort-Object Size -Descending | Select-Object -First 1
        '{0} primary disk' -f (Format-Bytes ([int64](Get-ObjectPropertyValue -Object $largestDisk -PropertyName 'Size')))
    }
    else {
        'Unknown'
    }

    $windowsName = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $os -PropertyName 'Caption'),
        (Get-RegistryPropertyValue -Path $windowsRegistryPath -Name 'ProductName')
    )
    $windowsVersion = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $os -PropertyName 'Version'),
        (Get-RegistryPropertyValue -Path $windowsRegistryPath -Name 'DisplayVersion'),
        (Get-RegistryPropertyValue -Path $windowsRegistryPath -Name 'CurrentBuild')
    ) -Fallback ''
    $windowsArch = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $os -PropertyName 'OSArchitecture'),
        $env:PROCESSOR_ARCHITECTURE
    ) -Fallback ''
    $windowsLine = Join-DisplayValues -Values @(
        $windowsName,
        $windowsVersion,
        $windowsArch
    ) -Separator ' | '

    $biosLine = Join-DisplayValues -Values @(
        (Get-FirstNonEmptyText -Values @(
            (Get-ObjectPropertyValue -Object $bios -PropertyName 'Manufacturer'),
            (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'BIOSVendor')
        ) -Fallback ''),
        (Join-DisplayValues -Values @(
            (Get-FirstNonEmptyText -Values @(
                (Get-ObjectPropertyValue -Object $bios -PropertyName 'SMBIOSBIOSVersion'),
                (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'BIOSVersion')
            ) -Fallback ''),
            (Get-ObjectPropertyValue -Object $bios -PropertyName 'Version')
        ) -Separator ' / ')
    ) -Separator ' | '
    $adminModeText = if ($script:IsAdministrator) { 'Admin mode enabled' } else { 'Standard mode' }
    $boardLine = Join-DisplayValues -Values @(
        (Get-FirstNonEmptyText -Values @(
            (Get-ObjectPropertyValue -Object $baseBoard -PropertyName 'Manufacturer'),
            (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'BaseBoardManufacturer')
        ) -Fallback ''),
        (Get-FirstNonEmptyText -Values @(
            (Get-ObjectPropertyValue -Object $baseBoard -PropertyName 'Product'),
            (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'BaseBoardProduct')
        ) -Fallback '')
    ) -Separator ' | '
    $computerName = Get-NonEmptyText $env:COMPUTERNAME
    $serialNumber = Get-FirstNonEmptyText -Values @(
        (Get-ObjectPropertyValue -Object $bios -PropertyName 'SerialNumber'),
        (Get-RegistryPropertyValue -Path $biosRegistryPath -Name 'SystemSerialNumber')
    )
    $adminState = if ($script:IsAdministrator) { 'Enabled' } else { 'Not enabled' }
    $displayManufacturer = if ($manufacturer -ne 'Unknown') { $manufacturer } else { $null }
    $displayModel = if ($model -ne 'Unknown') { $model } else { $null }
    $titleLine = if ($displayManufacturer -or $displayModel) {
        Join-DisplayValues -Values @($displayManufacturer, $displayModel) -Separator ' '
    }
    else {
        $computerName
    }

    if ($pcType -eq 'PC') {
        $typeHintSource = '{0} {1}' -f $manufacturer, $model

        if ($typeHintSource -match 'all[\s-]?in[\s-]?one') {
            $pcType = 'All-in-one desktop'
        }
        elseif ($typeHintSource -match 'desktop|tower') {
            $pcType = 'Desktop'
        }
        elseif ($typeHintSource -match 'laptop|notebook|ultrabook|book') {
            $pcType = 'Laptop'
        }
    }

    $summaryRows = @(
        [PSCustomObject]@{ Property = 'Detected PC type'; Value = $pcType }
        [PSCustomObject]@{ Property = 'Manufacturer'; Value = $manufacturer }
        [PSCustomObject]@{ Property = 'Model'; Value = $model }
        [PSCustomObject]@{ Property = 'Computer name'; Value = $computerName }
        [PSCustomObject]@{ Property = 'Windows'; Value = $windowsLine }
        [PSCustomObject]@{ Property = 'CPU'; Value = $cpuName }
        [PSCustomObject]@{ Property = 'Installed RAM'; Value = $memoryText }
        [PSCustomObject]@{ Property = 'Graphics'; Value = $gpuText }
        [PSCustomObject]@{ Property = 'Storage'; Value = $diskText }
        [PSCustomObject]@{ Property = 'Motherboard'; Value = $boardLine }
        [PSCustomObject]@{ Property = 'BIOS'; Value = $biosLine }
        [PSCustomObject]@{ Property = 'Serial number'; Value = $serialNumber }
        [PSCustomObject]@{ Property = 'Admin mode'; Value = $adminState }
    )

    return [PSCustomObject]@{
        PcType    = $pcType
        Title     = $titleLine
        Subtitle  = Join-DisplayValues -Values @($pcType, $windowsLine, $adminModeText) -Separator ' | '
        Summary   = @($summaryRows)
    }
}

function Get-SystemSummaryValue {
    param(
        [string]$PropertyName
    )

    $match = @($script:SystemRows | Where-Object { $_.Property -eq $PropertyName } | Select-Object -First 1)

    if ($match.Count -eq 0) {
        return ''
    }

    return [string]$match[0].Value
}

function Get-ProblemDriverHint {
    param(
        [string]$Name,
        [string]$Maker,
        [string]$DeviceId,
        [int]$ErrorCode
    )

    $signature = '{0} {1} {2}' -f $Name, $Maker, $DeviceId

    if ($signature -match 'Oculus|Meta|ViGEm') {
        return 'Meta/Oculus virtual device driver looks missing. Meta Horizon Link is the best official repair path.'
    }

    if ($signature -match 'NVIDIA|VEN_10DE') {
        return 'NVIDIA hardware detected. The NVIDIA App can pull the correct graphics driver.'
    }

    if ($signature -match 'AMD|Radeon|VEN_1002|VEN_1022') {
        return 'AMD hardware detected. AMD''s auto-detect driver tool is the safest official source.'
    }

    if ($signature -match 'Intel|VEN_8086') {
        return 'Intel hardware detected. Intel Driver & Support Assistant is the best official source.'
    }

    switch ($ErrorCode) {
        28 { return 'Windows says the driver is not installed.' }
        31 { return 'Windows cannot load the required drivers for this device.' }
        43 { return 'Windows stopped this device because it reported problems.' }
        default { return 'Windows reports a driver problem for this device.' }
    }
}

function Get-InventorySnapshot {
    $inventory = Get-CimInstance Win32_PnPSignedDriver |
        Sort-Object DeviceName, DriverProviderName, DriverVersion |
        ForEach-Object {
            [PSCustomObject]@{
                DeviceName = if ($_.DeviceName) { $_.DeviceName } else { '(Unnamed device)' }
                Provider   = if ($_.DriverProviderName) { $_.DriverProviderName } else { $_.Manufacturer }
                Version    = $_.DriverVersion
                DriverDate = Convert-DriverDateValue $_.DriverDate
                InfName    = $_.InfName
                Signed     = if ($_.IsSigned) { 'Yes' } else { 'No' }
            }
        }

    $problems = Get-CimInstance Win32_PnPEntity |
        Where-Object { $_.ConfigManagerErrorCode -ne 0 } |
        Sort-Object Name |
        ForEach-Object {
            $deviceName = if ($_.Name) { $_.Name } else { '(Unnamed device)' }
            $maker = $_.Manufacturer
            $deviceId = $_.PNPDeviceID
            $errorCode = [int]$_.ConfigManagerErrorCode

            [PSCustomObject]@{
                Name      = $deviceName
                Maker     = $maker
                Status    = if ($_.Status) { $_.Status } else { 'Unknown' }
                ErrorCode = $errorCode
                DeviceId  = $deviceId
                Hint      = Get-ProblemDriverHint -Name $deviceName -Maker $maker -DeviceId $deviceId -ErrorCode $errorCode
            }
        }

    return [PSCustomObject]@{
        Inventory = @($inventory)
        Problems  = @($problems)
    }
}

$script:DriverScanJob = {
    $ErrorActionPreference = 'Stop'

    function Format-BytesLocal {
        param(
            [long]$Bytes
        )

        if ($Bytes -lt 1KB) {
            return '{0} B' -f $Bytes
        }

        if ($Bytes -lt 1MB) {
            return '{0:N1} KB' -f ($Bytes / 1KB)
        }

        if ($Bytes -lt 1GB) {
            return '{0:N1} MB' -f ($Bytes / 1MB)
        }

        return '{0:N2} GB' -f ($Bytes / 1GB)
    }

    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $criteria = "IsInstalled=0 and Type='Driver' and IsHidden=0"
    $searchResult = $searcher.Search($criteria)

    $updates = @()

    for ($index = 0; $index -lt $searchResult.Updates.Count; $index++) {
        $update = $searchResult.Updates.Item($index)
        $parts = $update.Title -split '\s+-\s+'

        $provider = ''
        $device = ''
        $version = ''

        if ($parts.Count -ge 3) {
            $provider = $parts[0]
            $device = $parts[1]
            $version = $parts[$parts.Count - 1]
        }
        elseif ($parts.Count -eq 2) {
            $provider = $parts[0]
            $device = $parts[1]
        }
        else {
            $device = $update.Title
        }

        $sizeBytes = 0L
        try {
            $sizeBytes = [int64]$update.MaxDownloadSize
        }
        catch {
            $sizeBytes = 0L
        }

        $rebootBehavior = -1
        try {
            $rebootBehavior = [int]$update.InstallationBehavior.RebootBehavior
        }
        catch {
            $rebootBehavior = -1
        }

        $updates += [PSCustomObject]@{
            Identity       = '{0}|{1}' -f $update.Identity.UpdateID, $update.Identity.RevisionNumber
            Title          = $update.Title
            Device         = $device
            Provider       = $provider
            Version        = $version
            Size           = Format-BytesLocal $sizeBytes
            SizeBytes      = $sizeBytes
            RebootBehavior = $rebootBehavior
            Description    = if ($update.Description) { $update.Description } else { '' }
        }
    }

    [PSCustomObject]@{
        Criteria    = $criteria
        Updates     = @($updates)
        CompletedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
}

$script:DriverInstallJob = {
    param(
        [string[]]$SelectedIds
    )

    $ErrorActionPreference = 'Stop'

    if (-not $SelectedIds -or $SelectedIds.Count -eq 0) {
        throw 'No driver updates were selected.'
    }

    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $searchResult = $searcher.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
    $collection = New-Object -ComObject Microsoft.Update.UpdateColl
    $selectedTitles = @()

    for ($index = 0; $index -lt $searchResult.Updates.Count; $index++) {
        $update = $searchResult.Updates.Item($index)
        $identity = '{0}|{1}' -f $update.Identity.UpdateID, $update.Identity.RevisionNumber

        if ($SelectedIds -contains $identity) {
            if (-not $update.EulaAccepted) {
                try {
                    $update.AcceptEula()
                }
                catch {
                }
            }

            [void]$collection.Add($update)
            $selectedTitles += $update.Title
        }
    }

    if ($collection.Count -eq 0) {
        throw 'The selected driver updates are no longer available. Please scan again.'
    }

    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $collection
    $downloadResult = $downloader.Download()

    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $collection
    $installResult = $installer.Install()

    $details = @()

    for ($index = 0; $index -lt $collection.Count; $index++) {
        $updateResult = $installResult.GetUpdateResult($index)
        $details += [PSCustomObject]@{
            Title          = $collection.Item($index).Title
            ResultCode     = [int]$updateResult.ResultCode
            HResult        = ('0x{0:X8}' -f ([uint32]$updateResult.HResult))
            RebootRequired = [bool]$updateResult.RebootRequired
        }
    }

    [PSCustomObject]@{
        SelectedTitles     = @($selectedTitles)
        DownloadResultCode = [int]$downloadResult.ResultCode
        InstallResultCode  = [int]$installResult.ResultCode
        Details            = @($details)
        RebootRequired     = [bool]$installResult.RebootRequired
        CompletedAt        = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
}

$script:ProblemFixJob = {
    $ErrorActionPreference = 'Stop'

    function Get-ProblemHintLocal {
        param(
            [string]$Name,
            [string]$Maker,
            [string]$DeviceId,
            [int]$ErrorCode
        )

        $signature = '{0} {1} {2}' -f $Name, $Maker, $DeviceId

        if ($signature -match 'Oculus|Meta|ViGEm') {
            return 'Meta/Oculus virtual device driver looks missing. Meta Horizon Link is the best official repair path.'
        }

        if ($signature -match 'NVIDIA|VEN_10DE') {
            return 'NVIDIA hardware detected. The NVIDIA App can pull the correct graphics driver.'
        }

        if ($signature -match 'AMD|Radeon|VEN_1002|VEN_1022') {
            return 'AMD hardware detected. AMD''s auto-detect driver tool is the safest official source.'
        }

        if ($signature -match 'Intel|VEN_8086') {
            return 'Intel hardware detected. Intel Driver & Support Assistant is the best official source.'
        }

        switch ($ErrorCode) {
            28 { return 'Windows says the driver is not installed.' }
            31 { return 'Windows cannot load the required drivers for this device.' }
            43 { return 'Windows stopped this device because it reported problems.' }
            default { return 'Windows reports a driver problem for this device.' }
        }
    }

    function Get-ProblemRowsLocal {
        return @(
            Get-CimInstance Win32_PnPEntity |
                Where-Object { $_.ConfigManagerErrorCode -ne 0 } |
                Sort-Object Name |
                ForEach-Object {
                    $deviceName = if ($_.Name) { $_.Name } else { '(Unnamed device)' }
                    $maker = $_.Manufacturer
                    $deviceId = $_.PNPDeviceID
                    $errorCode = [int]$_.ConfigManagerErrorCode

                    [PSCustomObject]@{
                        Name      = $deviceName
                        Maker     = $maker
                        Status    = if ($_.Status) { $_.Status } else { 'Unknown' }
                        ErrorCode = $errorCode
                        DeviceId  = $deviceId
                        Hint      = Get-ProblemHintLocal -Name $deviceName -Maker $maker -DeviceId $deviceId -ErrorCode $errorCode
                    }
                }
        )
    }

    $beforeProblems = @(Get-ProblemRowsLocal)
    $restartAttempts = @()
    $scanOutput = ''

    foreach ($problem in $beforeProblems) {
        if ([string]::IsNullOrWhiteSpace([string]$problem.DeviceId)) {
            continue
        }

        try {
            $restartOutput = (& pnputil.exe /restart-device $problem.DeviceId 2>&1 | Out-String).Trim()
        }
        catch {
            $restartOutput = $_.Exception.Message
        }

        $restartAttempts += [PSCustomObject]@{
            Name     = $problem.Name
            DeviceId = $problem.DeviceId
            Output   = $restartOutput
        }
    }

    try {
        $scanOutput = (& pnputil.exe /scan-devices 2>&1 | Out-String).Trim()
    }
    catch {
        $scanOutput = $_.Exception.Message
    }

    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $searchResult = $searcher.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
    $collection = New-Object -ComObject Microsoft.Update.UpdateColl
    $selectedTitles = @()

    for ($index = 0; $index -lt $searchResult.Updates.Count; $index++) {
        $update = $searchResult.Updates.Item($index)

        if (-not $update.EulaAccepted) {
            try {
                $update.AcceptEula()
            }
            catch {
            }
        }

        [void]$collection.Add($update)
        $selectedTitles += $update.Title
    }

    $downloadResultCode = -1
    $installResultCode = -1
    $rebootRequired = $false
    $details = @()

    if ($collection.Count -gt 0) {
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $collection
        $downloadResult = $downloader.Download()
        $downloadResultCode = [int]$downloadResult.ResultCode

        $installer = $session.CreateUpdateInstaller()
        $installer.Updates = $collection
        $installResult = $installer.Install()
        $installResultCode = [int]$installResult.ResultCode
        $rebootRequired = [bool]$installResult.RebootRequired

        for ($index = 0; $index -lt $collection.Count; $index++) {
            $updateResult = $installResult.GetUpdateResult($index)
            $details += [PSCustomObject]@{
                Title          = $collection.Item($index).Title
                ResultCode     = [int]$updateResult.ResultCode
                HResult        = ('0x{0:X8}' -f ([uint32]$updateResult.HResult))
                RebootRequired = [bool]$updateResult.RebootRequired
            }
        }
    }

    $remainingProblems = @(Get-ProblemRowsLocal)

    [PSCustomObject]@{
        BeforeProblems     = @($beforeProblems)
        RestartAttempts    = @($restartAttempts)
        ScanOutput         = $scanOutput
        InstalledTitles    = @($selectedTitles)
        DownloadResultCode = $downloadResultCode
        InstallResultCode  = $installResultCode
        Details            = @($details)
        RebootRequired     = $rebootRequired
        RemainingProblems  = @($remainingProblems)
        CompletedAt        = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    }
}

function Invoke-SelfTest {
    Write-Host 'DriverBuddy self-test'
    Write-Host '---------------------'
    Write-Host ('PowerShell: {0}' -f $PSVersionTable.PSVersion)
    Write-Host ('Windows PowerShell path: {0}' -f (Get-WindowsPowerShellPath))
    $script:IsAdministrator = Test-IsAdministrator
    Write-Host ('Running as admin: {0}' -f $script:IsAdministrator)

    try {
        $null = New-Object -ComObject Microsoft.Update.Session
        Write-Host 'Windows Update COM API: OK'
    }
    catch {
        Write-Host ('Windows Update COM API: FAILED - {0}' -f $_.Exception.Message)
    }

    try {
        $sampleDrivers = Get-CimInstance Win32_PnPSignedDriver | Select-Object -First 3
        Write-Host ('CIM driver query: OK ({0} sample rows)' -f @($sampleDrivers).Count)
    }
    catch {
        Write-Host ('CIM driver query: FAILED - {0}' -f $_.Exception.Message)
    }

    try {
        $system = Get-SystemSnapshot
        Write-Host ('Detected PC type: {0}' -f $system.PcType)
        Write-Host ('Detected system: {0}' -f $system.Title)
    }
    catch {
        Write-Host ('System overview query: FAILED - {0}' -f $_.Exception.Message)
    }
}

if ($SelfTest) {
    Invoke-SelfTest
    exit 0
}

if ([Threading.Thread]::CurrentThread.ApartmentState -ne [Threading.ApartmentState]::STA) {
    Start-StaRelaunch
    exit
}

[System.Windows.Forms.Application]::EnableVisualStyles()

$script:IsAdministrator = Test-IsAdministrator
$script:CurrentScanJob = $null
$script:CurrentInstallJob = $null
$script:CurrentProblemFixJob = $null
$script:IsCompletingScan = $false
$script:IsCompletingInstall = $false
$script:IsCompletingProblemFix = $false
$script:AvailableUpdates = @()
$script:InventoryRows = @()
$script:ProblemRows = @()
$script:SystemRows = @()

function New-FlatButton {
    param(
        [string]$Text,
        [int]$Width,
        [System.Drawing.Color]$BackColor,
        [System.Drawing.Color]$ForeColor
    )

    $button = New-Object System.Windows.Forms.Button
    $button.Text = $Text
    $button.Width = $Width
    $button.Height = 34
    $button.Margin = New-Object System.Windows.Forms.Padding(0, 0, 10, 0)
    $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $button.FlatAppearance.BorderSize = 0
    $button.BackColor = $BackColor
    $button.ForeColor = $ForeColor
    $button.Cursor = [System.Windows.Forms.Cursors]::Hand
    $button.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 9.0, [System.Drawing.FontStyle]::Regular)
    return $button
}

function New-Grid {
    $grid = New-Object System.Windows.Forms.DataGridView
    $grid.Dock = [System.Windows.Forms.DockStyle]::Fill
    $grid.BackgroundColor = [System.Drawing.Color]::White
    $grid.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.AllowUserToResizeRows = $false
    $grid.MultiSelect = $true
    $grid.ReadOnly = $true
    $grid.RowHeadersVisible = $false
    $grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $grid.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
    $grid.EnableHeadersVisualStyles = $false
    $grid.GridColor = [System.Drawing.Color]::FromArgb(229, 233, 240)
    $grid.ColumnHeadersHeight = 36
    $grid.ColumnHeadersHeightSizeMode = [System.Windows.Forms.DataGridViewColumnHeadersHeightSizeMode]::DisableResizing
    $grid.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(244, 247, 252)
    $grid.ColumnHeadersDefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(42, 57, 79)
    $grid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 9.0, [System.Drawing.FontStyle]::Regular)
    $grid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(226, 238, 255)
    $grid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::FromArgb(30, 38, 50)
    $grid.DefaultCellStyle.BackColor = [System.Drawing.Color]::White
    $grid.DefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(43, 52, 65)
    $grid.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 4, 6, 4)
    $grid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(250, 252, 255)
    return $grid
}

function Add-GridColumns {
    param(
        [System.Windows.Forms.DataGridView]$Grid,
        [System.Windows.Forms.DataGridViewColumn[]]$Columns
    )

    foreach ($column in $Columns) {
        [void]$Grid.Columns.Add($column)
    }
}

function New-StatCard {
    param(
        [string]$Caption,
        [System.Drawing.Color]$Accent
    )

    $panel = New-Object System.Windows.Forms.Panel
    $panel.Width = 250
    $panel.Height = 66
    $panel.Margin = New-Object System.Windows.Forms.Padding(0, 0, 14, 0)
    $panel.BackColor = [System.Drawing.Color]::White
    $panel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle

    $accentPanel = New-Object System.Windows.Forms.Panel
    $accentPanel.Dock = [System.Windows.Forms.DockStyle]::Left
    $accentPanel.Width = 6
    $accentPanel.BackColor = $Accent

    $captionLabel = New-Object System.Windows.Forms.Label
    $captionLabel.Text = $Caption
    $captionLabel.Location = New-Object System.Drawing.Point(20, 12)
    $captionLabel.Size = New-Object System.Drawing.Size(180, 20)
    $captionLabel.Font = New-Object System.Drawing.Font('Segoe UI', 9.0, [System.Drawing.FontStyle]::Regular)
    $captionLabel.ForeColor = [System.Drawing.Color]::FromArgb(89, 102, 122)

    $valueLabel = New-Object System.Windows.Forms.Label
    $valueLabel.Text = '0'
    $valueLabel.Location = New-Object System.Drawing.Point(20, 30)
    $valueLabel.Size = New-Object System.Drawing.Size(200, 28)
    $valueLabel.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 16.0, [System.Drawing.FontStyle]::Regular)
    $valueLabel.ForeColor = [System.Drawing.Color]::FromArgb(31, 41, 55)

    $panel.Controls.Add($valueLabel)
    $panel.Controls.Add($captionLabel)
    $panel.Controls.Add($accentPanel)

    return [PSCustomObject]@{
        Panel      = $panel
        ValueLabel = $valueLabel
    }
}

function Add-LogLine {
    param(
        [string]$Message
    )

    $timestamp = Get-Date -Format 'HH:mm:ss'
    $logTextBox.AppendText(('[{0}] {1}{2}' -f $timestamp, $Message, [Environment]::NewLine))
    $logTextBox.SelectionStart = $logTextBox.TextLength
    $logTextBox.ScrollToCaret()
}

function Set-StatusText {
    param(
        [string]$Message
    )

    $statusLabel.Text = $Message
}

function Request-AdminMode {
    if ($script:IsAdministrator) {
        return $true
    }

    $choice = [System.Windows.Forms.MessageBox]::Show(
        'DriverBuddy can show specs and scan for updates without admin rights, but installing drivers needs administrator permission. Relaunch in admin mode now?',
        'DriverBuddy',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )

    if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
        try {
            Start-AdminRelaunch

            if ($form) {
                $form.Close()
            }
        }
        catch {
            Add-LogLine ('Admin relaunch was canceled or failed: {0}' -f $_.Exception.Message)
            Set-StatusText 'Admin relaunch did not complete.'
        }
    }

    return $false
}

function Ensure-DirectoryExists {
    param(
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'A folder path is required.'
    }

    if (-not (Test-Path -LiteralPath $Path)) {
        [void](New-Item -ItemType Directory -Path $Path -Force)
    }

    return $Path
}

function Resolve-ExistingPath {
    param(
        [string[]]$Paths
    )

    foreach ($path in @($Paths)) {
        if ($path -and (Test-Path -LiteralPath $path)) {
            return $path
        }
    }

    return $null
}

function Get-DriverBuddyTempRoot {
    $tempRoot = Join-Path -Path $env:TEMP -ChildPath 'DriverBuddy'
    return (Ensure-DirectoryExists -Path $tempRoot)
}

function Convert-ToAbsoluteUrl {
    param(
        [string]$BaseUrl,
        [string]$Url
    )

    if ([string]::IsNullOrWhiteSpace($Url)) {
        return ''
    }

    $normalizedUrl = $Url.Trim()
    $normalizedUrl = $normalizedUrl -replace '&amp;', '&'
    $normalizedUrl = $normalizedUrl -replace '\\u002F', '/'
    $normalizedUrl = $normalizedUrl -replace '\/', '/'

    if ($normalizedUrl -match '^(https?|ftp)://') {
        return $normalizedUrl
    }

    try {
        $baseUri = [uri]$BaseUrl
        return ([uri]::new($baseUri, $normalizedUrl)).AbsoluteUri
    }
    catch {
        return $normalizedUrl
    }
}

function Get-OfficialPageContent {
    param(
        [string]$Url
    )

    if ([string]::IsNullOrWhiteSpace($Url)) {
        return ''
    }

    try {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        }
        catch {
        }

        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers @{ 'User-Agent' = 'DriverBuddy' } -ErrorAction Stop
        return [string]$response.Content
    }
    catch {
        throw ('Could not read the official vendor page at {0}. {1}' -f $Url, $_.Exception.Message)
    }
}

function Resolve-OfficialDownload {
    param(
        [psobject]$Source
    )

    if (-not $Source -or [string]::IsNullOrWhiteSpace([string]$Source.DownloadPageUrl)) {
        return $null
    }

    $html = Get-OfficialPageContent -Url $Source.DownloadPageUrl

    foreach ($pattern in @($Source.DownloadPatterns)) {
        if ([string]::IsNullOrWhiteSpace([string]$pattern)) {
            continue
        }

        $match = [regex]::Match($html, [string]$pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

        if (-not $match.Success) {
            continue
        }

        $candidateUrl = if ($match.Groups['url'].Success) { $match.Groups['url'].Value } else { $match.Value }
        $absoluteUrl = Convert-ToAbsoluteUrl -BaseUrl $Source.DownloadPageUrl -Url $candidateUrl

        if ([string]::IsNullOrWhiteSpace($absoluteUrl)) {
            continue
        }

        $fileName = ''

        try {
            $fileName = [IO.Path]::GetFileName(([uri]$absoluteUrl).LocalPath)
        }
        catch {
            $fileName = ''
        }

        if ([string]::IsNullOrWhiteSpace($fileName)) {
            $fileName = '{0}.exe' -f $Source.Id
        }

        return [PSCustomObject]@{
            Url      = $absoluteUrl
            FileName = $fileName
        }
    }

    return $null
}

function Download-OfficialVendorTool {
    param(
        [psobject]$Source
    )

    $download = Resolve-OfficialDownload -Source $Source

    if (-not $download) {
        return $null
    }

    $downloadFolder = Ensure-DirectoryExists -Path (Join-Path -Path (Get-DriverBuddyTempRoot) -ChildPath ('OfficialTools\{0}' -f $Source.Id))
    $destinationPath = Join-Path -Path $downloadFolder -ChildPath $download.FileName

    Set-StatusText ('Downloading {0} from the official vendor site...' -f $Source.Name)
    Add-LogLine ('Downloading vendor tool from {0}' -f $download.Url)
    [System.Windows.Forms.Application]::DoEvents()

    try {
        Invoke-WebRequest -Uri $download.Url -UseBasicParsing -Headers @{ 'User-Agent' = 'DriverBuddy' } -OutFile $destinationPath -ErrorAction Stop
    }
    catch {
        try {
            Start-BitsTransfer -Source $download.Url -Destination $destinationPath -ErrorAction Stop
        }
        catch {
            throw ('Could not download {0}. {1}' -f $Source.Name, $_.Exception.Message)
        }
    }

    return $destinationPath
}

function Test-HpBusinessSystem {
    $signature = ('{0} {1}' -f (Get-SystemSummaryValue -PropertyName 'Manufacturer'), (Get-SystemSummaryValue -PropertyName 'Model')).Trim()

    if ($signature -notmatch 'HP|Hewlett') {
        return $false
    }

    if ($signature -match 'OMEN|Victus|Pavilion|ENVY|Spectre|Chromebook|Notebook PC|Laptop') {
        return $false
    }

    return $true
}

function Invoke-StartProcessVisible {
    param(
        [string]$FilePath,
        [string[]]$ArgumentList
    )

    $workingDirectory = Split-Path -Path $FilePath -Parent

    if (@($ArgumentList).Count -gt 0) {
        Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $workingDirectory | Out-Null
    }
    else {
        Start-Process -FilePath $FilePath -WorkingDirectory $workingDirectory | Out-Null
    }
}

function Invoke-HpImageAssistantInstall {
    param(
        [psobject]$Source
    )

    $toolRoot = Ensure-DirectoryExists -Path (Join-Path -Path (Get-DriverBuddyTempRoot) -ChildPath 'OfficialTools\hp-oem\HPIA')
    $hpiaPath = Resolve-ExistingPath -Paths @(
        (Join-Path -Path $toolRoot -ChildPath 'HPImageAssistant.exe'),
        (Join-Path -Path $toolRoot -ChildPath 'HP Image Assistant\HPImageAssistant.exe')
    )

    if (-not $hpiaPath) {
        $installerPath = Download-OfficialVendorTool -Source $Source

        if (-not $installerPath) {
            throw 'DriverBuddy could not locate the HP Image Assistant download on the official HP site.'
        }

        Set-StatusText 'Preparing HP Image Assistant...'
        Add-LogLine ('Extracting HP Image Assistant from {0}' -f (Split-Path -Leaf $installerPath))
        [System.Windows.Forms.Application]::DoEvents()

        $extractArgs = @('/s', '/e', ('/f "{0}"' -f $toolRoot))
        $extractProcess = Start-Process -FilePath $installerPath -ArgumentList $extractArgs -Wait -PassThru -WindowStyle Hidden

        if ($extractProcess.ExitCode -ne 0) {
            throw ('HP Image Assistant extraction finished with exit code {0}.' -f $extractProcess.ExitCode)
        }

        $hpiaPath = Resolve-ExistingPath -Paths @(
            (Get-ChildItem -Path $toolRoot -Filter 'HPImageAssistant.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName -First 5)
        )
    }

    if (-not $hpiaPath) {
        throw 'HP Image Assistant could not be prepared from the official HP download.'
    }

    $softpaqFolder = Ensure-DirectoryExists -Path (Join-Path -Path (Get-DriverBuddyTempRoot) -ChildPath 'OfficialTools\hp-oem\SoftPaqs')
    $reportFolder = Ensure-DirectoryExists -Path (Join-Path -Path (Get-DriverBuddyTempRoot) -ChildPath 'OfficialTools\hp-oem\Reports')
    $arguments = @(
        '/Operation:Analyze'
        '/Action:Install'
        '/Category:Drivers'
        '/InstallType:AutoInstallable'
        '/Silent'
        '/Noninteractive'
        '/AutoCleanup'
        ('/SoftPaqDownloadFolder:"{0}"' -f $softpaqFolder)
        ('/ReportFolder:"{0}"' -f $reportFolder)
    )

    Set-StatusText 'Running HP Image Assistant for this PC...'
    Add-LogLine ('Running HP Image Assistant for the detected HP system: {0}' -f (Get-SystemSummaryValue -PropertyName 'Model'))
    [System.Windows.Forms.Application]::DoEvents()

    $process = Start-Process -FilePath $hpiaPath -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden

    return [PSCustomObject]@{
        Mode          = 'automation'
        DisplayName   = $Source.Name
        Summary       = ('HP Image Assistant finished with exit code {0}.' -f $process.ExitCode)
        RebootLikely  = ($process.ExitCode -eq 3010)
        RefreshNeeded = $true
    }
}

function Invoke-DellCommandUpdateInstall {
    param(
        [psobject]$Source
    )

    $cliPath = Resolve-ExistingPath -Paths $Source.AutomationPaths

    if (-not $cliPath) {
        return $null
    }

    $logFolder = Ensure-DirectoryExists -Path (Join-Path -Path (Get-DriverBuddyTempRoot) -ChildPath 'OfficialTools\dell-oem')
    $logPath = Join-Path -Path $logFolder -ChildPath ('dcu-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $arguments = @(
        '/applyUpdates'
        '-silent'
        '-updateType=driver'
        '-reboot=disable'
        ('-outputLog="{0}"' -f $logPath)
    )

    Set-StatusText 'Running Dell Command | Update for driver updates...'
    Add-LogLine 'Running Dell Command | Update in silent driver-only mode.'
    [System.Windows.Forms.Application]::DoEvents()

    $process = Start-Process -FilePath $cliPath -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden

    return [PSCustomObject]@{
        Mode          = 'automation'
        DisplayName   = $Source.Name
        Summary       = ('Dell Command | Update finished with exit code {0}.' -f $process.ExitCode)
        RebootLikely  = ($process.ExitCode -eq 3010)
        RefreshNeeded = $true
    }
}

function Invoke-LenovoSystemUpdateInstall {
    param(
        [psobject]$Source
    )

    $systemUpdatePath = Resolve-ExistingPath -Paths $Source.AutomationPaths

    if (-not $systemUpdatePath) {
        return $null
    }

    $policyPath = 'HKLM:\SOFTWARE\Policies\Lenovo\System Update\UserSettings\General'
    $propertyName = 'AdminCommandLine'
    $previousValue = Get-RegistryPropertyValue -Path $policyPath -Name $propertyName
    $hadPreviousValue = $null -ne $previousValue
    $adminCommand = '/CM -search R -action INSTALL -packagetypes 2 -includerebootpackages 3 -noreboot -noicon -nolicense -exporttowmi'

    Ensure-DirectoryExists -Path (Join-Path -Path (Get-DriverBuddyTempRoot) -ChildPath 'OfficialTools\lenovo-oem') | Out-Null

    try {
        [void](New-Item -Path $policyPath -Force)
        Set-ItemProperty -Path $policyPath -Name $propertyName -Value $adminCommand -Force

        Set-StatusText 'Running Lenovo System Update for driver packages...'
        Add-LogLine 'Running Lenovo System Update in command-line driver mode.'
        [System.Windows.Forms.Application]::DoEvents()

        $process = Start-Process -FilePath $systemUpdatePath -ArgumentList '/CM' -Wait -PassThru -WindowStyle Hidden

        return [PSCustomObject]@{
            Mode          = 'automation'
            DisplayName   = $Source.Name
            Summary       = ('Lenovo System Update finished with exit code {0}.' -f $process.ExitCode)
            RebootLikely  = ($process.ExitCode -eq 3010)
            RefreshNeeded = $true
        }
    }
    finally {
        if ($hadPreviousValue) {
            Set-ItemProperty -Path $policyPath -Name $propertyName -Value $previousValue -Force
        }
        else {
            Remove-ItemProperty -Path $policyPath -Name $propertyName -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-OfficialDriverSource {
    param(
        [psobject]$Source
    )

    $localPath = Resolve-ExistingPath -Paths $Source.Paths

    switch ($Source.Automation) {
        'hp' {
            if (Test-HpBusinessSystem) {
                try {
                    return (Invoke-HpImageAssistantInstall -Source $Source)
                }
                catch {
                    Add-LogLine ('HP Image Assistant automation was not available: {0}' -f $_.Exception.Message)
                }
            }

            if ($localPath) {
                Invoke-StartProcessVisible -FilePath $localPath -ArgumentList @()
                return [PSCustomObject]@{
                    Mode          = 'launch'
                    DisplayName   = $Source.Name
                    Summary       = ('Launched {0} for this HP system.' -f $Source.Name)
                    RebootLikely  = $false
                    RefreshNeeded = $false
                }
            }
        }
        'dell' {
            $dellResult = Invoke-DellCommandUpdateInstall -Source $Source

            if ($dellResult) {
                return $dellResult
            }
        }
        'lenovo' {
            $lenovoResult = Invoke-LenovoSystemUpdateInstall -Source $Source

            if ($lenovoResult) {
                return $lenovoResult
            }
        }
    }

    if ($localPath) {
        Invoke-StartProcessVisible -FilePath $localPath -ArgumentList @()
        return [PSCustomObject]@{
            Mode          = 'launch'
            DisplayName   = $Source.Name
            Summary       = ('Launched {0} from this PC.' -f $Source.Name)
            RebootLikely  = $false
            RefreshNeeded = $false
        }
    }

    if ($Source.DownloadPageUrl) {
        try {
            $downloadedTool = Download-OfficialVendorTool -Source $Source

            if ($downloadedTool) {
                Add-LogLine ('Downloaded official vendor tool to {0}' -f $downloadedTool)
                Invoke-StartProcessVisible -FilePath $downloadedTool -ArgumentList @()

                return [PSCustomObject]@{
                    Mode          = 'downloaded'
                    DisplayName   = $Source.Name
                    Summary       = ('Downloaded and launched the official installer for {0}.' -f $Source.Name)
                    RebootLikely  = $false
                    RefreshNeeded = $false
                }
            }
        }
        catch {
            Add-LogLine ('Official download attempt failed for {0}: {1}' -f $Source.Name, $_.Exception.Message)
        }
    }

    if ($Source.Url) {
        Start-Process -FilePath $Source.Url | Out-Null
        return [PSCustomObject]@{
            Mode          = 'page'
            DisplayName   = $Source.Name
            Summary       = ('Opened the official driver page for {0}.' -f $Source.Name)
            RebootLikely  = $false
            RefreshNeeded = $false
        }
    }

    return [PSCustomObject]@{
        Mode          = 'none'
        DisplayName   = $Source.Name
        Summary       = ('No local or downloadable official tool could be prepared for {0}.' -f $Source.Name)
        RebootLikely  = $false
        RefreshNeeded = $false
    }
}

function Get-OfficialDriverSources {
    param(
        [object[]]$ProblemRows
    )

    $programFilesX86 = ${env:ProgramFiles(x86)}

    if (-not $programFilesX86) {
        $programFilesX86 = $env:ProgramFiles
    }
    $catalog = @{
        'hp-oem' = [PSCustomObject]@{
            Id              = 'hp-oem'
            Name            = 'HP Support Assistant / HP Update'
            Url             = 'https://support.hp.com/us-en/drivers'
            DownloadPageUrl = 'https://ftp.ext.hp.com/pub/caps-softpaq/cmit/HPIA.html'
            DownloadPatterns = @(
                '(?<url>https://[^"''\s>]+hpcloud[^"''\s>]+\.exe)',
                '(?<url>https://[^"''\s>]+sp\d+[^"''\s>]+\.exe)'
            )
            Automation      = 'hp'
            Paths           = @(
                (Join-Path -Path $programFilesX86 -ChildPath 'HP\HP Support Framework\Resources\HPUpdate\HPUpdate.exe'),
                (Join-Path -Path $programFilesX86 -ChildPath 'HP\HP Support Framework\Resources\HPSALauncher.exe'),
                (Join-Path -Path $programFilesX86 -ChildPath 'HP\HP Support Framework\Resources\HPSAAppLauncher.exe')
            )
            AutomationPaths = @()
        }
        'dell-oem' = [PSCustomObject]@{
            Id              = 'dell-oem'
            Name            = 'Dell Command | Update / SupportAssist'
            Url             = 'https://www.dell.com/support/home/en-us?app=drivers'
            DownloadPageUrl = 'https://www.dell.com/support/product-details/en-us/product/dell-supportassist-pcs-tablets/drivers'
            DownloadPatterns = @(
                '(?<url>https://downloads\.dell\.com/[^"''\s>]+SupportAssist[^"''\s>]+\.(?:exe|msi))',
                '(?<url>https://downloads\.dell\.com/[^"''\s>]+Command[^"''\s>]+Update[^"''\s>]+\.(?:exe|msi))'
            )
            Automation      = 'dell'
            Paths           = @(
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Dell\CommandUpdate\dcu-cli.exe'),
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Dell\CommandUpdate\DellCommandUpdate.exe'),
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Dell\SupportAssistAgent\bin\SupportAssist.exe'),
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Dell\SupportAssist\SupportAssistLauncher.exe'),
                (Join-Path -Path $programFilesX86 -ChildPath 'Dell\SupportAssistAgent\bin\SupportAssist.exe')
            )
            AutomationPaths = @(
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Dell\CommandUpdate\dcu-cli.exe')
            )
        }
        'lenovo-oem' = [PSCustomObject]@{
            Id              = 'lenovo-oem'
            Name            = 'Lenovo System Update / Vantage'
            Url             = 'https://support.lenovo.com/us/en/solutions/ht037099'
            DownloadPageUrl = 'https://support.lenovo.com/us/en/solutions/ht037099'
            DownloadPatterns = @(
                '(?<url>https://download\.lenovo\.com/[^"''\s>]+(?:system[_-]?update|thininstaller)[^"''\s>]+\.(?:exe|zip))'
            )
            Automation      = 'lenovo'
            Paths           = @(
                (Join-Path -Path $programFilesX86 -ChildPath 'Lenovo\System Update\tvsu.exe'),
                (Join-Path -Path $programFilesX86 -ChildPath 'Lenovo\ThinInstaller\ThinInstaller.exe'),
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Lenovo\VantageService\LenovoVantage.exe')
            )
            AutomationPaths = @(
                (Join-Path -Path $programFilesX86 -ChildPath 'Lenovo\System Update\tvsu.exe')
            )
        }
        'nvidia-gpu' = [PSCustomObject]@{
            Id              = 'nvidia-gpu'
            Name            = 'NVIDIA App'
            Url             = 'https://www.nvidia.com/en-us/software/nvidia-app/'
            DownloadPageUrl = ''
            DownloadPatterns = @()
            Automation      = 'nvidia'
            Paths           = @(
                (Join-Path -Path $env:ProgramFiles -ChildPath 'NVIDIA Corporation\NVIDIA app\CEF\NVIDIA App.exe')
            )
            AutomationPaths = @()
        }
        'amd-gpu' = [PSCustomObject]@{
            Id              = 'amd-gpu'
            Name            = 'AMD Software: Adrenalin Edition'
            Url             = 'https://www.amd.com/en/support/download/drivers.html'
            DownloadPageUrl = 'https://www.amd.com/en/support/download/drivers.html'
            DownloadPatterns = @(
                '(?<url>https://[^"''\s>]+amd[^"''\s>]*auto[^"''\s>]*detect[^"''\s>]*\.exe)'
            )
            Automation      = 'amd'
            Paths           = @(
                (Join-Path -Path $env:ProgramFiles -ChildPath 'AMD\CNext\CNext\RadeonSoftware.exe')
            )
            AutomationPaths = @()
        }
        'intel-driver' = [PSCustomObject]@{
            Id              = 'intel-driver'
            Name            = 'Intel Driver & Support Assistant'
            Url             = 'https://www.intel.com/content/www/us/en/support/detect.html'
            DownloadPageUrl = 'https://www.intel.com/content/www/us/en/support/detect.html?iid=dc_IDSA'
            DownloadPatterns = @(
                '(?<url>https://[^"''\s>]+Intel[^"''\s>]+Driver[^"''\s>]+Support[^"''\s>]+Assistant[^"''\s>]+\.(?:exe|msi))'
            )
            Automation      = 'intel'
            Paths           = @(
                (Join-Path -Path $programFilesX86 -ChildPath 'Intel\Driver and Support Assistant\DSATray.exe')
            )
            AutomationPaths = @()
        }
        'meta-link' = [PSCustomObject]@{
            Id              = 'meta-link'
            Name            = 'Meta Horizon Link'
            Url             = 'https://www.meta.com/quest/setup/'
            DownloadPageUrl = 'https://www.meta.com/quest/setup/'
            DownloadPatterns = @(
                '(?<url>https://[^"''\s>]+OculusSetup\.exe)'
            )
            Automation      = 'meta'
            Paths           = @(
                (Join-Path -Path $env:ProgramFiles -ChildPath 'Oculus\Support\oculus-client\OculusClient.exe')
            )
            AutomationPaths = @()
        }
    }

    $targets = New-Object System.Collections.ArrayList

    function Add-DriverSource {
        param(
            [string]$SourceId,
            [string]$Reason
        )

        if (-not $catalog.ContainsKey($SourceId)) {
            return
        }

        if (@($targets | Where-Object { $_.Id -eq $SourceId }).Count -gt 0) {
            return
        }

        $entry = $catalog[$SourceId]
        [void]$targets.Add([PSCustomObject]@{
            Id              = $entry.Id
            Name            = $entry.Name
            Url             = $entry.Url
            DownloadPageUrl = $entry.DownloadPageUrl
            DownloadPatterns = @($entry.DownloadPatterns)
            Automation      = $entry.Automation
            Paths           = @($entry.Paths)
            AutomationPaths = @($entry.AutomationPaths)
            Reason          = $Reason
        })
    }

    $manufacturer = Get-SystemSummaryValue -PropertyName 'Manufacturer'
    $graphics = Get-SystemSummaryValue -PropertyName 'Graphics'

    switch -Regex ($manufacturer) {
        'HP|Hewlett' { Add-DriverSource -SourceId 'hp-oem' -Reason 'HP system detected.' }
        'Dell' { Add-DriverSource -SourceId 'dell-oem' -Reason 'Dell system detected.' }
        'Lenovo' { Add-DriverSource -SourceId 'lenovo-oem' -Reason 'Lenovo system detected.' }
    }

    if ($graphics -match 'NVIDIA') {
        Add-DriverSource -SourceId 'nvidia-gpu' -Reason 'NVIDIA graphics detected.'
    }

    if ($graphics -match 'AMD|Radeon') {
        Add-DriverSource -SourceId 'amd-gpu' -Reason 'AMD graphics detected.'
    }

    if ($graphics -match 'Intel') {
        Add-DriverSource -SourceId 'intel-driver' -Reason 'Intel graphics detected.'
    }

    foreach ($update in @($script:AvailableUpdates)) {
        $signature = '{0} {1} {2}' -f $update.Provider, $update.Device, $update.Title

        if ($signature -match 'NVIDIA') {
            Add-DriverSource -SourceId 'nvidia-gpu' -Reason 'NVIDIA driver updates are pending.'
        }
        elseif ($signature -match 'AMD|Radeon') {
            Add-DriverSource -SourceId 'amd-gpu' -Reason 'AMD driver updates are pending.'
        }
        elseif ($signature -match 'Intel') {
            Add-DriverSource -SourceId 'intel-driver' -Reason 'Intel driver updates are pending.'
        }
    }

    foreach ($problem in @($ProblemRows)) {
        $signature = '{0} {1} {2}' -f $problem.Name, $problem.Maker, $problem.DeviceId

        if ($signature -match 'Oculus|Meta|ViGEm') {
            Add-DriverSource -SourceId 'meta-link' -Reason 'Meta/Oculus virtual device problem detected.'
        }
        elseif ($signature -match 'NVIDIA|VEN_10DE') {
            Add-DriverSource -SourceId 'nvidia-gpu' -Reason 'NVIDIA device problem detected.'
        }
        elseif ($signature -match 'AMD|Radeon|VEN_1002|VEN_1022') {
            Add-DriverSource -SourceId 'amd-gpu' -Reason 'AMD device problem detected.'
        }
        elseif ($signature -match 'Intel|VEN_8086') {
            Add-DriverSource -SourceId 'intel-driver' -Reason 'Intel device problem detected.'
        }
    }

    return @($targets)
}

function Start-OfficialDriverSources {
    param(
        [string]$Trigger = 'driver updates',
        [object[]]$ProblemRows = $script:ProblemRows
    )

    $sources = @(Get-OfficialDriverSources -ProblemRows $ProblemRows)

    if ($sources.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            'DriverBuddy could not identify a specific OEM or component-vendor updater for this PC yet.',
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
        return
    }

    $messageLines = New-Object System.Collections.Generic.List[string]
    $messageLines.Add(('Use official vendor sources for {0}?' -f $Trigger))
    $messageLines.Add('')
    $messageLines.Add('DriverBuddy will prefer updater tools already installed on this PC.')
    $messageLines.Add('If a tool is missing and DriverBuddy knows an official vendor download, it will fetch that installer from the vendor site.')
    $messageLines.Add('If a vendor supports exact-model automatic installs, DriverBuddy will use that path and still ask before any restart.')
    $messageLines.Add('')

    foreach ($source in $sources) {
        $messageLines.Add(('- {0}: {1}' -f $source.Name, $source.Reason))
        $messageLines.Add(('  Official site: {0}' -f $source.Url))
    }

    $confirmation = [System.Windows.Forms.MessageBox]::Show(
        ($messageLines -join [Environment]::NewLine),
        'Official driver sources',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )

    if ($confirmation -ne [System.Windows.Forms.DialogResult]::Yes) {
        return
    }

    if (-not $script:IsAdministrator) {
        [void](Request-AdminMode)
        return
    }

    $actionResults = New-Object System.Collections.Generic.List[object]
    $refreshNeeded = $false
    $rebootRecommended = $false

    foreach ($source in $sources) {
        try {
            $result = Invoke-OfficialDriverSource -Source $source
            $actionResults.Add($result) | Out-Null
            Add-LogLine $result.Summary

            if ($result.RefreshNeeded) {
                $refreshNeeded = $true
            }

            if ($result.RebootLikely) {
                $rebootRecommended = $true
            }
        }
        catch {
            Add-LogLine ('Official source action failed for {0}: {1}' -f $source.Name, $_.Exception.Message)
        }
    }

    if ($refreshNeeded) {
        Refresh-InventoryDisplay
        Start-DriverScan
    }

    if ($rebootRecommended) {
        Set-StatusText 'Official vendor repair finished. A reboot may be needed to finish some changes.'
        $rebootChoice = [System.Windows.Forms.MessageBox]::Show(
            'One of the official vendor tools reported that a reboot may be required. Restart now?',
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )

        if ($rebootChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Add-LogLine 'Restart approved by user after official vendor repair.'
            Restart-Computer -Force
            return
        }

        Add-LogLine 'Restart was deferred by user after official vendor repair.'
    }
    elseif ($actionResults.Count -gt 0) {
        Set-StatusText 'Official vendor repair flow finished.'
    }
}

function Get-CheckedUpdateRows {
    $selected = @()

    foreach ($row in $availableGrid.Rows) {
        if ($row.Cells['Install'].Value -eq $true) {
            $selected += [PSCustomObject]@{
                Identity = [string]$row.Cells['Identity'].Value
                Title    = [string]$row.Cells['Title'].Value
            }
        }
    }

    return @($selected)
}

function Update-InstallButtonState {
    $scanRunning = $script:CurrentScanJob -and $script:CurrentScanJob.State -eq 'Running'
    $installRunning = $script:CurrentInstallJob -and $script:CurrentInstallJob.State -eq 'Running'
    $repairRunning = $script:CurrentProblemFixJob -and $script:CurrentProblemFixJob.State -eq 'Running'
    $busy = $scanRunning -or $installRunning -or $repairRunning -or $script:IsCompletingScan -or $script:IsCompletingInstall -or $script:IsCompletingProblemFix
    $selectedCount = @(Get-CheckedUpdateRows).Count

    $scanButton.Enabled = -not $busy
    $refreshSpecsButton.Enabled = -not $busy
    $refreshInventoryButton.Enabled = -not $busy
    $deviceManagerButton.Enabled = -not $busy
    $officialDriversButton.Enabled = -not $busy
    $problemOfficialSourcesButton.Enabled = -not $busy
    $autoFixProblemsButton.Enabled = -not $busy
    $selectAllButton.Enabled = (-not $busy -and $availableGrid.Rows.Count -gt 0)
    $clearSelectionButton.Enabled = (-not $busy -and $availableGrid.Rows.Count -gt 0)
    $installButton.Enabled = (-not $busy -and $selectedCount -gt 0 -and $script:IsAdministrator)
    $adminModeButton.Enabled = (-not $busy -and -not $script:IsAdministrator)

    if ($script:IsAdministrator) {
        $adminModeButton.Text = 'Admin Mode Enabled'
        $autoFixProblemsButton.Text = 'Auto Fix Problems'
    }
    else {
        $adminModeButton.Text = 'Enable Admin Mode'
        $autoFixProblemsButton.Text = 'Auto Fix Problems (Admin)'
    }
}

function Populate-SystemGrid {
    param(
        [object[]]$Rows,
        [string]$PcTitle,
        [string]$PcSubtitle,
        [string]$PcType
    )

    $systemGrid.Rows.Clear()

    foreach ($row in $Rows) {
        [void]$systemGrid.Rows.Add($row.Property, $row.Value)
    }

    $systemTitleLabel.Text = $PcTitle
    $systemSubtitleLabel.Text = $PcSubtitle
    $pcTypeCard.ValueLabel.Text = $PcType
}

function Refresh-SystemDisplay {
    Add-LogLine 'Refreshing system overview.'

    try {
        $snapshot = Get-SystemSnapshot
        $script:SystemRows = @($snapshot.Summary)
        Populate-SystemGrid -Rows $script:SystemRows -PcTitle $snapshot.Title -PcSubtitle $snapshot.Subtitle -PcType $snapshot.PcType
        Set-StatusText 'System overview updated.'
    }
    catch {
        Add-LogLine ('System overview refresh failed: {0}' -f $_.Exception.Message)
        Set-StatusText 'Could not read full system details.'
    }
}

function Populate-AvailableGrid {
    param(
        [object[]]$Updates
    )

    $availableGrid.Rows.Clear()

    foreach ($update in $Updates) {
        $rowIndex = $availableGrid.Rows.Add(
            $false,
            $update.Device,
            $update.Provider,
            $update.Version,
            $update.Size,
            (Convert-RebootBehavior ([int]$update.RebootBehavior)),
            $update.Title,
            $update.Identity
        )

        if ($update.Description) {
            $availableGrid.Rows[$rowIndex].Cells['Title'].ToolTipText = $update.Description
        }
    }

    $availableCard.ValueLabel.Text = [string]@($Updates).Count
    Update-InstallButtonState
}

function Populate-InventoryGrid {
    param(
        [object[]]$Inventory
    )

    $installedGrid.Rows.Clear()

    foreach ($entry in $Inventory) {
        [void]$installedGrid.Rows.Add(
            $entry.DeviceName,
            $entry.Provider,
            $entry.Version,
            $entry.DriverDate,
            $entry.InfName,
            $entry.Signed
        )
    }

    $installedCard.ValueLabel.Text = [string]@($Inventory).Count
}

function Populate-ProblemGrid {
    param(
        [object[]]$Problems
    )

    $problemGrid.Rows.Clear()

    foreach ($problem in $Problems) {
        $rowIndex = $problemGrid.Rows.Add(
            $problem.Name,
            $problem.Maker,
            $problem.Status,
            [string]$problem.ErrorCode,
            $problem.DeviceId
        )

        $problemGrid.Rows[$rowIndex].DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(255, 249, 249)

        if ($problem.PSObject.Properties['Hint']) {
            foreach ($cell in $problemGrid.Rows[$rowIndex].Cells) {
                $cell.ToolTipText = [string]$problem.Hint
            }
        }
    }

    $problemCard.ValueLabel.Text = [string]@($Problems).Count
}

function Refresh-InventoryDisplay {
    Set-StatusText 'Reading installed drivers from this PC...'
    Add-LogLine 'Refreshing installed driver inventory.'

    try {
        $snapshot = Get-InventorySnapshot
        $script:InventoryRows = @($snapshot.Inventory)
        $script:ProblemRows = @($snapshot.Problems)
        Populate-InventoryGrid -Inventory $script:InventoryRows
        Populate-ProblemGrid -Problems $script:ProblemRows

        if ($script:ProblemRows.Count -gt 0) {
            Add-LogLine ('Found {0} device(s) reporting a problem state.' -f $script:ProblemRows.Count)
        }
        else {
            Add-LogLine 'No problem devices reported by Plug and Play.'
        }

        Set-StatusText 'Installed driver inventory is up to date.'
    }
    catch {
        Add-LogLine ('Inventory refresh failed: {0}' -f $_.Exception.Message)

        if ($_.Exception.Message -match 'Access.+denied') {
            $script:InventoryRows = @()
            $script:ProblemRows = @()
            Populate-InventoryGrid -Inventory $script:InventoryRows
            Populate-ProblemGrid -Problems $script:ProblemRows
            Set-StatusText 'Detailed driver inventory may need admin mode on this PC.'
            Add-LogLine 'Tip: use Enable Admin Mode if you want the full installed driver list.'
            return
        }

        Set-StatusText 'Inventory refresh failed.'
    }
}

function Start-DriverScan {
    if ($script:CurrentScanJob -and $script:CurrentScanJob.State -eq 'Running') {
        return
    }

    if ($script:CurrentInstallJob -and $script:CurrentInstallJob.State -eq 'Running') {
        return
    }

    Set-StatusText 'Checking Windows Update for matching driver updates...'
    Add-LogLine 'Starting a driver scan through Windows Update.'
    $script:CurrentScanJob = Start-Job -ScriptBlock $script:DriverScanJob
    Update-InstallButtonState
}

function Get-JobFailureMessage {
    param(
        [System.Management.Automation.Job]$Job
    )

    if ($Job -and $Job.ChildJobs.Count -gt 0 -and $Job.ChildJobs[0].JobStateInfo.Reason) {
        return $Job.ChildJobs[0].JobStateInfo.Reason.Message
    }

    if ($Job -and $Job.JobStateInfo -and $Job.JobStateInfo.Reason) {
        return $Job.JobStateInfo.Reason.Message
    }

    return 'The background job failed for an unknown reason.'
}

function Receive-CompletedJobPayload {
    param(
        [System.Management.Automation.Job]$Job,
        [string]$Label
    )

    if (-not $Job) {
        throw ('There is no completed {0} job to process.' -f $Label)
    }

    if ($Job.State -eq 'Failed') {
        throw (Get-JobFailureMessage -Job $Job)
    }

    $items = @(Receive-Job -Job $Job -ErrorAction Stop)

    if ($items.Count -eq 0) {
        throw ('The {0} job finished without returning any results.' -f $Label)
    }

    return $items[$items.Count - 1]
}

function Complete-DriverScan {
    if ($script:IsCompletingScan) {
        return
    }

    $job = $script:CurrentScanJob

    if (-not $job) {
        return
    }

    $script:IsCompletingScan = $true
    $script:CurrentScanJob = $null

    try {
        $payload = Receive-CompletedJobPayload -Job $job -Label 'driver scan'
        $script:AvailableUpdates = @($payload.Updates)
        Populate-AvailableGrid -Updates $script:AvailableUpdates

        if ($script:AvailableUpdates.Count -eq 0) {
            Add-LogLine 'Windows Update did not offer any driver updates for this PC.'
            Set-StatusText 'No driver updates are currently offered.'
        }
        else {
            Add-LogLine ('Found {0} driver update(s) at {1}.' -f $script:AvailableUpdates.Count, $payload.CompletedAt)
            Set-StatusText ('Ready to review {0} available driver update(s).' -f $script:AvailableUpdates.Count)
        }
    }
    catch {
        Add-LogLine ('Driver scan failed: {0}' -f $_.Exception.Message)
        Set-StatusText 'Driver scan failed.'
        [System.Windows.Forms.MessageBox]::Show(
            ('Could not complete the driver scan.{0}{0}{1}' -f [Environment]::NewLine, $_.Exception.Message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    finally {
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        $script:IsCompletingScan = $false
        Update-InstallButtonState
    }
}

function Start-AutoFixProblemDevices {
    if ($script:CurrentScanJob -and $script:CurrentScanJob.State -eq 'Running') {
        return
    }

    if ($script:CurrentInstallJob -and $script:CurrentInstallJob.State -eq 'Running') {
        return
    }

    if ($script:CurrentProblemFixJob -and $script:CurrentProblemFixJob.State -eq 'Running') {
        return
    }

    if (-not $script:IsAdministrator) {
        [void](Request-AdminMode)
        return
    }

    if ($script:ProblemRows.Count -eq 0) {
        Refresh-InventoryDisplay
    }

    if ($script:ProblemRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            'No problem devices are currently listed.',
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
        return
    }

    $messageLines = New-Object System.Collections.Generic.List[string]
    $messageLines.Add(('Try to auto-fix {0} problem device(s)?' -f $script:ProblemRows.Count))
    $messageLines.Add('')
    $messageLines.Add('DriverBuddy will restart the affected devices, rescan hardware, and install any driver updates that Windows says match this PC.')
    $messageLines.Add('')

    foreach ($problem in @($script:ProblemRows | Select-Object -First 5)) {
        $messageLines.Add(('- {0} (Code {1})' -f $problem.Name, $problem.ErrorCode))
    }

    if ($script:ProblemRows.Count -gt 5) {
        $messageLines.Add(('...and {0} more.' -f ($script:ProblemRows.Count - 5)))
    }

    $messageLines.Add('')
    $messageLines.Add('If Windows cannot repair them, DriverBuddy can escalate to the official OEM/vendor updater tools next.')

    $confirmation = [System.Windows.Forms.MessageBox]::Show(
        ($messageLines -join [Environment]::NewLine),
        'Auto fix problem devices',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )

    if ($confirmation -ne [System.Windows.Forms.DialogResult]::Yes) {
        return
    }

    Set-StatusText 'Trying to repair problem devices...'
    Add-LogLine ('Starting auto-fix for {0} problem device(s).' -f $script:ProblemRows.Count)
    $script:CurrentProblemFixJob = Start-Job -ScriptBlock $script:ProblemFixJob
    Update-InstallButtonState
}

function Complete-ProblemFix {
    if ($script:IsCompletingProblemFix) {
        return
    }

    $job = $script:CurrentProblemFixJob

    if (-not $job) {
        return
    }

    $script:IsCompletingProblemFix = $true
    $script:CurrentProblemFixJob = $null

    try {
        $payload = Receive-CompletedJobPayload -Job $job -Label 'problem-device repair'
        $installedTitles = @($payload.InstalledTitles)
        $details = @($payload.Details)
        $restartAttempts = @($payload.RestartAttempts)
        $remainingProblems = @($payload.RemainingProblems)

        Add-LogLine ('Problem-device repair finished at {0}.' -f $payload.CompletedAt)

        foreach ($restart in $restartAttempts) {
            if (-not [string]::IsNullOrWhiteSpace([string]$restart.Output)) {
                Add-LogLine ('Restart-device attempt for {0}: {1}' -f $restart.Name, $restart.Output)
            }
        }

        if ($payload.ScanOutput) {
            Add-LogLine 'Hardware rescan completed.'
        }

        if ($installedTitles.Count -gt 0) {
            Add-LogLine ('Windows Update tried {0} driver update(s) during auto-fix.' -f $installedTitles.Count)

            foreach ($detail in $details) {
                Add-LogLine ('{0} -> {1} ({2})' -f $detail.Title, (Convert-OperationResultCode ([int]$detail.ResultCode)), $detail.HResult)
            }
        }
        else {
            Add-LogLine 'Windows Update did not offer additional driver updates during auto-fix.'
        }

        Refresh-InventoryDisplay
        Start-DriverScan

        if ($payload.RebootRequired) {
            Set-StatusText 'Auto-fix finished. A reboot is recommended.'
            $rebootNow = [System.Windows.Forms.MessageBox]::Show(
                'The repair flow completed and Windows says a restart is required. Restart now?',
                'DriverBuddy',
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question
            )

            if ($rebootNow -eq [System.Windows.Forms.DialogResult]::Yes) {
                Add-LogLine 'Restart approved by user after auto-fix.'
                Restart-Computer -Force
                return
            }
        }

        if ($remainingProblems.Count -gt 0) {
            Add-LogLine ('{0} problem device(s) still remain after Windows repair.' -f $remainingProblems.Count)
            Set-StatusText 'Windows repair finished, but some problem devices still need attention.'

            $officialPrompt = [System.Windows.Forms.MessageBox]::Show(
                'Some problem devices still remain. DriverBuddy can now try the official OEM/vendor tools for this exact PC and the affected devices. Run that repair step now?',
                'DriverBuddy',
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question
            )

            if ($officialPrompt -eq [System.Windows.Forms.DialogResult]::Yes) {
                Start-OfficialDriverSources -Trigger 'remaining problem devices' -ProblemRows $remainingProblems
            }
        }
        else {
            Add-LogLine 'Problem-device auto-fix cleared all currently reported problem devices.'
            Set-StatusText 'Problem-device auto-fix completed.'
        }
    }
    catch {
        Add-LogLine ('Problem-device auto-fix failed: {0}' -f $_.Exception.Message)
        Set-StatusText 'Problem-device auto-fix failed.'
        [System.Windows.Forms.MessageBox]::Show(
            ('Could not complete the problem-device repair flow.{0}{0}{1}' -f [Environment]::NewLine, $_.Exception.Message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    finally {
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        $script:IsCompletingProblemFix = $false
        Update-InstallButtonState
    }
}

function Start-SelectedInstall {
    if ($script:CurrentScanJob -and $script:CurrentScanJob.State -eq 'Running') {
        return
    }

    if ($script:CurrentInstallJob -and $script:CurrentInstallJob.State -eq 'Running') {
        return
    }

    if (-not $script:IsAdministrator) {
        [void](Request-AdminMode)
        return
    }

    $selectedRows = @(Get-CheckedUpdateRows)

    if ($selectedRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            'Pick at least one driver update before installing.',
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
        return
    }

    $preview = $selectedRows | Select-Object -First 8
    $messageLines = New-Object System.Collections.Generic.List[string]
    $messageLines.Add(('Install {0} selected driver update(s)?' -f $selectedRows.Count))
    $messageLines.Add('')

    foreach ($item in $preview) {
        $messageLines.Add($item.Title)
    }

    if ($selectedRows.Count -gt $preview.Count) {
        $messageLines.Add(('...and {0} more.' -f ($selectedRows.Count - $preview.Count)))
    }

    $messageLines.Add('')
    $messageLines.Add('DriverBuddy will ask before any reboot.')

    $confirmation = [System.Windows.Forms.MessageBox]::Show(
        ($messageLines -join [Environment]::NewLine),
        'Confirm installation',
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )

    if ($confirmation -ne [System.Windows.Forms.DialogResult]::Yes) {
        return
    }

    Set-StatusText ('Installing {0} driver update(s)...' -f $selectedRows.Count)
    Add-LogLine ('Downloading and installing {0} selected driver update(s).' -f $selectedRows.Count)
    $script:CurrentInstallJob = Start-Job -ScriptBlock $script:DriverInstallJob -ArgumentList (,($selectedRows.Identity))
    Update-InstallButtonState
}

function Complete-DriverInstall {
    if ($script:IsCompletingInstall) {
        return
    }

    $job = $script:CurrentInstallJob

    if (-not $job) {
        return
    }

    $script:IsCompletingInstall = $true
    $script:CurrentInstallJob = $null

    try {
        $payload = Receive-CompletedJobPayload -Job $job -Label 'driver install'
        $detailRows = @($payload.Details)
        $successCount = @($detailRows | Where-Object { $_.ResultCode -eq 2 }).Count

        Add-LogLine ('Install finished at {0}: {1} of {2} update(s) succeeded.' -f $payload.CompletedAt, $successCount, $detailRows.Count)

        foreach ($detail in $detailRows) {
            Add-LogLine ('{0} -> {1} ({2})' -f $detail.Title, (Convert-OperationResultCode ([int]$detail.ResultCode)), $detail.HResult)
        }

        if ($payload.RebootRequired) {
            Set-StatusText 'A reboot is recommended to finish the installed driver updates.'
            $rebootNow = [System.Windows.Forms.MessageBox]::Show(
                'Some driver changes need a restart to finish. Restart now?',
                'DriverBuddy',
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question
            )

            if ($rebootNow -eq [System.Windows.Forms.DialogResult]::Yes) {
                Add-LogLine 'Restart approved by user.'
                Restart-Computer -Force
                return
            }

            Add-LogLine 'Restart was deferred by user.'
        }
        else {
            Set-StatusText 'Driver installation finished.'
        }

        Start-DriverScan
        Refresh-InventoryDisplay
    }
    catch {
        Add-LogLine ('Driver install failed: {0}' -f $_.Exception.Message)
        Set-StatusText 'Driver install failed.'
        [System.Windows.Forms.MessageBox]::Show(
            ('Could not install the selected driver updates.{0}{0}{1}' -f [Environment]::NewLine, $_.Exception.Message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    finally {
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        $script:IsCompletingInstall = $false
        Update-InstallButtonState
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'DriverBuddy'
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.Size = New-Object System.Drawing.Size(1180, 820)
$form.MinimumSize = New-Object System.Drawing.Size(1100, 720)
$form.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9.0, [System.Drawing.FontStyle]::Regular)

$headerPanel = New-Object System.Windows.Forms.Panel
$headerPanel.Dock = [System.Windows.Forms.DockStyle]::Top
$headerPanel.Height = 86
$headerPanel.BackColor = [System.Drawing.Color]::FromArgb(21, 56, 100)
$headerPanel.Padding = New-Object System.Windows.Forms.Padding(24, 18, 24, 16)

$titleLabel = New-Object System.Windows.Forms.Label
$titleLabel.Text = 'DriverBuddy'
$titleLabel.AutoSize = $true
$titleLabel.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 20.0, [System.Drawing.FontStyle]::Regular)
$titleLabel.ForeColor = [System.Drawing.Color]::White
$titleLabel.Location = New-Object System.Drawing.Point(24, 12)

$subtitleLabel = New-Object System.Windows.Forms.Label
$subtitleLabel.Text = 'Local-only driver checks, review-first installs, and no restart without your permission.'
$subtitleLabel.AutoSize = $true
$subtitleLabel.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Regular)
$subtitleLabel.ForeColor = [System.Drawing.Color]::FromArgb(222, 232, 246)
$subtitleLabel.Location = New-Object System.Drawing.Point(26, 52)

$adminModeButton = New-FlatButton -Text 'Enable Admin Mode' -Width 170 -BackColor ([System.Drawing.Color]::FromArgb(236, 242, 250)) -ForeColor ([System.Drawing.Color]::FromArgb(28, 46, 73))
$adminModeButton.Location = New-Object System.Drawing.Point(955, 24)
$adminModeButton.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right

$headerPanel.Controls.Add($titleLabel)
$headerPanel.Controls.Add($subtitleLabel)
$headerPanel.Controls.Add($adminModeButton)

$summaryPanel = New-Object System.Windows.Forms.FlowLayoutPanel
$summaryPanel.Dock = [System.Windows.Forms.DockStyle]::Top
$summaryPanel.Height = 78
$summaryPanel.Padding = New-Object System.Windows.Forms.Padding(24, 10, 24, 8)
$summaryPanel.BackColor = [System.Drawing.Color]::Transparent

$availableCard = New-StatCard -Caption 'Available updates' -Accent ([System.Drawing.Color]::FromArgb(45, 116, 220))
$installedCard = New-StatCard -Caption 'Installed drivers' -Accent ([System.Drawing.Color]::FromArgb(27, 163, 118))
$problemCard = New-StatCard -Caption 'Problem devices' -Accent ([System.Drawing.Color]::FromArgb(214, 92, 92))
$pcTypeCard = New-StatCard -Caption 'Detected PC type' -Accent ([System.Drawing.Color]::FromArgb(121, 86, 183))

$summaryPanel.Controls.Add($availableCard.Panel)
$summaryPanel.Controls.Add($installedCard.Panel)
$summaryPanel.Controls.Add($problemCard.Panel)
$summaryPanel.Controls.Add($pcTypeCard.Panel)

$tabControl = New-Object System.Windows.Forms.TabControl
$tabControl.Dock = [System.Windows.Forms.DockStyle]::Fill
$tabControl.Padding = New-Object System.Drawing.Point(20, 8)

$overviewTab = New-Object System.Windows.Forms.TabPage
$overviewTab.Text = 'This PC'
$overviewTab.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
$overviewTab.Padding = New-Object System.Windows.Forms.Padding(16)

$availableTab = New-Object System.Windows.Forms.TabPage
$availableTab.Text = 'Needed Drivers'
$availableTab.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
$availableTab.Padding = New-Object System.Windows.Forms.Padding(16)

$installedTab = New-Object System.Windows.Forms.TabPage
$installedTab.Text = 'Installed Drivers'
$installedTab.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
$installedTab.Padding = New-Object System.Windows.Forms.Padding(16)

$problemTab = New-Object System.Windows.Forms.TabPage
$problemTab.Text = 'Problem Devices'
$problemTab.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
$problemTab.Padding = New-Object System.Windows.Forms.Padding(16)

$overviewToolbar = New-Object System.Windows.Forms.FlowLayoutPanel
$overviewToolbar.Dock = [System.Windows.Forms.DockStyle]::Top
$overviewToolbar.Height = 44
$overviewToolbar.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 12)

$refreshSpecsButton = New-FlatButton -Text 'Refresh Specs' -Width 120 -BackColor ([System.Drawing.Color]::FromArgb(45, 116, 220)) -ForeColor ([System.Drawing.Color]::White)
$overviewToolbar.Controls.Add($refreshSpecsButton)

$overviewHint = New-Object System.Windows.Forms.Label
$overviewHint.Dock = [System.Windows.Forms.DockStyle]::Top
$overviewHint.Height = 26
$overviewHint.Text = 'Use this page to confirm you are looking at the right PC before installing any driver updates.'
$overviewHint.ForeColor = [System.Drawing.Color]::FromArgb(82, 94, 112)
$overviewHint.Padding = New-Object System.Windows.Forms.Padding(2, 0, 0, 6)

$systemHeroPanel = New-Object System.Windows.Forms.Panel
$systemHeroPanel.Dock = [System.Windows.Forms.DockStyle]::Top
$systemHeroPanel.Height = 112
$systemHeroPanel.BackColor = [System.Drawing.Color]::White
$systemHeroPanel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$systemHeroPanel.Padding = New-Object System.Windows.Forms.Padding(18, 14, 18, 14)
$systemHeroPanel.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 12)

$systemTitleLabel = New-Object System.Windows.Forms.Label
$systemTitleLabel.Text = 'This PC'
$systemTitleLabel.Location = New-Object System.Drawing.Point(18, 12)
$systemTitleLabel.Size = New-Object System.Drawing.Size(900, 32)
$systemTitleLabel.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 17.0, [System.Drawing.FontStyle]::Regular)
$systemTitleLabel.ForeColor = [System.Drawing.Color]::FromArgb(31, 41, 55)

$systemSubtitleLabel = New-Object System.Windows.Forms.Label
$systemSubtitleLabel.Text = 'Detecting hardware details...'
$systemSubtitleLabel.Location = New-Object System.Drawing.Point(20, 48)
$systemSubtitleLabel.Size = New-Object System.Drawing.Size(980, 42)
$systemSubtitleLabel.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Regular)
$systemSubtitleLabel.ForeColor = [System.Drawing.Color]::FromArgb(82, 94, 112)

$systemHeroPanel.Controls.Add($systemTitleLabel)
$systemHeroPanel.Controls.Add($systemSubtitleLabel)

$systemGrid = New-Grid

$systemPropertyColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$systemPropertyColumn.Name = 'Property'
$systemPropertyColumn.HeaderText = 'Property'
$systemPropertyColumn.Width = 190

$systemValueColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$systemValueColumn.Name = 'Value'
$systemValueColumn.HeaderText = 'Value'
$systemValueColumn.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$systemValueColumn.FillWeight = 100

Add-GridColumns -Grid $systemGrid -Columns @($systemPropertyColumn, $systemValueColumn)

$overviewTab.Controls.Add($systemGrid)
$overviewTab.Controls.Add($overviewHint)
$overviewTab.Controls.Add($systemHeroPanel)
$overviewTab.Controls.Add($overviewToolbar)

$availableToolbar = New-Object System.Windows.Forms.FlowLayoutPanel
$availableToolbar.Dock = [System.Windows.Forms.DockStyle]::Top
$availableToolbar.Height = 44
$availableToolbar.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 12)

$scanButton = New-FlatButton -Text 'Scan for Drivers' -Width 140 -BackColor ([System.Drawing.Color]::FromArgb(45, 116, 220)) -ForeColor ([System.Drawing.Color]::White)
$officialDriversButton = New-FlatButton -Text 'Official Sources' -Width 130 -BackColor ([System.Drawing.Color]::FromArgb(230, 236, 245)) -ForeColor ([System.Drawing.Color]::FromArgb(45, 57, 72))
$selectAllButton = New-FlatButton -Text 'Select All' -Width 100 -BackColor ([System.Drawing.Color]::FromArgb(230, 236, 245)) -ForeColor ([System.Drawing.Color]::FromArgb(45, 57, 72))
$clearSelectionButton = New-FlatButton -Text 'Clear' -Width 80 -BackColor ([System.Drawing.Color]::FromArgb(230, 236, 245)) -ForeColor ([System.Drawing.Color]::FromArgb(45, 57, 72))
$installButton = New-FlatButton -Text 'Install Selected' -Width 140 -BackColor ([System.Drawing.Color]::FromArgb(32, 154, 114)) -ForeColor ([System.Drawing.Color]::White)
$deviceManagerButton = New-FlatButton -Text 'Device Manager' -Width 130 -BackColor ([System.Drawing.Color]::FromArgb(230, 236, 245)) -ForeColor ([System.Drawing.Color]::FromArgb(45, 57, 72))

$availableToolbar.Controls.Add($scanButton)
$availableToolbar.Controls.Add($officialDriversButton)
$availableToolbar.Controls.Add($selectAllButton)
$availableToolbar.Controls.Add($clearSelectionButton)
$availableToolbar.Controls.Add($installButton)
$availableToolbar.Controls.Add($deviceManagerButton)

$availableHint = New-Object System.Windows.Forms.Label
$availableHint.Dock = [System.Windows.Forms.DockStyle]::Top
$availableHint.Height = 26
$availableHint.Text = 'DriverBuddy only installs signed driver updates offered for this PC through Windows Update.'
$availableHint.ForeColor = [System.Drawing.Color]::FromArgb(82, 94, 112)
$availableHint.Padding = New-Object System.Windows.Forms.Padding(2, 0, 0, 6)

$availableGrid = New-Grid
$availableGrid.ReadOnly = $false
$availableGrid.EditMode = [System.Windows.Forms.DataGridViewEditMode]::EditOnEnter

$installColumn = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
$installColumn.Name = 'Install'
$installColumn.HeaderText = ''
$installColumn.Width = 48
$installColumn.ReadOnly = $false

$deviceColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$deviceColumn.Name = 'Device'
$deviceColumn.HeaderText = 'Device'
$deviceColumn.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$deviceColumn.FillWeight = 24
$deviceColumn.ReadOnly = $true

$providerColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$providerColumn.Name = 'Provider'
$providerColumn.HeaderText = 'Provider'
$providerColumn.Width = 160
$providerColumn.ReadOnly = $true

$versionColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$versionColumn.Name = 'Version'
$versionColumn.HeaderText = 'Version'
$versionColumn.Width = 130
$versionColumn.ReadOnly = $true

$sizeColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$sizeColumn.Name = 'Size'
$sizeColumn.HeaderText = 'Size'
$sizeColumn.Width = 90
$sizeColumn.ReadOnly = $true

$rebootColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$rebootColumn.Name = 'Reboot'
$rebootColumn.HeaderText = 'Restart'
$rebootColumn.Width = 130
$rebootColumn.ReadOnly = $true

$titleColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$titleColumn.Name = 'Title'
$titleColumn.HeaderText = 'Update title'
$titleColumn.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$titleColumn.FillWeight = 38
$titleColumn.ReadOnly = $true

$identityColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$identityColumn.Name = 'Identity'
$identityColumn.HeaderText = 'Identity'
$identityColumn.Visible = $false
$identityColumn.ReadOnly = $true

Add-GridColumns -Grid $availableGrid -Columns @($installColumn, $deviceColumn, $providerColumn, $versionColumn, $sizeColumn, $rebootColumn, $titleColumn, $identityColumn)

$availableTab.Controls.Add($availableGrid)
$availableTab.Controls.Add($availableHint)
$availableTab.Controls.Add($availableToolbar)

$installedToolbar = New-Object System.Windows.Forms.FlowLayoutPanel
$installedToolbar.Dock = [System.Windows.Forms.DockStyle]::Top
$installedToolbar.Height = 44

$refreshInventoryButton = New-FlatButton -Text 'Refresh Inventory' -Width 140 -BackColor ([System.Drawing.Color]::FromArgb(45, 116, 220)) -ForeColor ([System.Drawing.Color]::White)
$installedToolbar.Controls.Add($refreshInventoryButton)

$installedHint = New-Object System.Windows.Forms.Label
$installedHint.Dock = [System.Windows.Forms.DockStyle]::Top
$installedHint.Height = 26
$installedHint.Text = 'Inventory comes from the local Plug and Play driver store on this PC.'
$installedHint.ForeColor = [System.Drawing.Color]::FromArgb(82, 94, 112)
$installedHint.Padding = New-Object System.Windows.Forms.Padding(2, 0, 0, 6)

$installedGrid = New-Grid

$installedDeviceColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$installedDeviceColumn.Name = 'DeviceName'
$installedDeviceColumn.HeaderText = 'Device'
$installedDeviceColumn.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$installedDeviceColumn.FillWeight = 28

$installedProviderColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$installedProviderColumn.Name = 'Provider'
$installedProviderColumn.HeaderText = 'Provider'
$installedProviderColumn.Width = 180

$installedVersionColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$installedVersionColumn.Name = 'Version'
$installedVersionColumn.HeaderText = 'Version'
$installedVersionColumn.Width = 150

$installedDateColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$installedDateColumn.Name = 'DriverDate'
$installedDateColumn.HeaderText = 'Date'
$installedDateColumn.Width = 110

$installedInfColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$installedInfColumn.Name = 'InfName'
$installedInfColumn.HeaderText = 'INF'
$installedInfColumn.Width = 140

$installedSignedColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$installedSignedColumn.Name = 'Signed'
$installedSignedColumn.HeaderText = 'Signed'
$installedSignedColumn.Width = 90

Add-GridColumns -Grid $installedGrid -Columns @($installedDeviceColumn, $installedProviderColumn, $installedVersionColumn, $installedDateColumn, $installedInfColumn, $installedSignedColumn)

$installedTab.Controls.Add($installedGrid)
$installedTab.Controls.Add($installedHint)
$installedTab.Controls.Add($installedToolbar)

$problemHint = New-Object System.Windows.Forms.Label
$problemHint.Dock = [System.Windows.Forms.DockStyle]::Top
$problemHint.Height = 40
$problemHint.Text = 'These devices are reporting a non-zero Plug and Play error code. That often means a missing, broken, or blocked driver.'
$problemHint.ForeColor = [System.Drawing.Color]::FromArgb(82, 94, 112)
$problemHint.Padding = New-Object System.Windows.Forms.Padding(2, 0, 0, 8)

$problemToolbar = New-Object System.Windows.Forms.FlowLayoutPanel
$problemToolbar.Dock = [System.Windows.Forms.DockStyle]::Top
$problemToolbar.Height = 44

$autoFixProblemsButton = New-FlatButton -Text 'Auto Fix Problems' -Width 150 -BackColor ([System.Drawing.Color]::FromArgb(214, 92, 92)) -ForeColor ([System.Drawing.Color]::White)
$problemOfficialSourcesButton = New-FlatButton -Text 'Official Sources' -Width 130 -BackColor ([System.Drawing.Color]::FromArgb(230, 236, 245)) -ForeColor ([System.Drawing.Color]::FromArgb(45, 57, 72))

$problemToolbar.Controls.Add($autoFixProblemsButton)
$problemToolbar.Controls.Add($problemOfficialSourcesButton)

$problemGrid = New-Grid

$problemNameColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$problemNameColumn.Name = 'Name'
$problemNameColumn.HeaderText = 'Device'
$problemNameColumn.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$problemNameColumn.FillWeight = 24

$problemMakerColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$problemMakerColumn.Name = 'Maker'
$problemMakerColumn.HeaderText = 'Manufacturer'
$problemMakerColumn.Width = 170

$problemStatusColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$problemStatusColumn.Name = 'Status'
$problemStatusColumn.HeaderText = 'Status'
$problemStatusColumn.Width = 120

$problemErrorColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$problemErrorColumn.Name = 'ErrorCode'
$problemErrorColumn.HeaderText = 'Error code'
$problemErrorColumn.Width = 95

$problemDeviceIdColumn = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$problemDeviceIdColumn.Name = 'DeviceId'
$problemDeviceIdColumn.HeaderText = 'PnP device ID'
$problemDeviceIdColumn.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$problemDeviceIdColumn.FillWeight = 36

Add-GridColumns -Grid $problemGrid -Columns @($problemNameColumn, $problemMakerColumn, $problemStatusColumn, $problemErrorColumn, $problemDeviceIdColumn)

$problemTab.Controls.Add($problemGrid)
$problemTab.Controls.Add($problemHint)
$problemTab.Controls.Add($problemToolbar)

[void]$tabControl.TabPages.Add($overviewTab)
[void]$tabControl.TabPages.Add($availableTab)
[void]$tabControl.TabPages.Add($installedTab)
[void]$tabControl.TabPages.Add($problemTab)

$bottomPanel = New-Object System.Windows.Forms.Panel
$bottomPanel.Dock = [System.Windows.Forms.DockStyle]::Bottom
$bottomPanel.Height = 182
$bottomPanel.Padding = New-Object System.Windows.Forms.Padding(24, 12, 24, 20)
$bottomPanel.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)

$activityLabel = New-Object System.Windows.Forms.Label
$activityLabel.Text = 'Activity'
$activityLabel.Dock = [System.Windows.Forms.DockStyle]::Top
$activityLabel.Height = 22
$activityLabel.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 10.0, [System.Drawing.FontStyle]::Regular)
$activityLabel.ForeColor = [System.Drawing.Color]::FromArgb(38, 50, 66)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = 'Ready.'
$statusLabel.Dock = [System.Windows.Forms.DockStyle]::Top
$statusLabel.Height = 22
$statusLabel.ForeColor = [System.Drawing.Color]::FromArgb(82, 94, 112)
$statusLabel.Padding = New-Object System.Windows.Forms.Padding(0, 2, 0, 6)

$logTextBox = New-Object System.Windows.Forms.TextBox
$logTextBox.Dock = [System.Windows.Forms.DockStyle]::Fill
$logTextBox.Multiline = $true
$logTextBox.ReadOnly = $true
$logTextBox.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
$logTextBox.BackColor = [System.Drawing.Color]::White
$logTextBox.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$logTextBox.Font = New-Object System.Drawing.Font('Consolas', 9.0, [System.Drawing.FontStyle]::Regular)

$bottomPanel.Controls.Add($logTextBox)
$bottomPanel.Controls.Add($statusLabel)
$bottomPanel.Controls.Add($activityLabel)

$form.Controls.Add($tabControl)
$form.Controls.Add($bottomPanel)
$form.Controls.Add($summaryPanel)
$form.Controls.Add($headerPanel)

$availableGrid.Add_CurrentCellDirtyStateChanged({
    if ($availableGrid.IsCurrentCellDirty) {
        $availableGrid.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit)
    }
})

$availableGrid.Add_CellValueChanged({
    Update-InstallButtonState
})

$scanButton.Add_Click({
    Start-DriverScan
})

$officialDriversButton.Add_Click({
    try {
        Start-OfficialDriverSources -Trigger 'available driver updates'
    }
    catch {
        Add-LogLine ('Official source launch failed: {0}' -f $_.Exception.Message)
        Set-StatusText 'Official source launch failed.'
        [System.Windows.Forms.MessageBox]::Show(
            ('DriverBuddy could not launch the official driver sources.{0}{0}{1}' -f [Environment]::NewLine, $_.Exception.Message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
})

$adminModeButton.Add_Click({
    [void](Request-AdminMode)
})

$refreshSpecsButton.Add_Click({
    Refresh-SystemDisplay
})

$selectAllButton.Add_Click({
    foreach ($row in $availableGrid.Rows) {
        $row.Cells['Install'].Value = $true
    }

    Update-InstallButtonState
})

$clearSelectionButton.Add_Click({
    foreach ($row in $availableGrid.Rows) {
        $row.Cells['Install'].Value = $false
    }

    Update-InstallButtonState
})

$installButton.Add_Click({
    Start-SelectedInstall
})

$refreshInventoryButton.Add_Click({
    Refresh-InventoryDisplay
})

$autoFixProblemsButton.Add_Click({
    try {
        Start-AutoFixProblemDevices
    }
    catch {
        Add-LogLine ('Problem-device auto-fix failed to start: {0}' -f $_.Exception.Message)
        Set-StatusText 'Problem-device auto-fix failed to start.'
        [System.Windows.Forms.MessageBox]::Show(
            ('DriverBuddy could not start the problem-device repair flow.{0}{0}{1}' -f [Environment]::NewLine, $_.Exception.Message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
})

$problemOfficialSourcesButton.Add_Click({
    try {
        Start-OfficialDriverSources -Trigger 'problem devices'
    }
    catch {
        Add-LogLine ('Official problem-device source launch failed: {0}' -f $_.Exception.Message)
        Set-StatusText 'Official source launch failed.'
        [System.Windows.Forms.MessageBox]::Show(
            ('DriverBuddy could not launch the official sources for the problem devices.{0}{0}{1}' -f [Environment]::NewLine, $_.Exception.Message),
            'DriverBuddy',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
})

$deviceManagerButton.Add_Click({
    Start-Process -FilePath 'devmgmt.msc' | Out-Null
})

$jobTimer = New-Object System.Windows.Forms.Timer
$jobTimer.Interval = 1200
$jobTimer.Add_Tick({
    try {
        if ($script:CurrentScanJob -and $script:CurrentScanJob.State -in @('Completed', 'Failed', 'Stopped')) {
            Complete-DriverScan
        }

        if ($script:CurrentInstallJob -and $script:CurrentInstallJob.State -in @('Completed', 'Failed', 'Stopped')) {
            Complete-DriverInstall
        }

        if ($script:CurrentProblemFixJob -and $script:CurrentProblemFixJob.State -in @('Completed', 'Failed', 'Stopped')) {
            Complete-ProblemFix
        }
    }
    catch {
        Add-LogLine ('Background job poller hit an unexpected error: {0}' -f $_.Exception.Message)
        Set-StatusText 'DriverBuddy caught a background error and prevented a popup loop.'
    }
})
$jobTimer.Start()

$form.Add_Shown({
    Add-LogLine 'DriverBuddy started.'
    Refresh-SystemDisplay
    Refresh-InventoryDisplay
    Start-DriverScan
})

$form.Add_FormClosing({
    $jobTimer.Stop()

    if ($script:CurrentScanJob) {
        Remove-Job -Job $script:CurrentScanJob -Force -ErrorAction SilentlyContinue
    }

    if ($script:CurrentInstallJob) {
        Remove-Job -Job $script:CurrentInstallJob -Force -ErrorAction SilentlyContinue
    }

    if ($script:CurrentProblemFixJob) {
        Remove-Job -Job $script:CurrentProblemFixJob -Force -ErrorAction SilentlyContinue
    }
})

Update-InstallButtonState
[void]$form.ShowDialog()
