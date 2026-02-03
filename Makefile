# RADIUS Lab Development Automation
# Author: Ernedin Zajko <ezajko@root.ba>

.PHONY: help build start stop restart logs shell-radius shell-tester test-peap test-ttls test-tls test-all show-config reload-radius regen-certs clean

# Default target
help:
	@echo "RADIUS Lab - Development Commands"
	@echo ""
	@echo "Container Management:"
	@echo "  make build          - Build all container images"
	@echo "  make start          - Start all containers (demo mode)"
	@echo "  make start-prod     - Start in production mode"
	@echo "  make stop           - Stop all containers"
	@echo "  make restart        - Restart all containers"
	@echo "  make logs           - View logs from all containers"
	@echo ""
	@echo "Shell Access:"
	@echo "  make shell-radius   - Open shell in radius-stack"
	@echo "  make shell-tester   - Open shell in radius-tester"
	@echo ""
	@echo "Testing:"
	@echo "  make test-peap      - Quick PEAP test (bob/hello)"
	@echo "  make test-ttls      - Quick TTLS test (bob/hello)"
	@echo "  make test-tls       - Quick TLS test (alice)"
	@echo "  make test-all       - Run all tests"
	@echo ""
	@echo "Configuration:"
	@echo "  make show-config    - Show current RADIUS config"
	@echo "  make reload-radius  - Reload RADIUS configuration"
	@echo "  make regen-certs    - Regenerate certificates"
	@echo ""
	@echo "Cleanup:"
	@echo "  make clean          - Remove containers and volumes"

# Build containers
build:
	@echo "Building containers..."
	podman build -f Containerfile.radius -t localhost/radius-stack:latest .
	podman build -f Containerfile.tester -t localhost/radius-tester:latest .

# Start containers in demo mode
start:
	@echo "Starting containers in DEMO mode..."
	podman-compose up -d
	@echo "Waiting for services to be ready..."
	@sleep 3
	@echo "✓ Services started"
	@echo "Web UI: http://localhost:5000"

# Start in production mode
start-prod:
	@echo "Starting containers in PRODUCTION mode..."
	TESTER_MODE=production RADIUS_MODE=production podman-compose up -d
	@echo "✓ Services started in production mode"

# Stop containers
stop:
	@echo "Stopping containers..."
	podman-compose down

# Restart containers
restart: stop start

# View logs
logs:
	podman-compose logs -f

# Shell access
shell-radius:
	podman exec -it radius-stack /bin/sh

shell-tester:
	podman exec -it radius-tester /bin/sh

# Quick tests
test-peap:
	@echo "Testing PEAP authentication (bob/hello)..."
	@podman exec radius-tester sh -c 'echo "network={ssid=\"test\" key_mgmt=WPA-EAP eap=PEAP identity=\"bob\" password=\"hello\" ca_cert=\"/etc/ssl/certs/radius-ca.pem\" phase2=\"autheap=MSCHAPV2\"}" | eapol_test -c /dev/stdin -a 10.89.0.11 -p 1812 -s testing123 -r 1 2>&1 | grep -E "SUCCESS|FAILURE"'

test-ttls:
	@echo "Testing TTLS authentication (bob/hello)..."
	@podman exec radius-tester sh -c 'echo "network={ssid=\"test\" key_mgmt=WPA-EAP eap=TTLS identity=\"bob\" password=\"hello\" ca_cert=\"/etc/ssl/certs/radius-ca.pem\" phase2=\"auth=PAP\"}" | eapol_test -c /dev/stdin -a 10.89.0.11 -p 1812 -s testing123 -r 1 2>&1 | grep -E "SUCCESS|FAILURE"'

test-tls:
	@echo "Testing EAP-TLS authentication (alice)..."
	@podman exec radius-tester sh -c 'echo "network={ssid=\"test\" key_mgmt=WPA-EAP eap=TLS identity=\"alice@demo.local\" client_cert=\"/app/demo-certs/client.pem\" private_key=\"/app/demo-certs/client.key\" ca_cert=\"/app/demo-certs/ca.pem\"}" | eapol_test -c /dev/stdin -a 10.89.0.11 -p 1812 -s testing123 -r 1 2>&1 | grep -E "SUCCESS|FAILURE"'

test-all: test-peap test-ttls test-tls
	@echo "✓ All tests completed"

# Configuration management
show-config:
	@echo "=== Current RADIUS Configuration ==="
	@echo "\nClients:"
	@podman exec radius-stack cat /etc/raddb/clients.conf 2>/dev/null || echo "Cannot read config"
	@echo "\nUsers:"
	@podman exec radius-stack cat /etc/raddb/mods-config/files/authorize 2>/dev/null | head -20

reload-radius:
	@echo "Reloading RADIUS configuration..."
	podman exec radius-stack radiusd -C
	@echo "✓ Configuration reloaded"

regen-certs:
	@echo "Regenerating certificates..."
	podman exec radius-stack sh -c 'cd /etc/raddb/certs && rm -f *.pem *.key *.crt && make all'
	@echo "✓ Certificates regenerated"

# Cleanup
clean:
	@echo "Removing containers and volumes..."
	podman-compose down -v
	podman volume rm radius-certs 2>/dev/null || true
	@echo "✓ Cleanup complete"
