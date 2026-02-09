param(
    [string]$TaskName = "llogin",
    [switch]$CreateShortcut,
    [switch]$InstallOnly
)

if (-not (Get-Command "pwsh" -ErrorAction SilentlyContinue)) {
    Write-Error "PowerShell 6+ (pwsh) is required but not found in your PATH."
    Write-Error "Please install PowerShell Core from https://github.com/PowerShell/PowerShell"
    exit 1
}

$IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")

# Relaunch in pwsh if:
# 1. We are running in legacy PowerShell (Major < 6)
# 2. OR we need Admin privileges and don't have them
if (($PSVersionTable.PSVersion.Major -lt 6) -or (-not $InstallOnly -and -not $IsAdmin)) {
    
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        Write-Host "Switching to PowerShell Core..."
    }
    if (-not $InstallOnly -and -not $IsAdmin) {
        Write-Host "Requesting elevation..."
    }
    
    try {
        $ArgumentList = @()
        if ($CreateShortcut) { $ArgumentList += "-CreateShortcut" }
        if ($InstallOnly) { $ArgumentList += "-InstallOnly" }
        
        $Arguments = "-ExecutionPolicy Bypass -File `"$PSCommandPath`" " + ($ArgumentList -join " ")
        
        # If we need Admin OR if we are already Admin (to maintain it in the new process), use RunAs
        if ((-not $InstallOnly -and -not $IsAdmin) -or $IsAdmin) {
             Start-Process -FilePath "pwsh.exe" -ArgumentList $Arguments -Verb RunAs -Wait
        } else {
             # Just switch to pwsh (inherit non-admin token)
             Start-Process -FilePath "pwsh.exe" -ArgumentList $Arguments -Wait
        }
        exit 0
    } catch {
        Write-Host "Failed to launch PowerShell Core: $($_.Exception.Message)" -ForegroundColor Red
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            Write-Host "Please ensure 'pwsh' is accessible from your command line."
        }
        pause
        exit 1
    }
}

Write-Host "llogin Installer"
Write-Host "==============================================="
Write-Host ""

$SourceFile = Join-Path $PSScriptRoot "llogin.ps1"
$InstallDir = Join-Path $env:LOCALAPPDATA "Programs\llogin"
$TargetFile = Join-Path $InstallDir "llogin.ps1"
$TargetCmdFile = Join-Path $InstallDir "llogin.cmd"

if (-not (Test-Path $InstallDir)) {
    Write-Host "Creating installation directory: $InstallDir"
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}

if (-not (Test-Path $SourceFile)) {
    Write-Host "Error: Source file 'llogin.ps1' not found in the current directory." -ForegroundColor Red
    Write-Host "Please run this script from the directory containing llogin.ps1" -ForegroundColor Red
    exit 1
}

try {
    Write-Host "Installing llogin.ps1 to $InstallDir..."
    if (Test-Path $TargetFile) {
        Write-Host "File llogin.ps1 already exists in $InstallDir. Overwriting..."
    }
    Copy-Item -Path $SourceFile -Destination $TargetFile -Force
    Write-Host "llogin.ps1 installed"
} catch {
    Write-Host "Error copying llogin.ps1: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

try {
    Write-Host "Creating llogin.cmd batch file..."
    if (Test-Path $TargetCmdFile) {
        Write-Host "File llogin.cmd already exists in $InstallDir. Overwriting..."
    }
    $CmdContent = @"
@echo off
pwsh.exe -ExecutionPolicy Bypass -NoProfile -File "$TargetFile" %*
"@
    $CmdContent | Out-File -FilePath $TargetCmdFile -Encoding ASCII
    Write-Host "llogin.cmd created"
} catch {
    Write-Host "Error creating llogin.cmd: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

try {
    $UserPath = [Environment]::GetEnvironmentVariable("PATH", "User")
    if ($UserPath -notlike "*$InstallDir*") {
        Write-Host "Adding installation directory to PATH..."
        $NewUserPath = if ($UserPath) { "$UserPath;$InstallDir" } else { $InstallDir }
        [Environment]::SetEnvironmentVariable("PATH", $NewUserPath, "User")
        Write-Host "Installation directory added to PATH"
        Write-Host "Note: You may need to restart your terminal for PATH changes to take effect"
    } else {
        Write-Host "Installation directory already in PATH"
    }
} catch {
    Write-Host "Warning: Could not update PATH environment variable: $($_.Exception.Message)"
}

try {
    $ProfilePath = $PROFILE.CurrentUserAllHosts
    $ProfileDir = Split-Path $ProfilePath -Parent
    
    if (-not (Test-Path $ProfileDir)) {
        New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
    }
    
    $AliasCommand = "Set-Alias -Name llogin -Value `"$TargetFile`""
    
    if (Test-Path $ProfilePath) {
        $ProfileContent = Get-Content $ProfilePath -Raw
        if ($ProfileContent -notmatch "Set-Alias.*llogin") {
            Write-Host "Adding PowerShell alias to profile..."
            Add-Content -Path $ProfilePath -Value "`n# LLogin alias"
            Add-Content -Path $ProfilePath -Value $AliasCommand
            Write-Host "PowerShell alias added"
        } else {
            Write-Host "PowerShell alias already exists in profile"
        }
    } else {
        Write-Host "Creating PowerShell profile with alias..."
        "# PowerShell Profile`n# LLogin alias`n$AliasCommand" | Out-File -FilePath $ProfilePath -Encoding UTF8
        Write-Host "PowerShell profile created with alias"
    }
} catch {
    Write-Host "Warning: Could not set up PowerShell alias: $($_.Exception.Message)"
}

