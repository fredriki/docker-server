#!/bin/bash
set -e

mkdir -p ./traefik/logs
cp ../common.env ./.env

echo "Starting proxy services..."
docker compose up -d

echo "Proxy services are running."
