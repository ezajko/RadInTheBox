# Kubernetes Multi-Site Deployment Guide
# Author: Ernedin Zajko <ezajko@root.ba>
# License: GPL-2.0-or-later

This guide covers deploying RADIUS infrastructure on Kubernetes for multi-site SaaS deployments.

## Prerequisites

- Kubernetes cluster (1.25+)
- kubectl configured
- Helm 3 (optional, for cert-manager)
- Storage provisioner (for PersistentVolumes)

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     Kubernetes Cluster                      │
│                                                             │
│  ┌───────────────────────────────────────────────────────┐ │
│  │  Ingress (nginx + cert-manager)                       │ │
│  │  - HTTPS termination with Let's Encrypt               │ │
│  └─────────┬─────────────────────────────────────────────┘ │
│            │                                                 │
│  ┌─────────▼─────────────┐       ┌──────────────────────┐  │
│  │  radius-tester        │       │  radius-stack        │  │
│  │  Deployment           │◄──────│  Deployment          │  │
│  │  Replicas: 2-5        │       │  Replicas: 2-10      │  │
│  │  HPA enabled          │       │  HPA enabled         │  │
│  └───────────────────────┘       └──────┬───────────────┘  │
│                                          │                   │
│                      ┌───────────────────┼────────────────┐ │
│                      │  LoadBalancer Services             │ │
│                      │  - UDP 1812/1813 (RADIUS)          │ │
│                      │  - TCP 2083 (RadSec)               │ │
│                      └────────────────────────────────────┘ │
│                                                             │
│  ┌──────────────────────────────────────────────────────┐  │
│  │  Persistent Storage                                  │  │
│  │  - radius-data (10Gi)                                │  │
│  │  - radius-certs (1Gi)                                │  │
│  │  - radius-logs (20Gi)                                │  │
│  └──────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

## Quick Deployment

### 1. Install cert-manager (for Let's Encrypt)

```bash
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml
```

### 2. Update Configuration

Edit `k8s/01-configmap.yaml` with your settings:
```yaml
  EDUROAM_REALM: "your.domain.edu"
  EDUROAM_INSTITUTION: "Your Institution"
  LDAP_SERVER: "ldap.your.domain.edu"
```

Edit `k8s/06-ingress.yaml` with your domain:
```yaml
  - host: radius.your.domain.edu
```

### 3. Deploy

```bash
kubectl apply -f k8s/
```

### 4. Verify Deployment

```bash
# Check pod status
kubectl get pods -n radius

# Check services
kubectl get svc -n radius

# View logs
kubectl logs -n radius -l app=radius-stack
```

## Features

### High Availability
- Multiple RADIUS server replicas (default: 2)
- LoadBalancer with session affinity for UDP
- Automatic failover

### Auto-Scaling
- HorizontalPodAutoscaler for both radius-stack and web UI
- Scales based on CPU/memory usage
- radius-stack: 2-10 replicas
- web UI: 2-5 replicas

### SSL/TLS
- Automatic Let's Encrypt certificate via cert-manager
- HTTPS ingress for web UI
- Same certificate used for RadSec

### Storage
- PersistentVolumes for data persistence
- Separate volumes for data, certificates, and logs
- Survives pod restarts and updates

## Configuration

### Environment Variables

All configuration via ConfigMap and Secrets:

**ConfigMap** (`k8s/01-configmap.yaml`):
- RADIUS_MODE
- EDUROAM_REALM
- LDAP_SERVER
- Log settings

**Secret** (`k8s/01-configmap.yaml`):
- RADIUS_SECRET
- EDUROAM_SHARED_SECRET
- LDAP_BIND_PASSWORD

### Updating Configuration

```bash
# Edit ConfigMap
kubectl edit configmap radius-config -n radius

# Restart pods to apply changes
kubectl rollout restart deployment radius-stack -n radius
```

## Multi-Site Deployment

For multi-site SaaS:

### 1. Namespace per Customer

```bash
# Create namespace for customer
kubectl create namespace radius-customer1

# Deploy with custom configuration
kubectl apply -f k8s/ -n radius-customer1
```

### 2. Shared Cluster with Network Policies

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: radius-isolation
  namespace: radius-customer1
spec:
  podSelector: {}
  policyTypes:
  - Ingress
  - Egress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          name: radius-customer1
```

### 3. Resource Quotas

```yaml
apiVersion: v1
kind: ResourceQuota
metadata:
  name: radius-quota
  namespace: radius-customer1
spec:
  hard:
    requests.cpu: "4"
    requests.memory: 8Gi
    persistentvolumeclaims: "5"
```

## Monitoring

### Prometheus Integration

```yaml
apiVersion: v1
kind: Service
metadata:
  name: radius-stack-metrics
  namespace: radius
  annotations:
    prometheus.io/scrape: "true"
    prometheus.io/port: "9180"
spec:
  ports:
  - name: metrics
    port: 9180
  selector:
    app: radius-stack
```

### Log Aggregation

Logs automatically forwarded to syslog aggregator:
```yaml
  SYSLOG_SERVER: "syslog-aggregator.radius.svc.cluster.local"
```

## Backup and Restore

### Backup

```bash
# Backup configuration
kubectl get configmap radius-config -n radius -o yaml > backup-config.yaml
kubectl get secret radius-secrets -n radius -o yaml > backup-secrets.yaml

# Backup PVC
kubectl exec -n radius deployment/radius-stack -- tar czf - /etc/raddb | gzip > radius-backup.tar.gz
```

### Restore

```bash
# Restore configuration
kubectl apply -f backup-config.yaml
kubectl apply -f backup-secrets.yaml

# Restore data
cat radius-backup.tar.gz | kubectl exec -i -n radius deployment/radius-stack -- tar xzf - -C /
```

## Troubleshooting

### Pods Not Starting

```bash
# Check events
kubectl describe pod -n radius <pod-name>

# Check logs
kubectl logs -n radius <pod-name>
```

### LoadBalancer Pending

```bash
# Check service
kubectl get svc -n radius radius-auth

# Some cloud providers need annotations
kubectl annotate svc radius-auth -n radius \
  service.beta.kubernetes.io/aws-load-balancer-type=nlb
```

### Certificate Issues

```bash
# Check cert-manager
kubectl get certificate -n radius
kubectl describe certificate radius-tls-cert -n radius

# Check cert-manager logs
kubectl logs -n cert-manager deployment/cert-manager
```

## Production Best Practices

1. **Use separate namespaces per customer/site**
2. **Enable Network Policies for isolation**
3. **Set Resource Quotas and Limits**
4. **Use PodDisruptionBudgets for HA**
5. **Enable audit logging**
6. **Regular backups of PVCs**
7. **Monitor with Prometheus + Grafana**
8. **Use ingress-nginx with rate limiting**
9. **Enable Pod Security Standards**
10. **Regular security updates**

## Cost Optimization

- Use cluster autoscaler
- Set appropriate HPA thresholds
- Use node affinity for dedicated RADIUS nodes
- Consider spot instances for non-production
- Implement idle timeout for dev environments
