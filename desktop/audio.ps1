# Volume mixer for the desktop island: the speakers plus every app that has an audio session.
# Talks to Windows Core Audio through COM interfaces declared in memory (nothing compiled to disk),
# so it runs under Smart App Control like the rest of the host.

Add-Type -AssemblyName System.Windows.Forms

function New-AudioInterop {
    $assembly = [AppDomain]::CurrentDomain.DefineDynamicAssembly(
        (New-Object Reflection.AssemblyName 'IslandAudio'), [Reflection.Emit.AssemblyBuilderAccess]::Run)
    $module = $assembly.DefineDynamicModule('IslandAudio')

    $int = [int]
    $outFloat = [single].MakeByRefType()
    $outInt = [int].MakeByRefType()
    $outUint = [uint32].MakeByRefType()
    $refGuid = [Guid].MakeByRefType()
    $outObject = [object].MakeByRefType()
    $outString = [string].MakeByRefType()

    # Each method: name, parameter types. Order is the COM vtable order; '-' marks a slot Island never calls.
    function New-ComInterface([string]$name, [string]$guid, [object[]]$methods) {
        $type = $module.DefineType("IslandAudio.$name", [Reflection.TypeAttributes]'Public, Interface, Abstract, Import')
        $type.SetCustomAttribute((New-Object Reflection.Emit.CustomAttributeBuilder(
                    [Runtime.InteropServices.GuidAttribute].GetConstructor([Type[]]@([string])), @($guid))))
        $type.SetCustomAttribute((New-Object Reflection.Emit.CustomAttributeBuilder(
                    [Runtime.InteropServices.InterfaceTypeAttribute].GetConstructor([Type[]]@([Runtime.InteropServices.ComInterfaceType])),
                    @([Runtime.InteropServices.ComInterfaceType]::InterfaceIsIUnknown))))
        $slot = 0
        foreach ($m in $methods) {
            $slot++
            $methodName = $m[0]
            if ($methodName -eq '-') { $methodName = "Unused$slot" }
            $params = [Type[]]@()
            if ($m.Count -gt 1) { $params = [Type[]]$m[1] }
            $method = $type.DefineMethod($methodName,
                [Reflection.MethodAttributes]'Public, Virtual, Abstract, HideBySig, NewSlot', $int, $params)
            $method.SetImplementationFlags([Reflection.MethodImplAttributes]::PreserveSig)
            for ($i = 0; $i -lt $params.Count; $i++) {
                $as = $null
                if ($params[$i] -eq $outObject) { $as = [Runtime.InteropServices.UnmanagedType]::IUnknown }
                if ($params[$i] -eq $outString) { $as = [Runtime.InteropServices.UnmanagedType]::LPWStr }
                if ($null -ne $as) {
                    $p = $method.DefineParameter($i + 1, [Reflection.ParameterAttributes]::Out, "p$i")
                    $p.SetCustomAttribute((New-Object Reflection.Emit.CustomAttributeBuilder(
                                [Runtime.InteropServices.MarshalAsAttribute].GetConstructor([Type[]]@([Runtime.InteropServices.UnmanagedType])),
                                @($as))))
                }
            }
        }
        $type.CreateType()
    }

    @{
        Enumerator = New-ComInterface 'IMMDeviceEnumerator' 'A95664D2-9614-4F35-A746-DE8DB63617E6' @(
            , @('-')
            , @('GetDefaultAudioEndpoint', @($int, $int, $outObject))
        )
        Device     = New-ComInterface 'IMMDevice' 'D666063F-1587-4E43-81F1-B948E807363F' @(
            , @('Activate', @($refGuid, $int, [IntPtr], $outObject))
            , @('-')
            , @('GetId', @(, $outString))
        )
        Endpoint   = New-ComInterface 'IAudioEndpointVolume' '5CDF2C82-841E-4546-9722-0CF74078229A' @(
            , @('-'); , @('-'); , @('-'); , @('-')
            , @('SetMasterVolumeLevelScalar', @([single], $refGuid))
            , @('-')
            , @('GetMasterVolumeLevelScalar', @(, $outFloat))
            , @('-'); , @('-'); , @('-'); , @('-')
            , @('SetMute', @($int, $refGuid))
            , @('GetMute', @(, $outInt))
        )
        Manager    = New-ComInterface 'IAudioSessionManager2' '77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F' @(
            , @('-'); , @('-')
            , @('GetSessionEnumerator', @(, $outObject))
        )
        Sessions   = New-ComInterface 'IAudioSessionEnumerator' 'E2F5BB11-0570-40CA-ACDD-3AA01277DEE8' @(
            , @('GetCount', @(, $outInt))
            , @('GetSession', @($int, $outObject))
        )
        Control    = New-ComInterface 'IAudioSessionControl2' 'BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D' @(
            , @('GetState', @(, $outInt))
            , @('-'); , @('-'); , @('-'); , @('-'); , @('-'); , @('-'); , @('-'); , @('-'); , @('-'); , @('-')
            , @('GetProcessId', @(, $outUint))
            , @('IsSystemSoundsSession')
        )
        Simple     = New-ComInterface 'ISimpleAudioVolume' '87CE5498-68D6-44E5-9215-6DA47EF883D8' @(
            , @('SetMasterVolume', @([single], $refGuid))
            , @('GetMasterVolume', @(, $outFloat))
            , @('SetMute', @($int, $refGuid))
            , @('GetMute', @(, $outInt))
        )
    }
}

