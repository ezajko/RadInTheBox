# RadInTheBox - Radius Laboratory

Containerized FreeRADIUS server with configuration management & testing interface

## License

GPL-2.0-or-later

## Author

Ernedin Zajko <ezajko@root.ba>

## Overview

This project provides a complete RADIUS infrastructure solution with three operational modes:

- **Demo Mode**: Pre-configured test environment with sample users and credentials
- **Production Mode**: Customizable RADIUS server for production deployments
- **eduroam Mode**: Pre-configured Identity Provider for eduroam federation integration

The system consists of two containerized services:

1. `radius-stack`: FreeRADIUS server with automated configuration
2. `radius-tester`: Web-based testing interface with EAP method support

## Architecture

### Components

#### FreeRADIUS Server (radius-stack)

- **Base Image**: Alpine Linux
- **FreeRADIUS Version**: 3.0.27
- **Protocols**: RADIUS (UDP), RadSec (RADIUS over TLS/TCP)
- **Ports**: 
  - 1812/udp (RADIUS Authentication)
  - 1813/udp (RADIUS Accounting)
  - 2083/tcp (RadSec)

**Supported EAP Methods**:
- EAP-TTLS (PAP/MSCHAPv2)
- EAP-PEAP (MSCHAPv2)
- EAP-TLS (Certificate-based)

*EAP method selection depends on backend authentication (see LDAP/AD Integration)*

**Configuration Management**:
- Template-based configuration with environment variable substitution
- Automated certificate generation
- Bootstrap script for mode-specific setup

#### Testing Interface (radius-tester)

- **Base Image**: Alpine Linux with Python 3
- **Framework**: Flask web application
- **Testing Tool**: eapol_test (wpa_supplicant)
- **Port**: 5000/tcp (HTTP)

**Features**:
- Web-based EAP testing interface
- Demo user dropdown for quick testing (demo mode)
- Real-time transaction logs
- API endpoints for configuration and demo users

### Container Communication

```
┌─────────────────┐         RADIUS UDP/1812      ┌──────────────────┐
│                 │◄───────────────────────────────│                  │
│  radius-stack   │         Accounting/1813       │  radius-tester   │
│  (FreeRADIUS)   │◄───────────────────────────────│  (Web UI)        │
│                 │         RadSec TCP/2083       │                  │
│                 │◄───────────────────────────────│                  │
└─────────────────┘                               └──────────────────┘
        │                                                  │
        │                                                  │
        └──────────► Shared Certificate Volume ◄──────────┘
                    (radius_certs)
```

## Installation

### Prerequisites

- Podman or Docker
- Python 3 (for local development)
- Make (optional, for automation)

### Quick Start

```bash
# Clone repository
git clone <repository-url>
cd radius/test-ui

# Start in demo mode
make start

# Access web interface
http://localhost:5000
```

### Build Containers

```bash
make build
```

This builds both `radius-stack` and `radius-tester` containers.

## Configuration Modes

### Demo Mode (Default)

Pre-configured testing environment with sample users.

**Environment Variables**:
```bash
RADIUS_MODE=demo
TESTER_MODE=demo
```

**Pre-configured Users**:
- `bob` / `hello` (PEAP, TTLS)
- `steve` / `hello` (PEAP, TTLS)
- `alice@demo.local` (EAP-TLS with certificates)

**Start Command**:
```bash
make start
# or
RADIUS_MODE=demo TESTER_MODE=demo podman-compose up -d
```

**Features**:
- Auto-configured test network (10.89.0.0/24)
- Shared secret: `testing123`
- Demo user dropdown in web interface
- Verbose logging enabled

### Production Mode

Customizable RADIUS server for production deployments.

**Required Environment Variables**:
```bash
RADIUS_MODE=production
RADIUS_SECRET=<your-secret>
```

**Optional Configuration**:
```bash
RADIUS_SERVER=<server-address>
RADIUS_PORT=1812
LOG_DESTINATION=syslog
LOG_AUTH=no
```

**User/Client Configuration**:

Mount configuration files:
```yaml
services:
  radius-stack:
    volumes:
      - ./config/production-users.conf:/radius-config/production-users.conf
      - ./config/production-clients.conf:/radius-config/production-clients.conf
```

**Start Command**:
```bash
RADIUS_MODE=production RADIUS_SECRET=mysecret make start-prod
```

**Production Web UI Deployment**:

