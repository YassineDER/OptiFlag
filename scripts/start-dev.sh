#!/bin/bash

# check if the spring boot application is running
if [ "$(lsof -i :8080)" ]; then
    echo "Spring Boot application is already running."
    else
    echo "Starting Spring Boot application..."
fi

# Check if .env is set and Read the value of the environment variables and set them in the current shell
if [ -f .env ]; then
    export $(cat .env | xargs)
fi

if command -v docker >/dev/null 2>&1 && [ -f compose.yaml ]; then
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
        break
    fi
    sleep 1
done


./mvnw spring-boot:run -Dspring-boot.run.profiles=dev