param(
    [string]$Username,
    [string]$Password,
    [switch]$Help,
    [switch]$Logout,

    [switch]$ClearCreds,

    [switch]$Version,
    [switch]$Monitor
)
$CurrentVersion = "1.0.2"
if ($Version) {
    Write-Host "llogin version $CurrentVersion"
    exit 0
}

if ($PSVersionTable.PSVersion.Major -lt 6) {
    Write-Warning "This script requires PS6 or newer, some features will not work." 
    # exit 1
}

function Write-LogEntry {
    param(
        [string]$Username,
        [string]$Action,
        [string]$Status,
        [string]$Url = ""
    )
    
    $Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $LogMessage = "$Timestamp - $Action $Status for user: $Username"
    if ($Url) {
        $LogMessage += " via $Url"
    }
    Add-Content -Path 'log.txt' -Value $LogMessage
}

function Get-LoggedInUser {
    try {
        $ClientPageUrl = "https://10.10.0.1/24online/webpages/client.jsp"
        $Response = Invoke-WebRequest -Uri $ClientPageUrl -Method GET -SkipCertificateCheck -ErrorAction Stop
        
        if ($Response.Content -match 'name="loggedinuser"\s+value="([^"]+)"') {
            $Username = $matches[1] -replace '@lpu\.com$', ''
            Write-Host "Detected logged-in user: $Username"
            return $Username
        } else {
            Write-Host "No logged-in user detected (may not be logged in)"
            return $null
        }
        
    } catch {
        Write-Host "Error detecting logged-in user: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "This usually means you're not logged in or not connected to LPU network"
        return $null
    }
}



if ($Help) {
    Write-Host "LLogin - LPU Wifi Autologin"
    Write-Host "================================"
    Write-Host "Usage:"
    Write-Host "  llogin                          Login with stored/default credentials"
    Write-Host "  llogin <username> <password>    Login with specified credentials"
    Write-Host "  llogin -h, -help                Shows this help message"
    Write-Host "  llogin -l, -logout              Logout"
    Write-Host "  llogin -clear, -clearcreds      Remove stored credentials"


    Write-Host "  llogin -monitor                 Run in background monitoring mode"
    exit 0
}


$LoginUrl = "https://10.10.0.1/24online/servlet/E24onlineHTTPClient"

$LogoutUrl = "https://10.10.0.1/24online/servlet/E24onlineHTTPClient"
$SuccessMessage = "To start surfing"
$SuccessIndicators = @(
    'successfully logged off',
    'You have successfully logged off'
)
$LoginPageIndicator = 'To start surfing'

$CredentialsPath = if ($PSScriptRoot) { 
    Join-Path $PSScriptRoot "credentials.json" 
} else { 
    Join-Path $env:LOCALAPPDATA "Programs\llogin\credentials.json" 
}

function Get-CredentialsFilePath {
    return $CredentialsPath
}

function Get-StoredCredentials {
    try {
        if (Test-Path $CredentialsPath) {
            $json = Get-Content -Path $CredentialsPath -Raw | ConvertFrom-Json
            return @{
                Username = $json.defaultUsername
                Password = $json.defaultPassword
            }
        }
    } catch {
        Write-Host "Warning: Could not read credentials file: $($_.Exception.Message)"
    }
    return $null
}

