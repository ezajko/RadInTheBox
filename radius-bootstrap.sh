#!/bin/sh
# Author: Ernedin Zajko <ezajko@root.ba>
# Bootstrap script for FreeRADIUS configuration

set -e

RADIUS_CONFIG_DIR="/etc/raddb"
TEMPLATE_DIR="/radius-templates"
MODE="${RADIUS_MODE:-demo}"

echo "=== FreeRADIUS Bootstrap ==="
echo "Mode: $MODE"

# Function to process templates
process_template() {
    local template_file="$1"
    local output_file="$2"
    
    echo "Processing: $template_file -> $output_file"
    
    # Use envsubst to replace environment variables
    envsubst < "$template_file" > "$output_file"
}

# Set defaults based on mode
if [ "$MODE" = "demo" ]; then
    export RADIUS_NAME="${RADIUS_NAME:-radius-demo}"
    export LOG_DESTINATION="${LOG_DESTINATION:-files}"
    export LOG_AUTH="${LOG_AUTH:-yes}"
    export LOG_AUTH_BADPASS="${LOG_AUTH_BADPASS:-yes}"  
    export LOG_AUTH_GOODPASS="${LOG_AUTH_GOODPASS:-yes}"
    export DEFAULT_EAP_TYPE="${DEFAULT_EAP_TYPE:-peap}"
    export TEST_NETWORK_CIDR="${TEST_NETWORK_CIDR:-10.89.0.0/24}"
    export RADIUS_SECRET="${RADIUS_SECRET:-testing123}"
    
    # Demo users
    export DEMO_USERS="bob Cleartext-Password := \"hello\"
    Reply-Message := \"Hello, bob!\"

steve Cleartext-Password := \"hello\"
    Reply-Message := \"Hello, steve!\""
    
    export PRODUCTION_USERS=""
    export PRODUCTION_CLIENTS=""
    
elif [ "$MODE" = "eduroam" ]; then
    # eduroam Identity Provider mode
    export RADIUS_NAME="${RADIUS_NAME:-radius-eduroam-idp}"
    export LOG_DESTINATION="${LOG_DESTINATION:-files}"
    export LOG_AUTH="${LOG_AUTH:-yes}"
    export LOG_AUTH_BADPASS="${LOG_AUTH_BADPASS:-yes}"
    export LOG_AUTH_GOODPASS="${LOG_AUTH_GOODPASS:-yes}"
    export DEFAULT_EAP_TYPE="${DEFAULT_EAP_TYPE:-peap}"
    
    # eduroam required parameters
    export EDUROAM_REALM="${EDUROAM_REALM:?EDUROAM_REALM must be set in eduroam mode}"
    export EDUROAM_INSTITUTION="${EDUROAM_INSTITUTION:?EDUROAM_INSTITUTION must be set in eduroam mode}"
    export EDUROAM_FLRS_HOST="${EDUROAM_FLRS_HOST:-flr1.eduroam.org}"
    export EDUROAM_FLRS_PORT="${EDUROAM_FLRS_PORT:-2083}"
    export EDUROAM_SHARED_SECRET="${EDUROAM_SHARED_SECRET:?EDUROAM_SHARED_SECRET must be set in eduroam mode}"
    
    # RadSec TLS configuration for FLRS connection
    export EDUROAM_RADSEC_TLS="coa_server = no
    require_message_authenticator = yes
    tls {
        ca_file = /etc/raddb/certs/ca.pem
        certificate_file = /etc/raddb/certs/client.pem
        private_key_file = /etc/raddb/certs/client.key
        dh_file = /etc/raddb/certs/dh
        cipher_list = \"HIGH\"
        tls_min_version = \"1.2\"
    }"
    
    # eduroam users and clients from files or env
    if [ -f "/radius-config/eduroam-users.conf" ]; then
        export EDUROAM_USERS="$(cat /radius-config/eduroam-users.conf)"
    else
        # Demo eduroam users for testing
        export EDUROAM_USERS="testuser@${EDUROAM_REALM} Cleartext-Password := \"eduroam123\"
    Reply-Message := \"Welcome to ${EDUROAM_INSTITUTION} eduroam\""
    fi
    
    if [ -f "/radius-config/eduroam-institutional-clients.conf" ]; then
        export EDUROAM_INSTITUTIONAL_CLIENTS="$(cat /radius-config/eduroam-institutional-clients.conf)"
    else
        export EDUROAM_INSTITUTIONAL_CLIENTS=""
    fi
    
    if [ -f "/radius-config/eduroam-sp-clients.conf" ]; then
        export EDUROAM_SP_CLIENTS="$(cat /radius-config/eduroam-sp-clients.conf)"
    else
        export EDUROAM_SP_CLIENTS=""
    fi
    
    # Enable RadSec
    export ENABLE_RADSEC=true
    export DEMO_USERS=""
    export PRODUCTION_USERS=""
    export PRODUCTION_CLIENTS=""
    export TEST_NETWORK_CIDR=""
    
