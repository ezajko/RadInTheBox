# Enterprise Integration Package Verification
# Author: Ernedin Zajko <ezajko@root.ba>
# License: GPL-2.0-or-later

This document verifies all packages required for enterprise integration features.

## Installed Packages

### Core RADIUS Packages
- `freeradius` - FreeRADIUS server
- `freeradius-eap` - EAP (TTLS, PEAP, TLS) support
- `freeradius-ldap` - **NEW** LDAP/AD authentication module
- `freeradius-krb5` - **NEW** Kerberos authentication module
- `radsecproxy` - RadSec proxy support

### LDAP Integration
- `openldap-clients` - **NEW** LDAP client tools (ldapsearch, ldapwhoami, etc.)
  - Used for testing LDAP connectivity
  - Debug LDAP queries

### Kerberos Integration
- `krb5` - **NEW** Kerberos client and libraries
- `krb5-libs` - **NEW** Kerberos runtime libraries
  - Used for AD/FreeIPA authentication
  - kinit, klist, kdestroy tools

### Logging and Monitoring
- `rsyslog` - **NEW** Syslog daemon for log aggregation
  - Forward logs to centralized servers
  - Local log backup

### Utilities
- `supervisor` - Process manager for FreeRADIUS
- `openssl` - SSL/TLS and certificate management
- `bash` - Shell for bootstrap scripts
- `gettext` - envsubst for template processing
- `make` - Build tool for certificates
- `curl` - **NEW** HTTP client for health checks
- `ca-certificates` - **NEW** Trusted CA bundle

## Bootstrap Script Enhancements

### LDAP Module Initialization
- Auto-detects `LDAP_SERVER` environment variable
- Processes `ldap.conf.template`
- Enables LDAP module in FreeRADIUS
- Creates symlink: `mods-enabled/ldap -> mods-available/ldap`

### Kerberos Module Initialization
- Auto-detects `KRB5_REALM` environment variable
- Generates `/etc/krb5.conf` if needed
- Enables Kerberos module in FreeRADIUS
- Configures realm and KDC settings

### Rsyslog Configuration
- Auto-detects `SYSLOG_SERVER` environment variable
- Starts rsyslogd daemon
- Configures log forwarding to remote server
- Sets up local log backup

### eduroam Policy Processing
- Processes `eduroam-policy.conf.template`
- Applies compliance policies (Operator-Name, CUI, etc.)
- Configures attribute filtering

### Logging Configuration
- Processes `logging.conf.template`
- Configures linelog module for structured logging
- Supports syslog, files, and custom formats

## Verification Commands

### Verify Package Installation
```bash
# Inside container
podman exec radius-stack sh -c "
  echo 'FreeRADIUS version:' && radiusd -v | head -1
  echo 'LDAP module:' && ls -l /usr/lib/freeradius/rlm_ldap.so
  echo 'Kerberos module:' && ls -l /usr/lib/freeradius/rlm_krb5.so
  echo 'LDAP client:' && ldapsearch -VV 2>&1 | head -1
  echo 'Kerberos client:' && kinit --version 2>&1 | head -1
  echo 'Rsyslog:' && rsyslogd -v | head -1
"
```

### Test LDAP Connectivity
```bash
podman exec radius-stack ldapsearch -x -H ldap://ldap.example.edu \
  -D "cn=admin,dc=example,dc=edu" \
  -w password \
  -b "dc=example,dc=edu" \
  "(uid=testuser)"
```

### Test Kerberos Authentication
```bash
podman exec radius-stack kinit testuser@EXAMPLE.EDU
podman exec radius-stack klist
```

### Verify FreeRADIUS Modules
```bash
podman exec radius-stack sh -c "
  echo '=== Enabled Modules ==='
  ls -1 /etc/raddb/mods-enabled/
"
```

## Environment Variable Triggers

| Feature | Trigger Variable | Action |
|---------|-----------------|--------|
| LDAP | `LDAP_SERVER` | Enable LDAP module, process template |
| Kerberos | `KRB5_REALM` | Enable Kerberos, create krb5.conf |
| Rsyslog | `SYSLOG_SERVER` | Start rsyslog, configure forwarding |
| eduroam Policy | `EDUROAM_REALM` | Process policy templates |

## Testing the Integration

### Full Enterprise Stack Test
```bash
# Build with new packages
make build

# Start with LDAP+Kerberos+Syslog
RADIUS_MODE=production \
LDAP_SERVER=ldap.example.edu \
LDAP_BIND_DN="cn=radius,ou=services,dc=example,dc=edu" \
LDAP_BIND_PASSWORD=secret \
LDAP_BASE_DN="dc=example,dc=edu" \
KRB5_REALM=EXAMPLE.EDU \
KRB5_KDC=dc1.example.edu \
SYSLOG_SERVER=syslog.example.edu \
make start-prod

# Verify modules loaded
make shell-radius
ls -l /etc/raddb/mods-enabled/ | grep -E 'ldap|krb5'
cat /etc/krb5.conf
ps aux | grep rsyslog
```

## Dockerfile Package Summary

**Total Packages**: 21
**New Packages for Enterprise**: 8
- freeradius-ldap
- freeradius-krb5
- openldap-clients
- krb5
- krb5-libs
- rsyslog
- curl
- ca-certificates

**Image Size Impact**: ~30-40MB additional
**Startup Time Impact**: Negligible (<1s)

## Compatibility

- **Alpine Linux**: 3.x
- **FreeRADIUS**: 3.0.27+
- **OpenLDAP**: Compatible with 2.4+
- **Kerberos**: MIT Kerberos 5
- **Active Directory**: 2012 R2 and newer
- **FreeIPA**: 4.x
