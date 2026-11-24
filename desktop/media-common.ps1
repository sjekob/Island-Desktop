# Shared setup: talk to Windows' media controls (the same info the volume flyout shows).
Add-Type -AssemblyName System.Runtime.WindowsRuntime

$script:asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await($operation, [Type]$resultType) {
    $task = $script:asTask.MakeGenericMethod($resultType).Invoke($null, @($operation))
    $null = $task.Wait(-1)
    $task.Result
}

$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]

$script:SessionManagerType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]
$script:PropsType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties]

function Get-MediaManager {
    Await ($script:SessionManagerType::RequestAsync()) $script:SessionManagerType
}
