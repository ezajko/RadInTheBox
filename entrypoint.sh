#!/bin/sh
# Author: Ernedin Zajko <ezajko@root.ba>
# Entrypoint script for RADIUS tester container

# Copy demo certificates if in demo mode and certs are available
if [ "$TESTER_MODE" = "demo" ] && [ -d "/shared-certs" ]; then
    echo "Demo mode: Copying test certificates..."
    mkdir -p /app/demo-certs
    cp /shared-certs/client.pem /app/demo-certs/ 2>/dev/null || true
    cp /shared-certs/client.key /app/demo-certs/ 2>/dev/null || true
    cp /shared-certs/ca.pem /app/demo-certs/ 2>/dev/null || true
    echo "Certificates copied to /app/demo-certs/"
fi

# Start the application
exec "$@"