if ($CreateShortcut) {
    try {
        $DesktopPath = [Environment]::GetFolderPath("Desktop")
        $ShortcutPath = Join-Path $DesktopPath "llogin.lnk"
        
        $WshShell = New-Object -ComObject WScript.Shell
        $Shortcut = $WshShell.CreateShortcut($ShortcutPath)
        $Shortcut.TargetPath = "pwsh.exe"
        $Shortcut.Arguments = "-ExecutionPolicy Bypass -File `"$TargetFile`""
        $Shortcut.WorkingDirectory = $InstallDir
        $Shortcut.Description = "LPU Auto Wireless Login"
        $Shortcut.Save()
        
        Write-Host "Desktop shortcut created: $ShortcutPath"
    } catch {
        Write-Host "Warning: Could not create desktop shortcut: $($_.Exception.Message)"
    }
}

if ($InstallOnly) {
    Write-Host ""
    Write-Host "Installation completed!"
    Write-Host ""
    Write-Host "Manual Usage:"
    Write-Host "============"
    Write-Host "1. Edit credentials in: $TargetFile"
    Write-Host "2. Run manually: llogin username password"
    Write-Host ""
    Write-Host "To set up automatic login later, run this script again without -InstallOnly"
    exit 0
}

Write-Host ""

if (-not $IsAdmin) {
    Write-Host "Error: Administrator privileges required for task scheduler setup." -ForegroundColor Red
    Write-Host "The login script has been installed, but automatic scheduling was skipped."
    exit 1
}

$ExistingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($ExistingTask) {
    try {
        Write-Host "Removing existing task $TaskName..."
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    } catch {
        Write-Host "Warning: Could not remove existing task: $($_.Exception.Message)"
    }
}

$TaskXML = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Date>$(Get-Date -Format "yyyy-MM-ddTHH:mm:ss.ffffff")</Date>
    <Author>$($env:COMPUTERNAME)\$($env:USERNAME)</Author>
    <URI>\$TaskName</URI>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="Microsoft-Windows-NCSI/Operational"&gt;&lt;Select Path="Microsoft-Windows-NCSI/Operational"&gt;*[System[Provider[@Name='Microsoft-Windows-NCSI'] and EventID=4038]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$($env:COMPUTERNAME)\$($env:USERNAME)</UserId>
      <LogonType>S4U</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>StopExisting</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>true</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>true</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <DisallowStartOnRemoteAppSession>false</DisallowStartOnRemoteAppSession>
    <UseUnifiedSchedulingEngine>true</UseUnifiedSchedulingEngine>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT72H</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>pwsh</Command>
      <Arguments>-ExecutionPolicy Bypass -NoProfile -File "$TargetFile"</Arguments>
    </Exec>
  </Actions>
</Task>
"@

Write-Host "Creating scheduled task $TaskName..."

try {
    $TempXMLPath = Join-Path $env:TEMP "LPU-Task-$([System.Guid]::NewGuid().ToString()).xml"
    $TaskXML | Out-File -FilePath $TempXMLPath -Encoding Unicode
    
    schtasks /create /tn "$TaskName" /xml "$TempXMLPath" /f
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Scheduled task created successfully!"
        
        Remove-Item $TempXMLPath -Force -ErrorAction SilentlyContinue
        
    } else {
        throw "schtasks command failed with exit code $LASTEXITCODE"
    }
    
} catch {
    Write-Host "Error creating scheduled task: $($_.Exception.Message)" -ForegroundColor Red
    
    if (Test-Path $TempXMLPath) {
        Remove-Item $TempXMLPath -Force -ErrorAction SilentlyContinue
    }
    
    Write-Host "The login script was installed successfully, but automatic scheduling failed."
    exit 1
}

Write-Host ""
Write-Host "INSTALLATION COMPLETED SUCCESSFULLY!"
if ($CreateShortcut) { 
    Write-Host "Desktop shortcut: Created" 
}
Write-Host ""
Write-Host "Configuration Required:"
Write-Host "======================"
Write-Host "IMPORTANT: Edit your credentials in the login script:" -ForegroundColor Red
Write-Host "  File: $TargetFile"
Write-Host "  Set your LPU username and password in the script variables"
Write-Host ""
Write-Host "Usage:"
Write-Host "======"
Write-Host "- PowerShell: llogin username password"
Write-Host "- CMD: llogin username password"
Write-Host "- With defaults: llogin"
Write-Host ""
Write-Host "Note: Restart your terminal to use the 'llogin' command"

if (-not $CreateShortcut) {
    Write-Host ""
    $CreateShortcutChoice = Read-Host "Would you like to create a desktop shortcut for manual login? (y/N)"
    if ($CreateShortcutChoice -match "^[Yy]") {
        try {
            $DesktopPath = [Environment]::GetFolderPath("Desktop")
            $ShortcutPath = Join-Path $DesktopPath "llogin.lnk"
            
            $WshShell = New-Object -ComObject WScript.Shell
            $Shortcut = $WshShell.CreateShortcut($ShortcutPath)
            $Shortcut.TargetPath = "pwsh.exe"
            $Shortcut.Arguments = "-ExecutionPolicy Bypass -File `"$TargetFile`""
            $Shortcut.WorkingDirectory = $InstallDir
            $Shortcut.Description = "LPU Auto Wireless Login"
            $Shortcut.Save()
            
            Write-Host "Desktop shortcut created: $ShortcutPath"
        } catch {
            Write-Host "Warning: Could not create desktop shortcut: $($_.Exception.Message)"
        }
    }
}
