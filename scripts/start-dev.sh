#!/bin/bash

# Define the list of required container names
REQUIRED_SERVICES=("postgres" "redis")

# Check if the Spring Boot application is running
if [ "$(lsof -i :8080)" ]; then
    echo "Spring Boot application is already running."
else
    echo "Starting Spring Boot application..."
fi

# Check if .env is set and read the value of the environment variables
if [ -f .env ]; then
    export $(grep -v '^#' .env | xargs)
else
    echo "Error: .env file not found."
    exit 1
fi

if command -v docker >/dev/null 2>&1 && [ -f compose.yaml ]; then
    echo "Starting declared containers: ${REQUIRED_SERVICES[*]}..."
    docker compose up -d "${REQUIRED_SERVICES[@]}"

    # Check if the compose file started the containers successfully
    for service in "${REQUIRED_SERVICES[@]}"; do
        if ! docker compose ps --services --filter "status=running" | grep -qE "^${service}$"; then
            echo "Error: Container for '${service}' failed to start successfully."
            exit 1
        fi
    done
    echo "All declared containers are running."

    POSTGRES_PUBLISHED_PORT=$(docker compose port postgres 5432 2>/dev/null | awk -F: 'NF { print $NF; exit }')
    if [ -n "$POSTGRES_PUBLISHED_PORT" ]; then
        export POSTGRES_HOST=127.0.0.1
        export POSTGRES_PORT=$POSTGRES_PUBLISHED_PORT
    fi
fi

if [ -z "${POSTGRES_HOST:-}" ]; then
    if getent hosts host.docker.internal >/dev/null 2>&1; then
        export POSTGRES_HOST=host.docker.internal
    else
        export POSTGRES_HOST=$(ip route | awk '/default/ {print $3; exit}')
    fi
fi

echo "Waiting for PostgreSQL at ${POSTGRES_HOST}:${POSTGRES_PORT:-5432}..."
for _ in $(seq 1 30); do
    if (echo > /dev/tcp/${POSTGRES_HOST}/${POSTGRES_PORT:-5432}) >/dev/null 2>&1; then
        echo "PostgreSQL is ready!"
        break
    fi
    sleep 1
done

# if args contains --no-run, skip running the Spring Boot application
if [[ " $* " == *" --no-run "* ]]; then
    echo "Skipping Spring Boot application run."
    exit 0
fi

./mvnw spring-boot:run -Dspring-boot.run.profiles=dev