else
    # Production mode
    export RADIUS_NAME="${RADIUS_NAME:-radius-production}"
    export LOG_DESTINATION="${LOG_DESTINATION:-syslog}"
    export LOG_AUTH="${LOG_AUTH:-no}"
    export LOG_AUTH_BADPASS="${LOG_AUTH_BADPASS:-no}"
    export LOG_AUTH_GOODPASS="${LOG_AUTH_GOODPASS:-no}"
    export DEFAULT_EAP_TYPE="${DEFAULT_EAP_TYPE:-peap}"
    export TEST_NETWORK_CIDR="${TEST_NETWORK_CIDR:-}"
    export DEMO_USERS=""
    export RADIUS_SECRET="${RADIUS_SECRET:?RADIUS_SECRET must be set in production mode}"
    
    # Production users from file or env
    if [ -f "/radius-config/production-users.conf" ]; then
        export PRODUCTION_USERS="$(cat /radius-config/production-users.conf)"
    else
        export PRODUCTION_USERS=""
    fi
    
    if [ -f "/radius-config/production-clients.conf" ]; then
        export PRODUCTION_CLIENTS="$(cat /radius-config/production-clients.conf)"
    else
        export PRODUCTION_CLIENTS=""
    fi
fi

# RadSec configuration
if [ "${ENABLE_RADSEC}" = "true" ]; then
    export RADSEC_PORT="${RADSEC_PORT:-2083}"
    export RADSEC_VERIFY_CLIENT="require_client_cert = yes"
    export RADSEC_CLIENTS="    client radsec_clients {
        ipaddr = 0.0.0.0/0
        proto = tls
        secret = radsec
    }"
else
    export RADSEC_CLIENTS=""
    export RADSEC_VERIFY_CLIENT=""
fi

# Process all templates
if [ -d "$TEMPLATE_DIR" ]; then
    echo "Processing configuration templates..."
    
    # Backup original files if they exist
    [ -f "$RADIUS_CONFIG_DIR/clients.conf" ] && cp "$RADIUS_CONFIG_DIR/clients.conf" "$RADIUS_CONFIG_DIR/clients.conf.backup"
    
    # Common templates
    process_template "$TEMPLATE_DIR/eap.conf.template" "$RADIUS_CONFIG_DIR/mods-available/eap"
    
    # Mode-specific templates
    if [ "$MODE" = "eduroam" ]; then
        # eduroam mode uses special templates
        process_template "$TEMPLATE_DIR/proxy.conf.template" "$RADIUS_CONFIG_DIR/proxy.conf"
        process_template "$TEMPLATE_DIR/clients-eduroam.conf.template" "$RADIUS_CONFIG_DIR/clients.conf"
        process_template "$TEMPLATE_DIR/users-eduroam.template" "$RADIUS_CONFIG_DIR/mods-config/files/authorize"
    else
        # Demo/production modes use standard templates
        process_template "$TEMPLATE_DIR/clients.conf.template" "$RADIUS_CONFIG_DIR/clients.conf"
        process_template "$TEMPLATE_DIR/users.template" "$RADIUS_CONFIG_DIR/mods-config/files/authorize"
    fi
    
    
    if [ "${ENABLE_RADSEC}" = "true" ]; then
        process_template "$TEMPLATE_DIR/radsec.conf.template" "$RADIUS_CONFIG_DIR/sites-available/radsec"
        ln -sf ../sites-available/radsec "$RADIUS_CONFIG_DIR/sites-enabled/radsec"
    fi
    
    # Process enterprise integration templates if they exist
    if [ -f "$TEMPLATE_DIR/ldap.conf.template" ]; then
        echo "Configuring LDAP integration..."
        process_template "$TEMPLATE_DIR/ldap.conf.template" "$RADIUS_CONFIG_DIR/mods-available/ldap"
        # Enable LDAP module if LDAP_SERVER is set
        if [ -n "${LDAP_SERVER}" ]; then
            ln -sf ../mods-available/ldap "$RADIUS_CONFIG_DIR/mods-enabled/ldap"
            echo "LDAP module enabled"
        fi
    fi
    
    if [ -f "$TEMPLATE_DIR/eduroam-policy.conf.template" ]; then
        echo "Configuring eduroam compliance policies..."
        process_template "$TEMPLATE_DIR/eduroam-policy.conf.template" "$RADIUS_CONFIG_DIR/policy.d/eduroam"
    fi
    
    if [ -f "$TEMPLATE_DIR/logging.conf.template" ]; then
        echo "Configuring logging..."
        process_template "$TEMPLATE_DIR/logging.conf.template" "$RADIUS_CONFIG_DIR/mods-available/linelog"
    fi
