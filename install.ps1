param(
    [switch]$notask,
    [switch]$TaskSetup,
    [string]$TaskRunAsUser
)

$TaskName = "llogin"
$SourceFile = Join-Path $PSScriptRoot "llogin.ps1"
$InstallDir = Join-Path $env:LOCALAPPDATA "Programs\llogin"

$TargetFile = Join-Path $InstallDir "llogin.ps1"
$TargetCmdFile = Join-Path $InstallDir "llogin.cmd"

function Check-Requirements {
    if (-not (Get-Command "pwsh" -ErrorAction SilentlyContinue)) {
        Write-Warning "PowerShell 6+ (pwsh) is required. Please install PowerShell Core from https://github.com/PowerShell/PowerShell"
        exit 1
    }

    # Relaunch in pwsh if we are running in legacy PowerShell (Major < 6)
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        Write-Host "Switching to PowerShell Core..."
        
        $ArgumentList = @()
        if ($notask) { $ArgumentList += "-notask" }
        if ($TaskSetup) { $ArgumentList += "-TaskSetup" }
        if ($TaskRunAsUser) { $ArgumentList += "-TaskRunAsUser `"$TaskRunAsUser`"" }
        
        $Arguments = "-ExecutionPolicy Bypass -File `"$PSCommandPath`" " + ($ArgumentList -join " ")
        
        Start-Process -FilePath "pwsh.exe" -ArgumentList $Arguments -Wait
        exit 0
    }
}

function Install-Files {
    if (-not (Test-Path $InstallDir)) {
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    }
    # Remove when migrating to irm | iex
    if (-not (Test-Path $SourceFile)) {
        Write-Host "Error: Source file 'llogin.ps1' not found in the current directory." -ForegroundColor Red
        Write-Host "Please run this script from the directory containing llogin.ps1" -ForegroundColor Red
        exit 1
    }

    try {
        Write-Host "Copying files..."
        Copy-Item -Path $SourceFile -Destination $TargetFile -Force
    } catch {
        Write-Host "Error installing llogin: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

function Add-CmdLauncher {
    try {
        Write-Host "Creating CMD file..."
        $CmdContent = @"
@echo off
pwsh.exe -ExecutionPolicy Bypass -NoProfile -File "$TargetFile" %*
"@
        $CmdContent | Out-File -FilePath $TargetCmdFile -Encoding ASCII
    } catch {
        Write-Host "Error creating CMD file: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

function Update-Path {
    try {
        $UserPath = [Environment]::GetEnvironmentVariable("PATH", "User")
        if ($UserPath -notlike "*$InstallDir*") {
            Write-Host "Adding to PATH..."
            $NewUserPath = if ($UserPath) { "$UserPath;$InstallDir" } else { $InstallDir }
            [Environment]::SetEnvironmentVariable("PATH", $NewUserPath, "User")
        } else {
            Write-Host "Already in PATH, skipping..."
        }
    } catch {
        Write-Host "Warning: Could not update PATH environment variable: $($_.Exception.Message)"
    }
}

function Add-ProfileAlias {
    try {
        $ProfilePath = $PROFILE.CurrentUserAllHosts
        $ProfileDir = Split-Path $ProfilePath -Parent
        
        if (-not (Test-Path $ProfileDir)) {
            New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
        }
        
        $AliasCommand = "Set-Alias -Name llogin -Value `"$TargetFile`""
        
        if (Test-Path $ProfilePath) {
            # pwsh profile exists
            $ProfileContent = Get-Content $ProfilePath -Raw
            if ($ProfileContent -notmatch "Set-Alias.*llogin") {
                Write-Host "Creating aliases..."
                Add-Content -Path $ProfilePath -Value $AliasCommand
            }
        } else {
            Write-Host "Creating PowerShell profile with alias..."
            "# PowerShell Profile`n# LLogin alias`n$AliasCommand" | Out-File -FilePath $ProfilePath -Encoding UTF8
            Write-Host "PowerShell profile created with alias"
        }
    } catch {
        Write-Host "Warning: Could not set up PowerShell alias: $($_.Exception.Message)"
    }
}

function Add-Shortcut {
    try {
        $DesktopPath = [Environment]::GetFolderPath("Desktop")
        $ShortcutPath = Join-Path $DesktopPath "llogin.lnk"
        
        # Delete existing shortcut if it exists
        if (Test-Path $ShortcutPath) {
            Remove-Item -Path $ShortcutPath -Force
        }
        
        $WshShell = New-Object -ComObject WScript.Shell
        $Shortcut = $WshShell.CreateShortcut($ShortcutPath)
        $Shortcut.TargetPath = "pwsh.exe"
        $Shortcut.Arguments = "-ExecutionPolicy Bypass -File `"$TargetFile`""
        $Shortcut.WorkingDirectory = $InstallDir
        $Shortcut.Description = "LPU Auto Wireless Login"
        $Shortcut.Save()
    } catch {
        Write-Host "Warning: Could not create desktop shortcut: $($_.Exception.Message)"
    }
}

function Elevate-Powershell {
    Write-Host "Requesting elevation for task scheduling..."

    $ArgumentList = @("-TaskSetup", "-TaskRunAsUser `"$TaskRunAsUser`"")
    $Arguments = "-ExecutionPolicy Bypass -File `"$PSCommandPath`" " + ($ArgumentList -join " ")
    
    try {
        Start-Process -FilePath "pwsh.exe" -ArgumentList $Arguments -Verb RunAs -Wait
        Write-Host "Task setup process finished."
    } catch {
            Write-Host "Failed to launch admin process: $($_.Exception.Message)" -ForegroundColor Red
            exit 1
    }
}

function Set-ScheduledTask {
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
    <Author>$TaskRunAsUser</Author>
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
      <UserId>$TaskRunAsUser</UserId>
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

    Write-Host "Creating scheduled task `"$TaskName`"..."

    try {
        $TempXMLPath = Join-Path $env:TEMP "LPU-Task-$([System.Guid]::NewGuid().ToString()).xml"
        $TaskXML | Out-File -FilePath $TempXMLPath -Encoding Unicode
        
        schtasks /create /tn "$TaskName" /xml "$TempXMLPath" /f
        
        if ($LASTEXITCODE -eq 0) {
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
        if ($TaskSetup) {
            Write-Host "Press any key to close..."
            [Console]::ReadKey() | Out-Null
        }
        exit 1
    }

    if ($TaskSetup) {
        Write-Host ""
        Write-Host "Task Setup Complete."
        Write-Host "Press any key to close..."
        [Console]::ReadKey() | Out-Null
    }
}


# --- Main Execution Flow ---

Check-Requirements

# Determine the user ID for the task
if (-not $TaskRunAsUser) { $TaskRunAsUser = "$($env:COMPUTERNAME)\$($env:USERNAME)" }

if ($TaskSetup) {
    Set-ScheduledTask
    exit 0
}

# Standard Installation (User Mode)
Install-Files
Add-CmdLauncher
Update-Path
Add-ProfileAlias
Write-Host "Installation Successful!"

if ($notask) { exit 0 }

Write-Host "Note: Restart your terminal to use the 'llogin' command" -ForegroundColor Yellow

$Choice = Read-Host "Create a desktop shortcut? (Y/n)"
if ($Choice -notmatch "^[Nn]") { Add-Shortcut }

$TaskChoice = Read-Host "Setup task schedule job for autologin? (Y/n)"
if ($TaskChoice -match "^[Nn]") { exit 0 }

# Check if we need to elevate for task creation
$IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")
if (-not $IsAdmin) {
    Elevate-Powershell
} else {
    Set-ScheduledTask
}