For production, nginx reverse proxy is required for HTTPS access to web UI. See [Production Deployment with nginx Reverse Proxy](#production-deployment-with-nginx-reverse-proxy) section for complete setup including Let's Encrypt SSL certificates.

### eduroam Mode

Pre-configured Identity Provider for eduroam federation.

**Required Environment Variables**:
```bash
RADIUS_MODE=eduroam
EDUROAM_REALM=example.edu
EDUROAM_INSTITUTION="Example University"
EDUROAM_SHARED_SECRET=<secret>
```

**Optional Environment Variables**:
```bash
EDUROAM_FLRS_HOST=flr1.eduroam.org  # Federation-Level RADIUS Server
EDUROAM_FLRS_PORT=2083              # RadSec port
```

**Architecture**:

```
                    ┌────────────────────────────┐
                    │   eduroam FLRS             │
                    │   (flr1.eduroam.org:2083)  │
                    └────────────┬───────────────┘
                                 │ RadSec/TLS
                                 │
    ┌────────────────────────────┼────────────────────────────┐
    │                            │                            │
    │  Institutional RADIUS IDP  │                            │
    │  (radius-stack)            │                            │
    │                            │                            │
    │  ┌─────────────────────────▼───────────────┐           │
    │  │  Realm Filtering & Proxy                │           │
    │  │                                          │           │
    │  │  • example.edu → Local Authentication   │           │
    │  │  • *.* (other) → Proxy to FLRS          │           │
    │  └──────────────────────────────────────────┘           │
    │                                                          │
    │  ┌──────────────────────────────────────────┐           │
    │  │  Local User Database                     │           │
    │  │  • testuser@example.edu                  │           │
    │  └──────────────────────────────────────────┘           │
    │                                                          │
    └──────────────────────────────────────────────────────────┘
                      │                    │
                      │ RADIUS             │ RADIUS
                      │                    │
           ┌──────────▼─────┐    ┌────────▼─────────┐
           │  Campus        │    │  eduroam SP      │
           │  Access Points │    │  Visiting Sites  │
           └────────────────┘    └──────────────────┘
```

**Configuration Files**:

Institutional users (`eduroam-users.conf`):
```
user1@example.edu Cleartext-Password := "password1"
    Reply-Message := "Welcome to Example University eduroam"

user2@example.edu Cleartext-Password := "password2"
    Reply-Message := "Welcome to Example University eduroam"
```

Institutional clients (`eduroam-institutional-clients.conf`):
```
client campus_aps {
    ipaddr = 192.168.1.0/24
    secret = <shared-secret>
    shortname = campus-aps
    nas_type = other
}
```

eduroam SP clients (`eduroam-sp-clients.conf`):
```
client eduroam_sp_site1 {
    ipaddr = 10.0.0.0/8
    secret = <shared-secret>
    shortname = eduroam-sp
}
```

**Start Command**:
```bash
RADIUS_MODE=eduroam \
EDUROAM_REALM=example.edu \
EDUROAM_INSTITUTION="Example University" \
EDUROAM_SHARED_SECRET=mysecret \
podman-compose up -d
```

**Mount Configuration**:
```yaml
services:
  radius-stack:
    volumes:
      - ./config/eduroam-users.conf:/radius-config/eduroam-users.conf
      - ./config/eduroam-institutional-clients.conf:/radius-config/eduroam-institutional-clients.conf
      - ./config/eduroam-sp-clients.conf:/radius-config/eduroam-sp-clients.conf
    environment:
      - RADIUS_MODE=eduroam
      - EDUROAM_REALM=example.edu
      - EDUROAM_INSTITUTION=Example University
      - EDUROAM_SHARED_SECRET=secret
```

## Enterprise Integration

### LDAP/Active Directory Authentication

Integrate RADIUS with existing user directories instead of flat files.

**Supported Backends**:
- OpenLDAP
- Microsoft Active Directory
- FreeIPA
- 389 Directory Server

**Configuration** (`radius-config/ldap.conf.template`):

```bash
# LDAP Server Configuration
LDAP_SERVER=ldap.example.edu
LDAP_PORT=389
LDAP_BIND_DN="cn=radiusbind,ou=services,dc=example,dc=edu"
LDAP_BIND_PASSWORD=secret
LDAP_BASE_DN="dc=example,dc=edu"
LDAP_USER_BASE_DN="ou=people,dc=example,dc=edu"

# For Active Directory
LDAP_FILTER="(sAMAccountName=%{%{Stripped-User-Name}:-%{User-Name}})"

# For OpenLDAP  
LDAP_FILTER="(uid=%{%{Stripped-User-Name}:-%{User-Name}})"

# Enable LDAPS/StartTLS
LDAP_START_TLS=yes
LDAP_CA_FILE=/etc/ssl/certs/ca-certificates.crt
```

**Container Environment**:
```yaml
services:
  radius-stack:
    environment:
      - RADIUS_MODE=eduroam
      - LDAP_SERVER=ldap.example.edu
      - LDAP_BIND_DN=cn=radiusbind,ou=services,dc=example,dc=edu
      - LDAP_BIND_PASSWORD=secret
      - LDAP_BASE_DN=dc=example,dc=edu
```

**Active Directory Example**:
```bash
# AD-specific configuration
LDAP_SERVER=ad.example.edu
LDAP_PORT=3268  # Global Catalog port
LDAP_BIND_DN="CN=RADIUS Service,OU=Service Accounts,DC=example,DC=edu"
LDAP_FILTER="(sAMAccountName=%{%{Stripped-User-Name}:-%{User-Name}})"
LDAP_USER_BASE_DN="DC=example,DC=edu"

# Group membership filtering
LDAP_GROUP_FILTER="(objectClass=group)"
LDAP_ACCESS_ATTRIBUTE=memberOf
```

**Connection Pooling**:
```bash
LDAP_POOL_START=5
LDAP_POOL_MIN=5
LDAP_POOL_MAX=32
LDAP_POOL_SPARE=10
```

**Testing LDAP Integration**:
```bash
# Test LDAP bind
podman exec radius-stack ldapsearch -x -H ldap://ldap.example.edu \
  -D "cn=radiusbind,ou=services,dc=example,dc=edu" \
  -w secret \
  -b "dc=example,dc=edu" \
  "(uid=testuser)"

# Test RADIUS authentication with LDAP
# EAP method depends on LDAP password storage - see below
echo "user@example.edu" | podman exec -i radius-tester \
  eapol_test -c /tmp/ttls-pap.conf -a radius-stack -s testing123
```

**EAP Method Selection for LDAP/AD**:

Choose authentication method based on your directory backend:

| Backend | Password/Auth Method | Recommended Approach | EAP Method |
|---------|---------------------|----------------------|------------|
| **Active Directory** | Kerberos KDC | **Kerberos + LDAP** | PEAP or TTLS | 
| **Active Directory** | NT hash (fallback) | LDAP bind | PEAP-MSCHAPv2 |
| **OpenLDAP** | `{SSHA}`, `{MD5}`, `{CRYPT}` | LDAP bind | TTLS-PAP |
| **FreeIPA** | Kerberos + LDAP | Kerberos + LDAP | PEAP or TTLS |
| **Samba LDAP** | `sambaNTPassword` | LDAP bind | PEAP-MSCHAPv2 |

**Recommended: Kerberos for AD and FreeIPA**
- Use Kerberos for authentication (primary)
- Use LDAP for authorization (user attributes, groups)
- Superior security and performance

**OpenLDAP (Standard) - Use TTLS-PAP**:

```bash
# Default EAP type for OpenLDAP
DEFAULT_EAP_TYPE=ttls

# LDAP password format
userPassword: {SSHA}base64hash
```

**Why TTLS-PAP for OpenLDAP?**
- OpenLDAP stores hashed passwords (`{SSHA}`, `{MD5}`, etc.)
- LDAP bind operation: server receives cleartext, hashes it, compares with stored hash
- PAP provides cleartext password to LDAP module → LDAP can perform bind
- PEAP/MS-CHAPv2 provides NT hash → incompatible with SSHA/MD5 hashes
- TTLS tunnel protects cleartext password with TLS encryption

**Active Directory - Use Kerberos (Recommended)**:

```bash
# Kerberos is the recommended method for Active Directory
# Use Kerberos for authentication, LDAP for authorization

# Kerberos configuration
KRB5_REALM=EXAMPLE.EDU
KRB5_KDC=dc1.example.edu
KRB5_ADMIN_SERVER=dc1.example.edu

# LDAP for user attributes (authorization)
LDAP_SERVER=dc1.example.edu
LDAP_PORT=3268  # Global Catalog
LDAP_BASE_DN="DC=example,DC=edu"
```

**Why Kerberos for Active Directory?**
- AD is a native Kerberos KDC (Key Distribution Center)
- Direct Kerberos ticket exchange - no password/hash transmission
- Superior security model - mutual authentication
- More efficient - less LDAP server load
- **Best practice for AD environments**

**Architecture: Kerberos + LDAP**:
```
User → RADIUS → Kerberos (AD) → Authentication ✓
              ↓
              → LDAP (AD)     → User Attributes (groups, etc.)
```

**Kerberos Configuration** (`/etc/krb5.conf`):
```ini
[libdefaults]
    default_realm = EXAMPLE.EDU
    dns_lookup_realm = false
    dns_lookup_kdc = false
    ticket_lifetime = 24h
    renew_lifetime = 7d
    forwardable = true

[realms]
    EXAMPLE.EDU = {
        kdc = dc1.example.edu
        kdc = dc2.example.edu
        admin_server = dc1.example.edu
        default_domain = example.edu
    }

[domain_realm]
    .example.edu = EXAMPLE.EDU
    example.edu = EXAMPLE.EDU
```

**FreeRADIUS Kerberos Module**:
```
# In /etc/raddb/mods-enabled/krb5
krb5 {
    keytab = /etc/raddb/radiusd.keytab
    service_principal = "radius/radius.example.edu@EXAMPLE.EDU"
}
```

**Create Service Principal on AD**:
```powershell
# On AD Domain Controller
New-ADUser -Name "RADIUS Service" -SamAccountName "radius-svc" -ServicePrincipalName "radius/radius.example.edu"

# Generate keytab
ktpass -princ radius/radius.example.edu@EXAMPLE.EDU \
       -mapuser radius-svc@example.edu \
       -pass Password123! \
       -out radiusd.keytab \
       -crypto AES256-SHA1
```

**Test Kerberos**:
```bash
# Test Kerberos authentication
kinit user@EXAMPLE.EDU

# Verify ticket
klist

# Test with RADIUS
eapol_test -c peap.conf -a radius-stack -s testing123
```

**Alternative: PEAP with LDAP bind (if Kerberos not available)**:

```bash
# For Active Directory without Kerberos setup, PEAP works
DEFAULT_EAP_TYPE=peap

# AD configuration
LDAP_FILTER="(sAMAccountName=%{%{Stripped-User-Name}:-%{User-Name}})"
```

**Why PEAP works with AD LDAP?**
- AD internally stores NT hash (`unicodePwd` attribute)
- PEAP/MS-CHAPv2 uses NT hash → compatible with AD
- No need for cleartext password transmission to LDAP
- Good fallback if Kerberos is not configured

**Samba LDAP with NT Password - Use PEAP**:

```bash
# FreeRADIUS LDAP configuration for Samba schema
LDAP_FILTER="(uid=%{%{Stripped-User-Name}:-%{User-Name}})"

# Map NT password attribute
# In FreeRADIUS ldap module:
# update {
#     control:NT-Password := 'sambaNTPassword'
# }
```

**eapol_test configuration examples**:

TTLS-PAP (for OpenLDAP):
```
network={
    ssid="eduroam"
    key_mgmt=WPA-EAP
    eap=TTLS
    identity="user@example.edu"
    anonymous_identity="anonymous@example.edu"
    password="userpassword"
    phase2="auth=PAP"
    ca_cert="/shared-certs/ca.pem"
}
```

PEAP-MSCHAPv2 (for Active Directory):
```
network={
    ssid="eduroam"
    key_mgmt=WPA-EAP
    eap=PEAP
    identity="user@example.edu"
    anonymous_identity="anonymous@example.edu"
    password="userpassword"
    phase2="auth=MSCHAPV2"
    ca_cert="/shared-certs/ca.pem"
}
```

**Kerberos Integration**:

**Recommended for**:
- Active Directory environments
- FreeIPA deployments
- MIT Kerberos with LDAP

**Configuration** (see Active Directory section above for details):

```bash
# Environment variables
KRB5_REALM=EXAMPLE.EDU
KRB5_KDC=kdc.example.edu
KRB5_ADMIN_SERVER=admin.example.edu

# Service principal for RADIUS
RADIUS_SERVICE_PRINCIPAL=radius/radius.example.edu@EXAMPLE.EDU
RADIUS_KEYTAB=/etc/raddb/radiusd.keytab
```

**Container Setup**:
```yaml
services:
  radius-stack:
    environment:
      - RADIUS_MODE=production
      - KRB5_REALM=EXAMPLE.EDU
      - KRB5_KDC=dc1.example.edu
      - LDAP_SERVER=dc1.example.edu
      - LDAP_BASE_DN=DC=example,DC=edu
    volumes:
      - ./krb5.conf:/etc/krb5.conf:ro
      - ./radiusd.keytab:/etc/raddb/radiusd.keytab:ro
```

**Best Practices**:
1. Use Kerberos for **authentication** (password verification)
2. Use LDAP for **authorization** (groups, attributes)
3. Keep keytab secure (mode 600, root-only)
4. Use AES256 encryption
5. Regular keytab rotation
6. Monitor Kerberos ticket expiration

### eduroam Compliance Configuration

Complete eduroam compliance with Operator-Name, CUI, and attribute filtering.

**Compliance Features**:
1. **Operator-Name (RFC 5580)** - Required by eduroam policy
2. **Chargeable-User-Identity (CUI)** - Privacy protection
3. **Attribute Filtering** - Prevent information leakage
4. **VLAN Assignment** - Network segmentation
5. **Access Policies** - Local vs. visiting users

**Configuration** (`radius-config/eduroam-policy.conf.template`):

```bash
# Operator Name configuration
EDUROAM_REALM=example.edu
EDUROAM_OPERATOR_NAME="1${EDUROAM_REALM}"

# VLAN assignment
EDUROAM_LOCAL_VLAN=10      # VLAN for local users
EDUROAM_VISITOR_VLAN=20    # VLAN for visiting eduroam users

# Privacy mode (GDPR compliance)
EDUROAM_PRIVACY_MODE=true
```

**Features Enabled**:

1. **Operator-Name Insertion**:
   - Automatically adds `Operator-Name` attribute
   - Format: `1example.edu` (RFC 5580 type 1)
   - Required for eduroam federation

2. **Chargeable-User-Identity (CUI)**:
   - Pseudonymous user identifier
   - Preserves privacy across federation
   - SHA-256 hash of User-Name + NAS-IP-Address

3. **Calling-Station-Id Normalization**:
   - Standardizes MAC address format
   - Lowercase with colons (`aa:bb:cc:dd:ee:ff`)

4. **Attribute Filtering**:
   - Prevents sensitive institutional data leakage
   - Only forwards required eduroam attributes
   - Separate filters for authentication and accounting

5. **VLAN Assignment**:
   - Automatic VLAN based on user realm
   - Local users: `EDUROAM_LOCAL_VLAN`
   - Visiting users: `EDUROAM_VISITOR_VLAN`

6. **Security Policies**:
   - Reject weak EAP methods
   - Only allow PEAP, TTLS, TLS
   - Privacy logging for GDPR

**eduroam Compliance Checklist**:

- [x] Operator-Name attribute (RFC 5580)
- [x] Chargeable-User-Identity (CUI)
- [x] Attribute filtering (authorization/accounting)
- [x] RadSec support (RADIUS over TLS)
- [x] EAP-PEAP/TTLS/TLS only
- [x] Local realm authentication
- [x] Proxy to FLRS for other realms
- [x] MAC address normalization
- [x] Privacy-preserving logging

**Testing Compliance**:
```bash
# Test Operator-Name insertion
radtest user@example.edu password radius-stack 0 testing123

# Verify CUI generation
eapol_test -c peap.conf -a radius-stack -s testing123 | grep Chargeable

# Test realm routing
# Local realm (should authenticate locally)
eapol_test -c test-local.conf -a radius-stack -s testing123

# External realm (should proxy to FLRS)
eapol_test -c test-external.conf -a radius-stack -s testing123
```

## Log Aggregation and Monitoring

### Syslog Integration

Forward RADIUS logs to centralized logging infrastructure.

**Configuration** (`radius-config/logging.conf.template`):

```bash
# Syslog server
SYSLOG_SERVER=syslog.example.edu
SYSLOG_PORT=514
SYSLOG_FACILITY=local6

# Enable structured logging
LOG_AUTH=yes
LOG_AUTH_BADPASS=yes
LOG_AUTH_GOODPASS=yes
LOG_STRIP_PASSWORDS=yes  # GDPR compliance
```

**rsyslog Configuration** (`rsyslog-radius.conf`):

Place in `/etc/rsyslog.d/30-radius.conf` on host:

```bash
# Forward RADIUS logs to centralized server
local6.* @syslog.example.edu:514

# Or use TCP with TLS
local6.* @@(o)syslog.example.edu:6514

# Local backup
local6.* /var/log/radius/radius.log
```

**Log Format**:

Structured logs for easy parsing:
```
timestamp=2026-02-02T20:00:00Z,username=user@example.edu,realm=example.edu,nas_ip=192.168.1.1,eap_type=PEAP,result=Access-Accept
```

**Log Types**:
1. **Authentication Logs** - `/var/log/radius/auth.log`
2. **Accounting Logs** - `/var/log/radius/acct.log`
3. **Security Events** - `/var/log/radius/security.log`

**ELK Stack Integration**:

logstash filter for RADIUS logs:
```ruby
filter {
  if [type] == "radius" {
    kv {
      field_split => ","
      value_split => "="
    }
    
    date {
      match => [ "timestamp", "ISO8601" ]
    }
  }
}
```

**Prometheus Metrics** (optional):

Enable RADIUS metrics exporter:
```bash
# Install radius_exporter
# Expose metrics on :9180
PROMETHEUS_ENABLED=true
PROMETHEUS_PORT=9180
```

## Kubernetes Deployment

For multi-site SaaS deployments, see [k8s/README.md](k8s/README.md).

**Quick Start**:
```bash
# Deploy to Kubernetes
kubectl apply -f k8s/

# Check status
kubectl get pods -n radius

# Access web UI
kubectl port-forward -n radius svc/radius-tester 5000:5000
```

**Features**:
- High Availability (2+ replicas)
- Auto-scaling (HPA)
- Automatic Let's Encrypt SSL
- LoadBalancer for RADIUS UDP/TCP
- Multi-site isolation
- Resource quotas

## Environment Variable Reference

### Common Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `RADIUS_MODE` | Operational mode | `demo` |
| `RADIUS_SERVER` | RADIUS server hostname | `radius-stack` |
| `RADIUS_PORT` | RADIUS server port | `1812` |
| `RADIUS_SECRET` | RADIUS shared secret | Mode-dependent |
| `RADIUS_DEBUG` | Enable debug logging | `no` |

### Demo Mode Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `TESTER_MODE` | Tester interface mode | `demo` |
| `TEST_NETWORK_CIDR` | Test network CIDR | `10.89.0.0/24` |
| `RADIUS_SECRET` | Shared secret | `testing123` |

### eduroam Mode Variables

| Variable | Description | Required |
|----------|-------------|----------|
| `EDUROAM_REALM` | Institutional realm | Yes |
| `EDUROAM_INSTITUTION` | Institution name | Yes |
| `EDUROAM_SHARED_SECRET` | Shared secret | Yes |
| `EDUROAM_FLRS_HOST` | FLRS hostname | No (default: `flr1.eduroam.org`) |
| `EDUROAM_FLRS_PORT` | FLRS port | No (default: `2083`) |

### Tester Interface Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `TESTER_MODE` | Interface mode | `demo` |
| `APP_TITLE` | Application title | Mode-dependent |
| `SHOW_LOGS` | Display transaction logs | `true` |
| `SHOW_CONNECTION_TAB` | Show connection settings | `true` (demo) |
| `ALLOWED_EAP_METHODS` | Comma-separated EAP methods | `PEAP,TTLS,TLS` |

## Makefile Commands

### Container Management

```bash
make build          # Build container images
make start          # Start in demo mode
make start-prod     # Start in production mode
make stop           # Stop containers
make restart        # Restart containers
make logs           # View container logs
make clean          # Remove containers and volumes
```

### Testing

```bash
make test-peap      # Quick PEAP authentication test (bob/hello)
make test-ttls      # Quick TTLS authentication test (bob/hello)
make test-tls       # Quick EAP-TLS authentication test (alice)
make test-all       # Run all authentication tests
```

### Configuration

```bash
make show-config    # Display current RADIUS configuration
make reload-radius  # Reload RADIUS configuration
make regen-certs    # Regenerate certificates
```

### Shell Access

```bash
make shell-radius   # Open shell in radius-stack container
make shell-tester   # Open shell in radius-tester container
```

## API Reference

### GET /api/config

Returns UI configuration based on current mode.

**Response**:
```json
{
  "mode": "demo",
  "app_title": "RADIUS Lab & Tester",
  "button_text": "Run Test",
  "show_logs": true,
  "show_connection_tab": true,
  "allowed_eap_methods": ["PEAP", "TTLS", "TLS"]
}
```

### GET /api/demo-users

Returns pre-configured demo users (demo mode only).

**Response**:
```json
{
  "test_users": [
    {
      "id": "bob_peap",
      "label": "bob (PEAP)",
      "eap_type": "PEAP",
      "username": "bob",
      "password": "hello",
      "phase2": "autheap=MSCHAPV2",
      "anonymous_identity": "anonymous"
    }
  ]
}
```

**Error Response** (production mode):
```json
{
  "error": "Not available in production mode"
}
```

## Certificate Management

### Auto-Generation

Certificates are automatically generated on first startup if not present:

- CA certificate and key
- Server certificate and key
- Client certificate and key (for EAP-TLS)
- Diffie-Hellman parameters

### Manual Generation

```bash
# Inside radius-stack container
cd /etc/raddb/certs
make all
```

### Certificate Locations

| Certificate | Path |
|-------------|------|
| CA Certificate | `/etc/raddb/certs/ca.pem` |
| CA Key | `/etc/raddb/certs/ca.key` |
| Server Certificate | `/etc/raddb/certs/server.pem` |
| Server Key | `/etc/raddb/certs/server.key` |
| Client Certificate | `/etc/raddb/certs/client.pem` |
| Client Key | `/etc/raddb/certs/client.key` |
| DH Parameters | `/etc/raddb/certs/dh` |

### Shared Certificates

Certificates are shared between `radius-stack` and `radius-tester` via a named volume:

```yaml
volumes:
  radius_certs:

services:
  radius-stack:
    volumes:
      - radius_certs:/etc/raddb/certs
  
  radius-tester:
    volumes:
      - radius_certs:/shared-certs:ro
```

### Let's Encrypt Certificates (Production)

For production deployments, use Let's Encrypt certificates instead of self-signed certificates.

**Quick Setup with Helper Script**:
```bash
# DNS-01 challenge (recommended)
./letsencrypt-setup.sh -d radius.example.edu -p cloudflare -t your-api-token

# HTTP-01 challenge
./letsencrypt-setup.sh -d radius.example.edu -m http-01

# View all options
./letsencrypt-setup.sh -h
```

#### Method 1: DNS-01 Challenge (Recommended)

DNS-01 challenge is recommended for RADIUS servers as it does not require HTTP/HTTPS ports.

**Prerequisites**:
- DNS provider with API support (Cloudflare, Route53, etc.)
- certbot with DNS plugin installed on host system

**Installation** (example for Cloudflare):
```bash
# On host system
sudo apt install certbot python3-certbot-dns-cloudflare

# Create API token file
cat > /root/.secrets/cloudflare.ini <<EOF
dns_cloudflare_api_token = your-api-token-here
EOF

chmod 600 /root/.secrets/cloudflare.ini
```

**Obtain Certificate**:
```bash
# On host system
sudo certbot certonly \
  --dns-cloudflare \
  --dns-cloudflare-credentials /root/.secrets/cloudflare.ini \
  -d radius.example.edu \
  --preferred-challenges dns-01
```

**Certificate Locations** (host system):
- Certificate: `/etc/letsencrypt/live/radius.example.edu/fullchain.pem`
- Private Key: `/etc/letsencrypt/live/radius.example.edu/privkey.pem`
- CA Chain: `/etc/letsencrypt/live/radius.example.edu/chain.pem`

**Mount in Container**:

Edit `container-compose.yml`:
```yaml
services:
  radius-stack:
    volumes:
      - /etc/letsencrypt/live/radius.example.edu:/etc/raddb/certs/letsencrypt:ro
    environment:
      - USE_LETSENCRYPT=true
      - LETSENCRYPT_DOMAIN=radius.example.edu
```

**Update EAP Configuration**:

Modify `radius-config/eap.conf.template`:
```
tls-config tls-common {
    # Let's Encrypt certificates
    private_key_file = /etc/raddb/certs/letsencrypt/privkey.pem
    certificate_file = /etc/raddb/certs/letsencrypt/fullchain.pem
    ca_file = /etc/raddb/certs/letsencrypt/chain.pem
    
    dh_file = /etc/raddb/certs/dh
    cipher_list = "HIGH"
    cipher_server_preference = no
    tls_min_version = "1.2"
}
```

**Auto-Renewal Setup**:

Create renewal hook (`/etc/letsencrypt/renewal-hooks/deploy/radius-reload.sh`):
```bash
#!/bin/bash
# Reload RADIUS after certificate renewal

# Restart RADIUS container
podman exec radius-stack supervisorctl restart freeradius

# Or full container restart
# podman restart radius-stack

logger "RADIUS certificates renewed and service reloaded"
```

Make executable:
```bash
chmod +x /etc/letsencrypt/renewal-hooks/deploy/radius-reload.sh
```

Test renewal:
```bash
sudo certbot renew --dry-run
```

#### Method 2: Standalone HTTP Challenge

If DNS challenge is not available and port 80 is accessible:

```bash
# Stop web services temporarily
sudo systemctl stop nginx

# Obtain certificate
sudo certbot certonly \
  --standalone \
  --preferred-challenges http \
  -d radius.example.edu

# Restart web services
sudo systemctl start nginx
```

**Note**: This method requires stopping web services during renewal. For automated renewal, use `--pre-hook` and `--post-hook`:

```bash
# Add to certbot renewal configuration
cat >> /etc/letsencrypt/renewal/radius.example.edu.conf <<EOF
pre_hook = systemctl stop nginx
post_hook = systemctl start nginx && podman restart radius-stack
EOF
```

#### Method 3: Webroot Method

If you have a web server running and can place files in webroot:

```bash
sudo certbot certonly \
  --webroot \
  -w /var/www/html \
  -d radius.example.edu
```

#### Complete Production Example

**container-compose.yml** for production with Let's Encrypt:
```yaml
version: '3'

services:
  radius-stack:
    image: localhost/radius-stack:latest
    container_name: radius-stack
    ports:
      - "1812:1812/udp"
      - "1813:1813/udp"
      - "2083:2083/tcp"
    volumes:
      - radius_data:/etc/raddb
      - /etc/letsencrypt/live/radius.example.edu:/etc/raddb/certs/letsencrypt:ro
      - ./config:/radius-config:ro
    environment:
      - RADIUS_MODE=eduroam
      - EDUROAM_REALM=example.edu
      - EDUROAM_INSTITUTION=Example University
      - EDUROAM_SHARED_SECRET=${EDUROAM_SECRET}
      - EDUROAM_FLRS_HOST=flr1.eduroam.org
      - EDUROAM_FLRS_PORT=2083
      - USE_LETSENCRYPT=true
    restart: unless-stopped

volumes:
  radius_data:
```

**Start Command**:
```bash
EDUROAM_SECRET=your-secret podman-compose up -d
```

#### Troubleshooting Let's Encrypt

**Certificate Not Loading**:
```bash
# Verify certificate files are accessible
podman exec radius-stack ls -la /etc/raddb/certs/letsencrypt/

# Check certificate validity
podman exec radius-stack openssl x509 -in /etc/raddb/certs/letsencrypt/fullchain.pem -text -noout

# Verify private key matches
podman exec radius-stack openssl x509 -noout -modulus -in /etc/raddb/certs/letsencrypt/fullchain.pem | openssl md5
podman exec radius-stack openssl rsa -noout -modulus -in /etc/raddb/certs/letsencrypt/privkey.pem | openssl md5
```

**Permission Issues**:
```bash
# Ensure container can read certificates
sudo chmod 755 /etc/letsencrypt/live
sudo chmod 755 /etc/letsencrypt/archive
```

**RadSec Connection Issues**:
```bash
# Test RadSec with Let's Encrypt cert
openssl s_client -connect radius.example.edu:2083 -showcerts

# Verify certificate chain
openssl verify -CAfile /etc/letsencrypt/live/radius.example.edu/chain.pem \
  /etc/letsencrypt/live/radius.example.edu/fullchain.pem
```

#### Certificate Rotation

Let's Encrypt certificates are valid for 90 days. Certbot automatically renews certificates when they have 30 days or less remaining.

**Verify Auto-Renewal**:
```bash
# Check certbot timer (systemd)
sudo systemctl status certbot.timer

# Manual renewal test
sudo certbot renew --dry-run

# Force renewal (for testing)
sudo certbot renew --force-renewal
```

**Monitor Certificate Expiry**:
```bash
# Check certificate expiration date
podman exec radius-stack openssl x509 -in /etc/raddb/certs/letsencrypt/fullchain.pem -noout -enddate
```

#### DNS Providers with Certbot Plugins

| Provider | Plugin Package | Documentation |
|----------|---------------|---------------|
| Cloudflare | `python3-certbot-dns-cloudflare` | https://certbot-dns-cloudflare.readthedocs.io/ |
| Route53 | `python3-certbot-dns-route53` | https://certbot-dns-route53.readthedocs.io/ |
| Google Cloud DNS | `python3-certbot-dns-google` | https://certbot-dns-google.readthedocs.io/ |
| DigitalOcean | `python3-certbot-dns-digitalocean` | https://certbot-dns-digitalocean.readthedocs.io/ |
| OVH | `python3-certbot-dns-ovh` | https://certbot-dns-ovh.readthedocs.io/ |

### Production Deployment with nginx Reverse Proxy

For production deployments, nginx reverse proxy is commonly used for:
- SSL termination for web UI (HTTPS)
- Let's Encrypt certificate management (webroot method)
- Access control and rate limiting
- Static file serving

**Architecture**:
```
                    ┌─────────────────────────────┐
                    │   Internet                  │
                    └──────────┬──────────────────┘
                               │
                   ┌───────────▼──────────────┐
                   │   nginx (Host)           │
                   │   Port 80/443            │
                   │   - SSL termination      │
                   │   - Let's Encrypt        │
                   └───┬──────────────────┬───┘
                       │ HTTP :5000       │ RADIUS/RadSec
                       │                  │ :1812/:1813/:2083
                ┌──────▼─────┐     ┌─────▼──────┐
                │  test-ui   │     │ radius-    │
                │  (Flask)   │     │ stack      │
                └────────────┘     └────────────┘
```

**Setup Steps**:

1. **Install nginx on host**:
```bash
sudo apt install nginx certbot python3-certbot-nginx
```

2. **Create webroot directory**:
```bash
sudo mkdir -p /var/www/letsencrypt
sudo chown www-data:www-data /var/www/letsencrypt
```

3. **Configure nginx** (see `nginx-example.conf`):
```bash
sudo cp nginx-example.conf /etc/nginx/sites-available/radius-ui
sudo ln -s /etc/nginx/sites-available/radius-ui /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
```

4. **Obtain Let's Encrypt certificate with webroot**:
```bash
sudo certbot certonly \
  --webroot \
  -w /var/www/letsencrypt \
  -d radius.example.edu \
  --email admin@example.edu \
  --agree-tos
```

5. **Update container configuration**:

Edit `container-compose.yml`:
```yaml
services:
  radius-stack:
    ports:
      # No need to expose port 5000 if using nginx
      - "127.0.0.1:5000:5000"  # Only localhost
      - "1812:1812/udp"
      - "1813:1813/udp"  
      - "2083:2083/tcp"
    volumes:
      - /etc/letsencrypt/live/radius.example.edu:/etc/raddb/certs/letsencrypt:ro
```

6. **Configure auto-renewal**:

Certbot automatically configures renewal. Verify:
```bash
sudo certbot renew --dry-run
```

Add nginx reload to renewal hook:
```bash
cat | sudo tee /etc/letsencrypt/renewal-hooks/deploy/nginx-reload.sh > /dev/null <<'EOF'
#!/bin/bash
systemctl reload nginx
podman restart radius-stack
logger "SSL certificates renewed, nginx and RADIUS reloaded"
EOF

sudo chmod +x /etc/letsencrypt/renewal-hooks/deploy/nginx-reload.sh
```

**Benefits of nginx integration**:
- Let's Encrypt renewal without downtime
- HTTPS for web UI
- Same certificate for RADIUS and web UI
- Rate limiting and DDoS protection
- Access logs and monitoring

**Without nginx (HTTP-01 standalone)**:

If you don't need reverse proxy, use standalone mode:
```bash
# Stop any service on port 80
sudo ./letsencrypt-setup.sh -d radius.example.edu -m http-01

# Certbot will temporarily start web server on port 80
# After obtaining certificate, mount it in container
```

**Note**: Port 80 (HTTP) or port 443 (HTTPS) is only needed for Let's Encrypt challenge validation. RADIUS protocols (UDP 1812/1813, TCP 2083) work independently.

**Important**: For production web UI access, nginx (or similar reverse proxy) is required regardless of Let's Encrypt. The webroot method is therefore the recommended approach as it integrates seamlessly with existing web infrastructure.

**Certificate Usage**:
- Same certificate used for web UI HTTPS (nginx) and RADIUS EAP-TLS/RadSec
- Single renewal process for all services
- Unified certificate management

## Configuration Templates

Configuration files are generated from templates using environment variable substitution (`envsubst`).

### Template Location

All templates are stored in `/radius-templates/` inside the container and copied from `radius-config/` directory during build.

### Available Templates

| Template | Output | Mode |
|----------|--------|------|
| `clients.conf.template` | `/etc/raddb/clients.conf` | demo, production |
| `users.template` | `/etc/raddb/mods-config/files/authorize` | demo, production |
| `eap.conf.template` | `/etc/raddb/mods-available/eap` | all |
| `radsec.conf.template` | `/etc/raddb/sites-available/radsec` | RadSec enabled |
| `proxy.conf.template` | `/etc/raddb/proxy.conf` | eduroam |
| `clients-eduroam.conf.template` | `/etc/raddb/clients.conf` | eduroam |
| `users-eduroam.template` | `/etc/raddb/mods-config/files/authorize` | eduroam |

### Template Syntax

Templates use shell variable syntax:

```bash
# Simple variable
client test_network {
    ipaddr = ${TEST_NETWORK_CIDR}
    secret = ${RADIUS_SECRET}
}

# Conditional content
${PRODUCTION_CLIENTS}
```

## Troubleshooting

### FreeRADIUS Not Starting

Check logs:
```bash
podman logs radius-stack
```

Common issues:
- Missing required environment variables
- Certificate generation failure
- Port conflicts

### Authentication Failures

Enable verbose logging:
```bash
RADIUS_DEBUG=yes make restart
```

Check authentication logs:
```bash
podman exec radius-stack radiusd -X
```

### Certificate Issues

Regenerate certificates:
```bash
make regen-certs
```

Verify certificate validity:
```bash
podman exec radius-stack openssl x509 -in /etc/raddb/certs/server.pem -text -noout
```

### eduroam Proxy Not Working

Verify FLRS connectivity:
```bash
podman exec radius-stack ping flr1.eduroam.org
```

Check proxy configuration:
```bash
make show-config
```

Test RadSec connection:
```bash
podman exec radius-stack openssl s_client -connect flr1.eduroam.org:2083
```

## Development

### Project Structure

```
.
├── k8s/                        # Kubernetes manifests
│   ├── 00-namespace.yaml
│   ├── 01-configmap.yaml
│   ├── 02-pvc.yaml
│   ├── 03-radius-deployment.yaml
│   ├── 04-radius-service.yaml
│   ├── 05-webui-deployment.yaml
│   ├── 06-ingress.yaml
│   ├── 07-hpa.yaml
│   └── README.md
├── radius-config/              # Configuration templates
│   ├── clients.conf.template
│   ├── users.template
│   ├── eap.conf.template
│   ├── radsec.conf.template
│   ├── proxy.conf.template
│   ├── clients-eduroam.conf.template
│   ├── users-eduroam.template
│   ├── ldap.conf.template
│   ├── eduroam-policy.conf.template
│   └── logging.conf.template
├── templates/                  # Web UI templates
│   └── index.html
├── static/                     # Web UI static assets
│   ├── css/
│   └── js/
├── app.py                      # Flask application
├── config.py                   # Configuration management
├── demo-config.json            # Demo user definitions
├── radius-bootstrap.sh         # Bootstrap script
├── radius-entrypoint.sh        # Legacy entrypoint
├── radius-supervisord.conf     # Supervisor configuration
├── entrypoint.sh               # Tester entrypoint
├── letsencrypt-setup.sh        # Let's Encrypt helper script
├── nginx-example.conf          # nginx reverse proxy config
├── rsyslog-radius.conf         # rsyslog configuration
├── Containerfile.radius        # RADIUS server container
├── Containerfile.tester        # Testing UI container
├── container-compose.yml       # Container orchestration
├── Makefile                    # Development automation
├── requirements.txt            # Python dependencies
├── LICENSE                     # GPL-2.0-or-later
└── README.md                   # This file
```

### Adding New EAP Methods

1. Update `eap.conf.template` with method configuration
2. Add method to `ALLOWED_EAP_METHODS` in web UI
3. Update `app.py` to handle new method parameters
4. Test thoroughly

### Extending eduroam Configuration

1. Add new template variables in `radius-bootstrap.sh`
2. Update `proxy.conf.template` with routing rules
3. Document new variables in this README
4. Test realm filtering and proxying

## Security Considerations

### Production Deployment

- Change default shared secrets
- Use strong passwords for user accounts
- Enable certificate validation for RadSec
- Restrict client IP addresses
- Disable debug logging
- Use syslog for centralized logging
- Implement rate limiting
- Regular security updates

### Certificate Security

- Protect private keys (mode 600)
- Use strong key sizes (2048-bit minimum)
- Regular certificate rotation
- Separate CA for production
- Certificate revocation list (CRL) support

### Network Security

- Firewall rules for RADIUS ports
- VPN for remote RADIUS access
- TLS 1.2+ for RadSec
- Certificate pinning for FLRS

## Performance Tuning

### RADIUS Server

Adjust in configuration:
- `max_requests`: Maximum concurrent requests
- `response_window`: Timeout for proxy responses
- `zombie_period`: Time for dead home servers
- `check_interval`: Status check frequency

### Container Resources

Limit resources in `container-compose.yml`:
```yaml
services:
  radius-stack:
    deploy:
      resources:
        limits:
          cpus: '1.0'
          memory: 512M
```

## Contributing

Contributions are welcome. Please ensure:

- Code follows existing style
- Documentation is updated
- Tests pass
- Commit messages are descriptive

## Support

For issues, questions, or contributions:

- Email: ezajko@root.ba
- License: GPL-2.0-or-later

## Acknowledgments

- FreeRADIUS Project: https://freeradius.org/
- eduroam: https://eduroam.org/
- wpa_supplicant/eapol_test: https://w1.fi/

## References

- FreeRADIUS Documentation: https://wiki.freeradius.org/
- eduroam Technical Documentation: https://wiki.geant.org/display/H2eduroam/
- RFC 2865: Remote Authentication Dial In User Service (RADIUS)
- RFC 3579: RADIUS Support For Extensible Authentication Protocol (EAP)
- RFC 6614: Transport Layer Security (TLS) Encryption for RADIUS