function Remove-StoredCredentials {
    try {
        if (Test-Path $CredentialsPath) {
            Remove-Item -Path $CredentialsPath -Force
            Write-Host "Stored credentials removed."
            Write-LogEntry -Username "system" -Action "Credentials" -Status "cleared"
        } else {
            Write-Host "No stored credentials found."
        }
        return $true
    } catch {
        Write-Host "Error removing credentials: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Get-Credentials {

    if ($Username -and $Password) {
        $effectiveUsername = $Username
        $effectivePassword = $Password
        $source = "command line"
    }
    else {
        $stored = Get-StoredCredentials
        if ($stored -and $stored.Username -and $stored.Password) {
            $effectiveUsername = $stored.Username
            $effectivePassword = $stored.Password
            $source = "stored credentials"
        }
    }
    
    return @{
        Username = $effectiveUsername
        Password = $effectivePassword
        Source = $source
    }
}

if ($ClearCreds) {
    if (Remove-StoredCredentials) {
        exit 0
    } else {
        exit 1
    }
}

function Get-CurrentNetwork {
    try {
        $ConnectedProfile = netsh wlan show interfaces | Select-String "Profile" | ForEach-Object { $_.ToString().Split(":")[1].Trim() }
        
        if ($ConnectedProfile) {
            if ($ConnectedProfile -match "^(LPU|Block).*") {
                Write-Host "Current Network: $ConnectedProfile"
                return $true
            } else {
                Write-Host "Current Network: $ConnectedProfile (Not an LPU network)" -ForegroundColor Red
                return $false
            }
        } else {
            Write-Host "Current Network: Not connected" -ForegroundColor Red
            return $false
        }
    } catch {
        Write-Host "Current Network: Error detecting network - $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
}

function Test-LoginSuccess {
    param([string]$ResponseContent)
    return $ResponseContent -match $SuccessMessage
}

function Test-LogoutSuccess {
    param([string]$Content)
    if ($Content -match $LoginPageIndicator) { return $true }
    foreach ($i in $SuccessIndicators) { if ($Content -match [regex]::Escape($i)) { return $true } }
    return $false
}

function Invoke-Login {
    try {
        Write-Host "Attempting login with ${Username}..."
        $FormData = "mode=191&username=${Username}%40lpu.com&password=${Password}"
        $Response = Invoke-WebRequest -Uri $LoginUrl -Method POST -Body $FormData -SkipCertificateCheck
        
        if (Test-LoginSuccess -ResponseContent $Response.Content) {
            Write-Host "Login successful."
            Write-LogEntry -Username $Username -Action "Login" -Status "success" -Url $LoginUrl
            return $true
        } else {
            Write-Host "Login failed." -ForegroundColor Red
            Write-LogEntry -Username $Username -Action "Login" -Status "failed"
            return $false
        }
        
    } catch {
        Write-Host "Error during login: $($_.Exception.Message)" -ForegroundColor Red
        Write-LogEntry -Username $Username -Action "Login" -Status "failed"
        return $false
    }
}

function Invoke-Logout {
    param(
        [string]$User
    )
    $FormData = "mode=193&username=${User}%40lpu.com&logout=Logout"
    $CommonHeaders = @{ 
        'Accept' = 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7'
        'Accept-Language' = 'en-US,en;q=0.9'
        'Cache-Control' = 'no-cache'
        'Pragma' = 'no-cache'
        'Upgrade-Insecure-Requests' = '1'
    }

    try {
        Write-Host "Attempting logout for user $User"
        $resp = Invoke-WebRequest -Uri $LogoutUrl -Method POST -Body $FormData -Headers $CommonHeaders -ContentType 'application/x-www-form-urlencoded' -SkipCertificateCheck -ErrorAction Stop
        if (Test-LogoutSuccess -Content $resp.Content) {
            Write-Host "Logout successful (or already logged out)."
            Write-LogEntry -Username $User -Action "Logout" -Status "success" -Url $LogoutUrl
            return $true
        } else {
            Write-Host "Did not detect logout success in response from $LogoutUrl"
        }
    } catch {
        Write-Host "Error contacting 10.10.0.1 : $($_.Exception.Message)" -ForegroundColor Red
    }

    Write-LogEntry -Username $User -Action "Logout" -Status "failed"
    return $false
}

function Test-InternetConnection {
    try {
        # Check connection to Google DNS
        $TestUrl = "https://1.1.1.1/"
        
        $result = Invoke-WebRequest -Uri $TestUrl -Method Head -TimeoutSec 3 -UseBasicParsing -SkipCertificateCheck -ErrorAction Stop
        if ($result.StatusCode -eq 200) {
            return $true
        }
        return $false
    } catch {
        return $false
    }
}

function Write-ConnectionLog {
    param(
        [string]$Message
    )
    
    $LogPath = if ($PSScriptRoot) { 
        Join-Path $PSScriptRoot "check-connection.txt" 
    } else { 
        Join-Path $env:LOCALAPPDATA "Programs\llogin\check-connection.txt" 
    }
    
    $Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $LogMessage = "$Timestamp - $Message"
    Add-Content -Path $LogPath -Value $LogMessage
}

function Start-ConnectionMonitor {
    param(
        [string]$Username,
        [string]$Password
    )
    
    Write-Host "Starting connection monitor..."
    Write-Host "Checking connection to 1.1.1.1 every second..."
    Write-Host "Will attempt login after 3 consecutive failed checks"
    Write-Host "Press Ctrl+C to stop monitoring"
    Write-Host ""
    
    $FailedAttempts = 0
    $MaxFailedAttempts = 3
    $IsDisconnected = $false
    $CheckInterval = 1 # seconds
    
    # Log monitoring start
    Write-LogEntry -Username $Username -Action "Monitor" -Status "started"
    Write-ConnectionLog "Monitor started for user: $Username"
    
    while ($true) {
        try {
            $HasConnection = Test-InternetConnection
            $Timestamp = Get-Date -Format 'HH:mm:ss'
            
            if ($HasConnection) {
                if ($IsDisconnected) {
                    Write-Host "[$Timestamp] Connection restored!"
                    Write-LogEntry -Username $Username -Action "Monitor" -Status "connection restored"
                    Write-ConnectionLog "Connection restored to 1.1.1.1"
                    $IsDisconnected = $false
                }
                $FailedAttempts = 0
                Write-Host "[$Timestamp] Connection OK" -NoNewline
                Write-Host "`r" -NoNewline
            } else {
                $FailedAttempts++
                Write-Host "[$Timestamp] No connection (Attempt $FailedAttempts/$MaxFailedAttempts)"
                Write-ConnectionLog "Connection check failed (Attempt $FailedAttempts/$MaxFailedAttempts) to 1.1.1.1"
                
                if ($FailedAttempts -ge $MaxFailedAttempts -and -not $IsDisconnected) {
                    Write-Host "[$Timestamp] Connection lost for $MaxFailedAttempts attempts. Attempting login..." -ForegroundColor Red
                    Write-LogEntry -Username $Username -Action "Monitor" -Status "connection lost - attempting login"
                    Write-ConnectionLog "Connection lost for $MaxFailedAttempts attempts - attempting login"
                    $IsDisconnected = $true
                    
                    # Attempt login until successful
                    $LoginAttempts = 0
                    $MaxLoginAttempts = 10
                    
                    while (-not (Test-InternetConnection) -and $LoginAttempts -lt $MaxLoginAttempts) {
                        $LoginAttempts++
                        Write-Host "[$Timestamp] Login attempt $LoginAttempts..."
                        Write-ConnectionLog "Login attempt $LoginAttempts of $MaxLoginAttempts"
                        
                        $LoginResult = Invoke-Login
                        
                        if ($LoginResult) {
                            Write-Host "[$Timestamp] Login successful. Verifying connection..."
                            Write-ConnectionLog "Login successful - verifying connection"
                            Start-Sleep -Seconds 2
                            
                            if (Test-InternetConnection) {
                                Write-Host "[$Timestamp] Connection verified!"
                                Write-ConnectionLog "Connection verified to 1.1.1.1"
                                $IsDisconnected = $false
                                $FailedAttempts = 0
                                break
                            }
                        } else {
                            Write-ConnectionLog "Login attempt $LoginAttempts failed"
                        }
                        
                        # Wait before next login attempt
                        Start-Sleep -Seconds 3
                    }
                    
                    if ($LoginAttempts -ge $MaxLoginAttempts) {
                        Write-Host "[$Timestamp] Maximum login attempts reached. Continuing to monitor..."
                        Write-LogEntry -Username $Username -Action "Monitor" -Status "max login attempts reached"
                        Write-ConnectionLog "Maximum login attempts ($MaxLoginAttempts) reached - continuing to monitor"
                    }
                }
            }
            
            # Wait before next check
            Start-Sleep -Seconds $CheckInterval
            
        } catch {
            Write-Host "Error in monitoring loop: $($_.Exception.Message)" -ForegroundColor Red
            Write-LogEntry -Username $Username -Action "Monitor" -Status "error - $($_.Exception.Message)"
            Write-ConnectionLog "Error in monitoring loop: $($_.Exception.Message)"
            Start-Sleep -Seconds $CheckInterval
        }
    }
}



if ($Monitor) {
    # Get credentials for monitoring mode
    $credentials = Get-Credentials
    $MonitorUsername = $credentials.Username
    $MonitorPassword = $credentials.Password

    if (-not $MonitorUsername -or -not $MonitorPassword) {
        Write-Host "Error: Username and password are required for monitoring mode." -ForegroundColor Red
        Write-Host "Usage: llogin -Monitor <username> <password>"
        Write-Host "   or: Create credentials.json manually"
        exit 1
    }
    
    # Check if on LPU network
    if (-not (Get-CurrentNetwork)) {
        Write-Host "Warning: Not connected to LPU network. Monitoring will continue anyway..."
    }
    
    # Start monitoring (this will run indefinitely)
    Start-ConnectionMonitor -Username $MonitorUsername -Password $MonitorPassword
    exit 0
}

if (-not (Get-CurrentNetwork)) {
    exit 1
}

if ($Logout) {
    $Username = Get-LoggedInUser
        $LogoutResult = Invoke-Logout -User $Username
    if ($LogoutResult) {
        exit 0
    } else {
        exit 1
    }
}

$credentials = Get-Credentials
$Username = $credentials.Username
$Password = $credentials.Password

if (-not $Username -or -not $Password) {
    Write-Host "Error: Username and password are required." -ForegroundColor Red
    Write-Host "Usage: llogin <username> <password>"
    Write-Host "   or: Create credentials.json manually"
    exit 1
}
$LoginResult = Invoke-Login

if ($LoginResult) {
    exit 0
} else {
    exit 1
}




