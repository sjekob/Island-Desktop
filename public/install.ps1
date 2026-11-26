# Island for Windows: one-command installer.
# Paste this into PowerShell:
#   irm https://sjekob-island.vercel.app/install.ps1 | iex
#
# It downloads Island-Windows.zip from the same site, unpacks it to a temp folder,
# runs its installer (no admin needed) and cleans up. Island installs to %LOCALAPPDATA%\Programs\Island.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $base = if ($env:ISLAND_URL) { $env:ISLAND_URL.TrimEnd('/') } else { 'https://sjekob-island.vercel.app' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $work = Join-Path $env:TEMP ('island-install-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Force $work
    try {
        Write-Host ''
        Write-Host '  Downloading Island...' -ForegroundColor Gray
        $zip = Join-Path $work 'Island-Windows.zip'
        Invoke-WebRequest -UseBasicParsing "$base/downloads/Island-Windows.zip" -OutFile $zip
        Expand-Archive -Path $zip -DestinationPath $work -Force

        $installer = Join-Path $work 'Island\install.ps1'
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $installer)
        if ($env:ISLAND_STARTUP) { $arguments += @('-Startup', $env:ISLAND_STARTUP) }
        & powershell.exe @arguments
    }
    catch {
        Write-Host "  Couldn't install Island: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "  You can download the zip instead: $base/downloads/Island-Windows.zip" -ForegroundColor Yellow
    }
    finally {
        Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
    }
}