$script:audio = New-AudioInterop
$script:audioNames = @{}

# Calls a COM method and returns the values Windows wrote into the parameters. Throws when Windows reports an error.
function Invoke-Com($interface, $object, [string]$method, [object[]]$arguments = @()) {
    $hr = $script:audio[$interface].GetMethod($method).Invoke($object, $arguments)
    if ($hr -lt 0) { throw ('{0}.{1} failed: 0x{2:X8}' -f $interface, $method, $hr) }
    , $arguments
}

function Get-OutputDevice {
    $enumerator = [Activator]::CreateInstance([Type]::GetTypeFromCLSID([Guid]'BCDE0395-E52F-467C-8E3D-C4579291692E'))
    # 0 = playback, 1 = multimedia
    (Invoke-Com 'Enumerator' $enumerator 'GetDefaultAudioEndpoint' @(0, 1, $null))[2]
}

function Open-DeviceInterface($device, [Guid]$iid) {
    (Invoke-Com 'Device' $device 'Activate' @($iid, 23, [IntPtr]::Zero, $null))[3]
}

function Get-Endpoint($device) { Open-DeviceInterface $device ([Guid]'5CDF2C82-841E-4546-9722-0CF74078229A') }

function Get-DeviceName($device) {
    try {
        $id = (Invoke-Com 'Device' $device 'GetId' @($null))[0]
        $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{0}\Properties' -f ($id -replace '^.*\.', '')
        $props = Get-ItemProperty $key
        $kind = $props.'{a45c254e-df1c-4efd-8020-67d146a850e0},2'
        $maker = $props.'{b3f8fa53-0004-438e-9003-51a46e139bfc},6'
        if ($kind -and $maker) { return "$kind ($maker)" }
        if ($kind) { return "$kind" }
    }
    catch { }
    'Speakers'
}

function Get-ProcessLabel([uint32]$processId) {
    if ($script:audioNames.ContainsKey($processId)) { return $script:audioNames[$processId] }
    $name = $null
    try {
        $process = [System.Diagnostics.Process]::GetProcessById([int]$processId)
        try { $name = $process.MainModule.FileVersionInfo.FileDescription } catch { }
        if (-not $name) { $name = $process.ProcessName }
    }
    catch { $name = "App $processId" }
    if ($script:audioNames.Count -gt 200) { $script:audioNames.Clear() }
    $script:audioNames[$processId] = $name
    $name
}

