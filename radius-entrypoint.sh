#!/bin/bash
set -e

RADDB=/etc/raddb
DEFAULTS=/opt/defaults/raddb

echo ">>> RADIUS STACK BOOTSTRAP <<<"

# --- 1. CONFIGURATION CHECK ---
if [ -z "$(ls -A $RADDB)" ] || [ ! -f "$RADDB/radiusd.conf" ]; then
    echo "[!] No configuration found in $RADDB. Initializing DEMO mode..."

    # Restore defaults
    cp -r $DEFAULTS/* $RADDB/

    # Fix permissions
    chown -R root:radius $RADDB

    echo "[+] Default configuration restored."
else
    echo "[i] Configuration found in $RADDB. Running in DEV/PROD mode."
fi

# --- 2. CERTIFICATE AUTO-GENERATION (Demo Mode) ---
# Ako smo u demo modu ili dev modu bez certifikata, generisemo ih
CERTS_DIR=$RADDB/certs
if [ ! -f "$CERTS_DIR/server.pem" ]; then
    echo "[!] No certificates found. Generating Self-Signed PKI..."

    mkdir -p $CERTS_DIR
    cd $CERTS_DIR

    # Generisi CA
    openssl req -new -x509 -keyout ca.key -out ca.pem -days 3650 -nodes \
        -subj "/C=BA/ST=Demo/L=Lab/O=RadInTheBox/CN=RadInTheBox Root CA"

    # Generisi Server
    openssl req -new -out server.csr -keyout server.key -nodes \
        -subj "/C=BA/ST=Demo/L=Lab/O=RadInTheBox/CN=radius.demo.local"
    openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out server.crt -days 365
    # Combine certificate and key into server.pem (required by FreeRADIUS)
    cat server.crt server.key > server.pem

    # Generisi Client (Alice)
    openssl req -new -out client.csr -keyout client.key -nodes \
        -subj "/C=BA/ST=Demo/L=Lab/O=RadInTheBox/CN=alice@demo.local"
    openssl x509 -req -in client.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out client.crt -days 365
    # Combine certificate and key into client.pem
    cat client.crt client.key > client.pem

    # Export za korisnika
    openssl pkcs12 -export -in client.pem -inkey client.key -out client.p12 -passout pass:123456

    # Fix permisije
    chown root:radius *.pem *.key *.p12
    chmod 640 *.pem *.key *.p12

    # Config hack: Osiguraj da EAP modul ne trazi password za private key
    sed -i 's/private_key_password = .*/private_key_password = ""/g' $RADDB/mods-available/eap
    # Linkaj EAP ako nije (Alpine nekad ne linka po defaultu)
    ln -sf ../mods-available/eap $RADDB/mods-enabled/eap 2>/dev/null || true

    echo "[+] PKI Generated. Client P12 password is '123456'."
fi

# --- 3. USER CREATION (Demo Mode) ---
if ! grep -q "dom1.example.org" $RADDB/users 2>/dev/null; then
    echo "[!] Generating demo users for dom1 & dom2..."

    # Generic loop for dom1
    for i in {1..5}; do
        echo "user$i@dom1.example.org Cleartext-Password := \"password\"" >> $RADDB/users
    done

    # Generic loop for dom2
    for i in {1..5}; do
        echo "user$i@dom2.example.org Cleartext-Password := \"secret\"" >> $RADDB/users
    done

    echo "bob Cleartext-Password := \"hello\"" >> $RADDB/users

    echo "[+] Added 10 domain users + 'bob'."
fi

echo ">>> BOOTSTRAP COMPLETE. STARTING SUPERVISOR. <<<"
exec "$@"
