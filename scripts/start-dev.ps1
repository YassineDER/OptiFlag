$ErrorActionPreference = "Stop"

# 1. Define the list of required container names
$RequiredServices = @("postgres", "redis")

# Check if the Spring Boot application is running
$port8080 = Get-NetTCPConnection -LocalPort 8080 -ErrorAction SilentlyContinue
if ($port8080) {
    Write-Host "Spring Boot application is already running."
} else {
    Write-Host "Starting Spring Boot application..."
}

# Check if .env is set and read the value of the environment variables
if (Test-Path ".env") {
    Get-Content ".env" | ForEach-Object {
        $line = $_.Trim()
        if ($line -notmatch "^#" -and $line -match "^([^=]+)=(.*)$") {
            [Environment]::SetEnvironmentVariable($matches[1].Trim(), $matches[2].Trim(), "Process")
        }
    }
} else {
    Write-Host "Error: .env file not found."
    exit 1
}

if ((Get-Command docker -ErrorAction SilentlyContinue) -and (Test-Path "compose.yaml")) {
    Write-Host "Starting declared containers: $($RequiredServices -join ' ') ..."
    $startArgs = @("compose", "up", "-d") + $RequiredServices
    & docker $startArgs

    # 2. Check if the compose file started the containers successfully
    foreach ($service in $RequiredServices) {
        $runningServices = docker compose ps --services --filter "status=running"
        if ($service -notin $runningServices) {
            Write-Error "Error: Container for '$service' failed to start successfully."
            exit 1
        }
    }
    Write-Host "All declared containers are running."

    # Extract published port
    $postgresPortOutput = docker compose port postgres 5432 2>$null
    if ($postgresPortOutput) {
        $env:POSTGRES_PORT = ($postgresPortOutput -split ":")[-1]
        $env:POSTGRES_HOST = "127.0.0.1"
    }
}

# Fallback for POSTGRES_HOST
if ([string]::IsNullOrEmpty($env:POSTGRES_HOST)) {
    try {
        $null = [System.Net.Dns]::GetHostEntry("host.docker.internal")
        $env:POSTGRES_HOST = "host.docker.internal"
    } catch {
        # Finds the default gateway (equivalent to Linux 'ip route default')
        $gateway = Get-NetRoute -DestinationPrefix "0.0.0.0/0" | Select-Object -ExpandProperty NextHop
        $env:POSTGRES_HOST = $gateway[0]
    }
}

$targetPort = if ([string]::IsNullOrEmpty($env:POSTGRES_PORT)) { "5432" } else { $env:POSTGRES_PORT }

Write-Host "Waiting for PostgreSQL at $($env:POSTGRES_HOST):$targetPort..."
for ($i = 1; $i -le 30; $i++) {
    $connection = Test-NetConnection -ComputerName $env:POSTGRES_HOST -Port $targetPort -WarningAction SilentlyContinue -InformationAction SilentlyContinue
    if ($connection.TcpTestSucceeded) {
        Write-Host "PostgreSQL is ready!"
        break
    }
    Start-Sleep -Seconds 1
}

# if args contains --no-run, skip running the Spring Boot application
if ($args -contains "--no-run") {
    Write-Host "Skipping Spring Boot application run."
    exit 0
}

Write-Host "Running Spring Boot application..."
$mavenArgs = @(
    "spring-boot:run",
    "-Dspring-boot.run.profiles=dev"
)
& .\mvnw.cmd @mavenArgs

# On ctrl+c, clean up everything
$cleanup = {
    Write-Host "Stopping Spring Boot application..."
    Stop-Process -Id $PID -Force
    Write-Host "Stopping declared containers: $($RequiredServices -join ' ') ..."
    $stopArgs = @("compose", "down") + $RequiredServices
    & docker $stopArgs
    Write-Host "Cleanup complete."
    exit 0
}

# Register the cleanup function to run on script exit
Register-EngineEvent PowerShell.Exiting -Action $cleanup