# One entry per app, each holding every audio session that app has open.
function Get-AppSessions($device) {
    $manager = Open-DeviceInterface $device ([Guid]'77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F')
    $list = (Invoke-Com 'Manager' $manager 'GetSessionEnumerator' @($null))[0]
    $count = (Invoke-Com 'Sessions' $list 'GetCount' @(0))[0]
    $apps = [ordered]@{}
    for ($i = 0; $i -lt $count; $i++) {
        try {
            $session = (Invoke-Com 'Sessions' $list 'GetSession' @($i, $null))[1]
            $state = (Invoke-Com 'Control' $session 'GetState' @(0))[0]
            if ($state -eq 2) { continue } # expired
            $isSystem = $script:audio.Control.GetMethod('IsSystemSoundsSession').Invoke($session, @()) -eq 0
            if ($isSystem) { $name = 'System sounds' }
            else {
                $processId = [uint32]0
                # Some apps answer with a "no single process" success code; the id is still filled in.
                $processId = (Invoke-Com 'Control' $session 'GetProcessId' @($processId))[0]
                $name = Get-ProcessLabel $processId
            }
            if (-not $apps.Contains($name)) {
                $apps[$name] = @{ name = $name; system = $isSystem; active = $false; sessions = New-Object System.Collections.ArrayList }
            }
            if ($state -eq 1) { $apps[$name].active = $true }
            $null = $apps[$name].sessions.Add($session)
        }
        catch { }
    }
    $apps
}

# The whole mixer as one object, ready to turn into JSON. Volumes are 0-100.
function Get-AudioState {
    $device = Get-OutputDevice
    $endpoint = Get-Endpoint $device
    $level = (Invoke-Com 'Endpoint' $endpoint 'GetMasterVolumeLevelScalar' @([single]0))[0]
    $mute = (Invoke-Com 'Endpoint' $endpoint 'GetMute' @(0))[0]
    $rows = New-Object System.Collections.ArrayList
    foreach ($app in (Get-AppSessions $device).Values) {
        try {
            $first = $app.sessions[0]
            $v = (Invoke-Com 'Simple' $first 'GetMasterVolume' @([single]0))[0]
            $m = (Invoke-Com 'Simple' $first 'GetMute' @(0))[0]
            $null = $rows.Add([ordered]@{
                    id     = $app.name
                    name   = $app.name
                    system = $app.system
                    active = $app.active
                    volume = [int][Math]::Round($v * 100)
                    muted  = [bool]$m
                })
        }
        catch { }
    }
    [ordered]@{
        device = Get-DeviceName $device
        master = [ordered]@{ volume = [int][Math]::Round($level * 100); muted = [bool]$mute }
        apps   = @($rows)
    }
}

# id '' means the speakers; otherwise an app name from Get-AudioState. cmd is 'volume' (0-100) or 'mute' (0/1).
function Set-AudioValue([string]$id, [string]$cmd, [double]$value) {
    $context = [Guid]::Empty
    $level = [single]([Math]::Min(100, [Math]::Max(0, $value)) / 100)
    $mute = [int]($value -ne 0)
    $device = Get-OutputDevice
    if (-not $id) {
        $endpoint = Get-Endpoint $device
        if ($cmd -eq 'volume') { $null = Invoke-Com 'Endpoint' $endpoint 'SetMasterVolumeLevelScalar' @($level, $context) }
        elseif ($cmd -eq 'mute') { $null = Invoke-Com 'Endpoint' $endpoint 'SetMute' @($mute, $context) }
        return
    }
    $app = (Get-AppSessions $device)[[object]$id]
    if (-not $app) { return }
    foreach ($session in $app.sessions) {
        if ($cmd -eq 'volume') { $null = Invoke-Com 'Simple' $session 'SetMasterVolume' @($level, $context) }
        elseif ($cmd -eq 'mute') { $null = Invoke-Com 'Simple' $session 'SetMute' @($mute, $context) }
    }
}