fi

# Configure Kerberos if enabled
if [ -n "${KRB5_REALM}" ]; then
    echo "Configuring Kerberos authentication..."
    
    # Enable Kerberos module
    if [ -f "$RADIUS_CONFIG_DIR/mods-available/krb5" ]; then
        ln -sf ../mods-available/krb5 "$RADIUS_CONFIG_DIR/mods-enabled/krb5"
        echo "Kerberos module enabled for realm: ${KRB5_REALM}"
    fi
    
    # Create krb5.conf if KDC is specified
    if [ -n "${KRB5_KDC}" ] && [ ! -f "/etc/krb5.conf" ]; then
        cat > /etc/krb5.conf <<EOF
[libdefaults]
    default_realm = ${KRB5_REALM}
    dns_lookup_realm = false
    dns_lookup_kdc = false
    ticket_lifetime = 24h
    renew_lifetime = 7d
    forwardable = true

[realms]
    ${KRB5_REALM} = {
        kdc = ${KRB5_KDC}
        admin_server = ${KRB5_ADMIN_SERVER:-${KRB5_KDC}}
    }

[domain_realm]
    .${KRB5_REALM,,} = ${KRB5_REALM}
    ${KRB5_REALM,,} = ${KRB5_REALM}
EOF
        echo "Created /etc/krb5.conf for realm ${KRB5_REALM}"
    fi
fi

# Configure rsyslog if syslog server is specified
if [ -n "${SYSLOG_SERVER}" ]; then
    echo "Configuring rsyslog forwarding to ${SYSLOG_SERVER}..."
    
    # Start rsyslogd in background
    rsyslogd
    
    # Configure syslog forwarding
    cat > /etc/rsyslog.d/30-radius.conf <<EOF
# Forward RADIUS logs to centralized server
${SYSLOG_FACILITY:-local6}.* @${SYSLOG_SERVER}:${SYSLOG_PORT:-514}

# Local backup
${SYSLOG_FACILITY:-local6}.* /var/log/radius/radius.log
EOF
    
    # Reload rsyslog
    killall -HUP rsyslogd 2>/dev/null || true
    
    echo "Rsyslog configured for forwarding"
fi

# Generate certificates if needed
if [ ! -f "$RADIUS_CONFIG_DIR/certs/server.pem" ]; then
    echo "Generating certificates..."
    cd "$RADIUS_CONFIG_DIR/certs"
    if make all 2>&1; then
        echo "Certificates generated successfully"
    else
        echo "Warning: Certificate generation had issues, but continuing..."
    fi
fi

# Set permissions
chown -R radius:radius "$RADIUS_CONFIG_DIR" 2>/dev/null || true
chmod 640 "$RADIUS_CONFIG_DIR/clients.conf" 2>/dev/null || true

echo "=== Bootstrap Complete ==="
echo "Starting FreeRADIUS..."

# Execute the main command (radiusd or supervisord)
exec "$@"
