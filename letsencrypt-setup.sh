#!/bin/bash
# Let's Encrypt Certificate Setup Helper for FreeRADIUS
# Author: Ernedin Zajko <ezajko@root.ba>
# License: GPL-2.0-or-later

set -e

DOMAIN=""
DNS_PROVIDER=""
API_TOKEN=""
METHOD="dns-01"

show_help() {
    cat <<EOF
Let's Encrypt Certificate Setup for RADIUS Server

Usage: $0 [OPTIONS]

Options:
    -d DOMAIN           Domain name for certificate (required)
    -p PROVIDER         DNS provider (cloudflare, route53, google, etc.)
    -t TOKEN            API token/credentials for DNS provider
    -m METHOD           Challenge method: dns-01, http-01, webroot (default: dns-01)
    -h                  Show this help message

Examples:
    # DNS-01 challenge with Cloudflare
    $0 -d radius.example.edu -p cloudflare -t your-api-token

    # HTTP-01 challenge
    $0 -d radius.example.edu -m http-01

    # Webroot challenge
    $0 -d radius.example.edu -m webroot

EOF
    exit 0
}

check_dependencies() {
    if ! command -v certbot &> /dev/null; then
        echo "Error: certbot not found. Installing..."
        sudo apt update
        sudo apt install -y certbot
    fi
}

setup_dns_provider() {
    local provider=$1
    local token=$2
    
    case "$provider" in
        cloudflare)
            if ! dpkg -l | grep -q python3-certbot-dns-cloudflare; then
                echo "Installing Cloudflare DNS plugin..."
                sudo apt install -y python3-certbot-dns-cloudflare
            fi
            
            sudo mkdir -p /root/.secrets
            cat | sudo tee /root/.secrets/cloudflare.ini > /dev/null <<EOF
dns_cloudflare_api_token = $token
EOF
            sudo chmod 600 /root/.secrets/cloudflare.ini
            DNS_PLUGIN="--dns-cloudflare --dns-cloudflare-credentials /root/.secrets/cloudflare.ini"
            ;;
            
        route53)
            if ! dpkg -l | grep -q python3-certbot-dns-route53; then
                echo "Installing Route53 DNS plugin..."
                sudo apt install -y python3-certbot-dns-route53
            fi
            DNS_PLUGIN="--dns-route53"
            ;;
            
        google)
            if ! dpkg -l | grep -q python3-certbot-dns-google; then
                echo "Installing Google DNS plugin..."
                sudo apt install -y python3-certbot-dns-google
            fi
            DNS_PLUGIN="--dns-google --dns-google-credentials $token"
            ;;
            
        *)
            echo "Error: Unsupported DNS provider: $provider"
            echo "Supported: cloudflare, route53, google"
            exit 1
            ;;
    esac
}

obtain_certificate() {
    local domain=$1
    local method=$2
    
    echo "Obtaining Let's Encrypt certificate for $domain..."
    
    case "$method" in
        dns-01)
            if [ -z "$DNS_PROVIDER" ]; then
                echo "Error: DNS provider required for DNS-01 challenge"
                exit 1
            fi
            
            setup_dns_provider "$DNS_PROVIDER" "$API_TOKEN"
            
            sudo certbot certonly \
                $DNS_PLUGIN \
                -d "$domain" \
                --preferred-challenges dns-01 \
                --non-interactive \
                --agree-tos \
                --email "admin@$(echo $domain | cut -d. -f2-)"
            ;;
            
        http-01)
            echo "Note: This will temporarily stop any web server on port 80"
            sudo certbot certonly \
                --standalone \
                --preferred-challenges http \
                -d "$domain" \
                --non-interactive \
                --agree-tos \
                --email "admin@$(echo $domain | cut -d. -f2-)"
            ;;
            
        webroot)
            if [ ! -d "/var/www/html" ]; then
                echo "Error: Webroot /var/www/html not found"
                exit 1
            fi
            
            sudo certbot certonly \
                --webroot \
                -w /var/www/html \
                -d "$domain" \
                --non-interactive \
                --agree-tos \
                --email "admin@$(echo $domain | cut -d. -f2-)"
            ;;
            
        *)
            echo "Error: Unsupported method: $method"
            exit 1
            ;;
    esac
    
    echo "Certificate obtained successfully!"
}

setup_renewal_hook() {
    local domain=$1
    
    echo "Setting up renewal hook..."
    
    sudo mkdir -p /etc/letsencrypt/renewal-hooks/deploy
    
    cat | sudo tee /etc/letsencrypt/renewal-hooks/deploy/radius-reload.sh > /dev/null <<'EOF'
#!/bin/bash
# RADIUS certificate renewal hook

# Reload RADIUS server
if podman ps | grep -q radius-stack; then
    podman exec radius-stack supervisorctl restart freeradius
    logger "RADIUS certificates renewed and service reloaded"
elif docker ps | grep -q radius-stack; then
    docker exec radius-stack supervisorctl restart freeradius
    logger "RADIUS certificates renewed and service reloaded"
fi
EOF
    
    sudo chmod +x /etc/letsencrypt/renewal-hooks/deploy/radius-reload.sh
    
    echo "Renewal hook configured"
}

show_next_steps() {
    local domain=$1
    
    cat <<EOF

Certificate Setup Complete!

Certificate files:
  - Certificate: /etc/letsencrypt/live/$domain/fullchain.pem
  - Private Key: /etc/letsencrypt/live/$domain/privkey.pem
  - CA Chain:    /etc/letsencrypt/live/$domain/chain.pem

Next steps:

1. Update container-compose.yml:

   services:
     radius-stack:
       volumes:
         - /etc/letsencrypt/live/$domain:/etc/raddb/certs/letsencrypt:ro

2. Update radius-config/eap.conf.template:

   tls-config tls-common {
       private_key_file = /etc/raddb/certs/letsencrypt/privkey.pem
       certificate_file = /etc/raddb/certs/letsencrypt/fullchain.pem
       ca_file = /etc/letsencrypt/live/$domain/chain.pem
       # ... rest of configuration
   }

3. Restart RADIUS container:

   podman restart radius-stack

4. Test certificate renewal:

   sudo certbot renew --dry-run

Certificate will auto-renew in 60 days. Renewal hook is configured.

EOF
}

# Parse arguments
while getopts "d:p:t:m:h" opt; do
    case $opt in
        d) DOMAIN="$OPTARG" ;;
        p) DNS_PROVIDER="$OPTARG" ;;
        t) API_TOKEN="$OPTARG" ;;
        m) METHOD="$OPTARG" ;;
        h) show_help ;;
        *) show_help ;;
    esac
done

# Validate required arguments
if [ -z "$DOMAIN" ]; then
    echo "Error: Domain is required"
    show_help
fi

# Main execution
check_dependencies
obtain_certificate "$DOMAIN" "$METHOD"
setup_renewal_hook "$DOMAIN"
show_next_steps "$DOMAIN"

echo "Done!"
