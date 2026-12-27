# Installs or updates PlayPoint on this Windows computer. In PowerShell:
#   live:    irm https://raw.githubusercontent.com/niketshah09/playpoint-releases/main/update.ps1 | iex
#   staging: irm https://raw.githubusercontent.com/niketshah09/playpoint-releases/main/update-staging.ps1 | iex
# Live versions are normal releases here; staging versions are pre-releases.
# A certain version: put $PlayPointVersion = '0.1.6'; before the command.
# Bills, settings and the terminal's registration stay as they are.
& {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue' # the progress bar makes downloads many times slower
  $repo = 'niketshah09/playpoint-releases'
  $staging = $PlayPointChannel -eq 'staging'
  $version = $PlayPointVersion
  Remove-Variable PlayPointVersion -Scope 1 -ErrorAction SilentlyContinue # only for this run
  $stagingHost = 'server-staging-f83d.up.railway.app'

  function Get-PlayPoint {
    $places = @()
    foreach ($root in 'HKCU:', 'HKLM:') {
      $places += Get-ItemProperty "$root\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like 'PlayPoint*' -and $_.DisplayIcon } | ForEach-Object { ($_.DisplayIcon -replace ',\d+$', '').Trim('"') }
    }
    $places += "$env:LOCALAPPDATA\Programs\PlayPoint\PlayPoint.exe"
    $places | Where-Object { $_ -like '*PlayPoint.exe' -and (Test-Path $_) } | Select-Object -First 1
  }

  # A counter keeps its bills when updated, so never switch it between live and staging.
  $installed = Get-PlayPoint
  if ($installed) {
    $config = Join-Path (Split-Path $installed) 'resources\.env'
    $isStaging = (Test-Path $config) -and ((Get-Content $config -Raw) -like "*$stagingHost*")
    if ($isStaging -ne $staging) {
      throw "This computer has the $(if ($isStaging) { 'staging' } else { 'live' }) PlayPoint. Use the $(if ($isStaging) { 'staging' } else { 'live' }) command. Nothing was changed."
    }
  }

  Write-Host "Looking for $(if ($version) { $version } else { 'the latest' }) $(if ($staging) { 'staging' } else { 'live' }) version..."
  $all = Invoke-RestMethod "https://api.github.com/repos/$repo/releases?per_page=50" -Headers @{ 'User-Agent' = 'updater' }
  $release = $all | Where-Object { $_.prerelease -eq $staging -and -not $_.draft -and (-not $version -or $_.tag_name -eq "v$version") } | Sort-Object { [datetime]$_.published_at } -Descending | Select-Object -First 1
  if (-not $release) { throw "No $(if ($staging) { 'staging' } else { 'live' }) version $version has been published. Nothing was changed." }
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
