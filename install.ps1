param(
    [switch]$CreateShortcut,
    [switch]$notask,
    [switch]$TaskSetup,
    [string]$CustomInstallPath,
    [string]$TaskRunAsUser
)

$TaskName = "llogin"

if (-not (Get-Command "pwsh" -ErrorAction SilentlyContinue)) {
    Write-Warning "PowerShell 6+ (pwsh) is required. Please install PowerShell Core from https://github.com/PowerShell/PowerShell"
    exit 1
}

$IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")

# Relaunch in pwsh if we are running in legacy PowerShell (Major < 6)
if ($PSVersionTable.PSVersion.Major -lt 6) {
    Write-Host "Switching to PowerShell Core..."
    
    $ArgumentList = @()
    if ($CreateShortcut) { $ArgumentList += "-CreateShortcut" }
    if ($notask) { $ArgumentList += "-notask" }
    if ($TaskSetup) { $ArgumentList += "-TaskSetup" }
    if ($CustomInstallPath) { $ArgumentList += "-CustomInstallPath `"$CustomInstallPath`"" }
    if ($TaskRunAsUser) { $ArgumentList += "-TaskRunAsUser `"$TaskRunAsUser`"" }
    
    $Arguments = "-ExecutionPolicy Bypass -File `"$PSCommandPath`" " + ($ArgumentList -join " ")
    
    Start-Process -FilePath "pwsh.exe" -ArgumentList $Arguments -Wait
    exit 0
}

$SourceFile = Join-Path $PSScriptRoot "llogin.ps1"

if ($CustomInstallPath) {
    $InstallDir = $CustomInstallPath
} else {
    $InstallDir = Join-Path $env:LOCALAPPDATA "Programs\llogin"
}

$TargetFile = Join-Path $InstallDir "llogin.ps1"
$TargetCmdFile = Join-Path $InstallDir "llogin.cmd"

# Determine the user ID for the task
if (-not $TaskRunAsUser) {
    $TaskRunAsUser = "$($env:COMPUTERNAME)\$($env:USERNAME)"
}

if (-not $TaskSetup) {
    if (-not (Test-Path $InstallDir)) {
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    }

    if (-not (Test-Path $SourceFile)) {
        Write-Host "Error: Source file 'llogin.ps1' not found in the current directory." -ForegroundColor Red
        Write-Host "Please run this script from the directory containing llogin.ps1" -ForegroundColor Red
        exit 1
    }

    try {
        Write-Host "Installing llogin..."
        Copy-Item -Path $SourceFile -Destination $TargetFile -Force
        Write-Host "llogin installed."
    } catch {
        Write-Host "Error installing llogin: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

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
} else {
    Write-Host "Performing Task Setup Mode..."
}

if ($notask) {
    Write-Host "Installation successful. Skipping task creation."
    exit 0
}

# --- Show Configuration Instructions (User Context) ---
if (-not $TaskSetup) {
    Write-Host ""
    Write-Host "Installed Successfully! You might need to restart your terminal for changes to take effect."
    Write-Host "IMPORTANT: Edit your credentials in the login script:" -ForegroundColor Yellow
    Write-Host "run `llogin -h` to see usage instructions." -ForegroundColor Yellow    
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
}

Write-Host ""

if (-not $IsAdmin) {
    Write-Host "Requesting elevation for task scheduling..."
    
    $ArgumentList = @("-TaskSetup", "-CustomInstallPath `"$InstallDir`"", "-TaskRunAsUser `"$TaskRunAsUser`"")
    $Arguments = "-ExecutionPolicy Bypass -File `"$PSCommandPath`" " + ($ArgumentList -join " ")
    
    try {
        Start-Process -FilePath "pwsh.exe" -ArgumentList $Arguments -Verb RunAs -Wait
        Write-Host "Task setup process finished."
    } catch {
         Write-Host "Failed to launch admin process: $($_.Exception.Message)" -ForegroundColor Red
         exit 1
    }
    
    exit 0
}

$ExistingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($ExistingTask) {
    try {
        Write-Host "Reinstalling existing task $TaskName..."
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
