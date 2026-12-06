name: Build StreamWelder MP4 Test Package

on:
  workflow_dispatch:

permissions:
  contents: read

jobs:
  build:
    runs-on: windows-latest
    steps:
      - name: Checkout selected branch
        uses: actions/checkout@v5

      - name: Validate PowerShell source
        shell: pwsh
        run: |
          $path = "StreamWelder.ps1"
          $bytes = [System.IO.File]::ReadAllBytes($path)
          if ($bytes.Length -lt 3 -or $bytes[0] -ne 0xEF -or $bytes[1] -ne 0xBB -or $bytes[2] -ne 0xBF) {
            throw "StreamWelder.ps1 is missing its UTF-8 BOM."
          }
          $tokens = $null
          $errors = $null
          [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $path), [ref]$tokens, [ref]$errors) | Out-Null
          if ($errors.Count -gt 0) {
            $errors | ForEach-Object { Write-Error $_.ToString() }
            throw "PowerShell parser found syntax errors."
          }
          Write-Host "PowerShell syntax OK; UTF-8 BOM preserved."

      - name: Install PS2EXE
        shell: pwsh
        run: |
          Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
          Install-Module ps2exe -Scope CurrentUser -Force

      - name: Build test packages
        shell: pwsh
        run: |
          $version = "1.0.0-mp4-test"
          New-Item -ItemType Directory -Path "dist" -Force | Out-Null
          Invoke-PS2EXE -inputFile "StreamWelder.ps1" -outputFile "dist/StreamWelder.exe" -noConsole -title "StreamWelder 1.1.0" -iconFile "StreamWelder.ico" -version "1.1.0.0" -requireAdmin $false

          $common = @(
            "StreamWelder_Watcher.user.js",
            "StreamWelder_Launch.bat",
            "StreamWelder_logo.png",
            "StreamWelder.png",
            "StreamWelder.ico",
            "OLVASSEL.txt",
            "README.md",
            "LICENSE",
            "CHANGELOG.md"
          )
          $exeDir = "dist/StreamWelder-MP4-Test-Windows-x64"
          $psDir = "dist/StreamWelder-MP4-Test-PowerShell"
          New-Item -ItemType Directory -Path $exeDir,$psDir -Force | Out-Null
          Copy-Item "dist/StreamWelder.exe" $exeDir
          Copy-Item "StreamWelder.ps1" $psDir
          foreach ($file in $common) {
            if (Test-Path $file) {
              Copy-Item $file $exeDir
              Copy-Item $file $psDir
            }
          }
          Compress-Archive -Path "$exeDir/*" -DestinationPath "dist/StreamWelder-MP4-Test-Windows-x64.zip" -Force
          Compress-Archive -Path "$psDir/*" -DestinationPath "dist/StreamWelder-MP4-Test-PowerShell.zip" -Force

      - name: Upload test packages
        uses: actions/upload-artifact@v6
        with:
          name: StreamWelder-MP4-Test-${{ github.run_number }}
          path: |
            dist/StreamWelder-MP4-Test-Windows-x64.zip
            dist/StreamWelder-MP4-Test-PowerShell.zip
          if-no-files-found: error
          retention-days: 30
