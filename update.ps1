# Updates PlayPoint on this Windows computer to the latest version. In PowerShell:
#   irm https://raw.githubusercontent.com/niketshah09/playpoint-releases/main/update.ps1 | iex
# Bills, settings and the terminal's registration stay as they are.
& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue' # the progress bar makes downloads many times slower
  $repo = 'niketshah09/playpoint-releases'

  function Get-PlayPoint {
    $places = @()
    foreach ($root in 'HKCU:', 'HKLM:') {
      $places += Get-ItemProperty "$root\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like 'PlayPoint*' -and $_.DisplayIcon } | ForEach-Object { ($_.DisplayIcon -replace ',\d+$', '').Trim('"') }
    }
    $places += "$env:LOCALAPPDATA\Programs\PlayPoint\PlayPoint.exe"
    $places | Where-Object { $_ -like '*PlayPoint.exe' -and (Test-Path $_) } | Select-Object -First 1
  }

  Write-Host 'Looking for the latest version...'
  $release = Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest" -Headers @{ 'User-Agent' = 'updater' }
  $asset = $release.assets | Where-Object { $_.name -like 'PlayPoint-Setup-*.exe' } | Select-Object -First 1
  $sums = $release.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' } | Select-Object -First 1
  if (-not $asset -or -not $sums) { throw 'The latest release has no Windows installer.' }

  $file = Join-Path $env:TEMP $asset.name
  $list = Join-Path $env:TEMP 'PlayPoint-SHA256SUMS.txt'
  Write-Host "Downloading $($asset.name) ($([math]::Round($asset.size / 1MB)) MB)..."
  Invoke-WebRequest $asset.browser_download_url -OutFile $file -UseBasicParsing
  Invoke-WebRequest $sums.browser_download_url -OutFile $list -UseBasicParsing
  $line = Get-Content $list | Where-Object { $_ -like "*$($asset.name)" } | Select-Object -First 1
  $hash = (Get-FileHash $file -Algorithm SHA256).Hash
  if (-not $line -or $hash -ne ($line -split '\s+')[0]) { Remove-Item $file; throw 'The download is damaged. Nothing was changed. Run this again.' }

  if (Get-Process PlayPoint -ErrorAction SilentlyContinue) {
    Write-Host 'Closing PlayPoint...'
    Get-Process PlayPoint -ErrorAction SilentlyContinue | ForEach-Object { [void]$_.CloseMainWindow() }
    for ($i = 0; $i -lt 15 -and (Get-Process PlayPoint -ErrorAction SilentlyContinue); $i++) { Start-Sleep 1 }
    Get-Process PlayPoint -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep 2
  }

  Write-Host 'Installing (about a minute)...'
  $setup = Start-Process $file -ArgumentList '/S' -Wait -PassThru
  if ($setup.ExitCode -ne 0) { throw "The installer stopped with code $($setup.ExitCode)." }
  Remove-Item $file, $list -ErrorAction SilentlyContinue

  $app = Get-PlayPoint
  if (-not $app) { throw 'Installed, but PlayPoint.exe was not found. Open PlayPoint from the Start menu.' }
  Start-Process $app
  Write-Host "Done. PlayPoint is now $((Get-Item $app).VersionInfo.ProductVersion)."
}
