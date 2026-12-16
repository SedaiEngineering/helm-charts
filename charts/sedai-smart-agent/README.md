# Sedai Smart Agent Helm Chart

The Sedai Smart Agent Helm Chart deploys the complete Sedai platform components for Kubernetes cluster monitoring, optimization, and autonomous operations.

> New to Sedai's self-provisioning workflow? See [ONBOARDING.md](./ONBOARDING.md) for a full step-by-step walkthrough (API key generation, values-override examples per cloud provider, ArgoCD deployment, and FAQ).

## Quick Start

```bash
# Add the Sedai Helm repository (if available)
helm repo add sedai https://sedaiengineering.github.io/helm-charts/
helm repo update

# Install with minimal configuration
helm install sedai-smart-agent sedai/sedai-smart-agent \
  --set sedaiIntegrationSettings.clusterName="my-cluster" \
  --set sedaiIntegrationSettings.sedaiApiToken="your-api-token"
```

## Prerequisites

- Kubernetes 1.19+
- Helm 3.0+
- Cluster admin permissions for RBAC setup
- Valid Sedai API token

## Configuration

### Required Configuration

The following values must be configured for the chart to work:

```yaml
sedaiIntegrationSettings:
  clusterName: "my-production-cluster"     # Unique name for your cluster
  sedaiApiToken: "your-api-token"         # Your Sedai API token
  sedaiBaseUrl: "https://app.sedai.io"    # Sedai platform URL
```

### Basic Installation

Create a `values.yaml` file with your configuration:

```yaml
# Basic configuration
sedaiIntegrationSettings:
  nickName: "Production EKS Cluster"
  clusterName: "prod-eks-us-west-2"
  clusterProvider: "AWS"  # AWS, AZURE, GCP, SELF_MANAGED
  sedaiBaseUrl: "https://app.sedai.io"
  sedaiApiToken: "your-api-token-here"

# Enable components as needed
sedaiPrometheus:
  enabled: true

sedaiKSM:
  enabled: true
```

Install the chart:

```bash
helm install sedai-smart-agent . -f values.yaml
```

## Component Configuration

### Smart Agent (Core Component)

The Smart Agent is always enabled and connects your cluster to Sedai:

```yaml
workload:
  smartAgent:
    replicaCount: 1
    nodeSelector: {}
    tolerations: []
    priorityClassName: "system-cluster-critical"  # Priority class for the Smart Agent pod
    disruptionProtection: true  # Adds karpenter.sh/do-not-disrupt; see Karpenter Disruption Protection below

resources:
  smartAgent:
    cpu:
      requests: "500m"
      limits: "500m"
    memory:
      requests: "1024Mi"
      limits: "1024Mi"
```

A PodDisruptionBudget (`maxUnavailable: 1`) is created automatically whenever `replicaCount` is above 1 — same rule as the Smart Scheduler below.

### Monitoring Components

#### Sedai-Managed Prometheus

```yaml
sedaiPrometheus:
  enabled: true
  server:
    retention: '6h'  # Metric retention period
  nodeSelector: {}
  tolerations: []

resources:
  prometheus:
    cpu:
      requests: "1000m"
      limits: "1000m"
    memory:
      requests: "4096Mi"
      limits: "4096Mi"
    storage: "60Gi"
```

#### Kube State Metrics

```yaml
sedaiKSM:
  enabled: true
  nodeSelector: {}
  tolerations: []
```

#### Node Exporter

```yaml
sedaiNodeExporter:
  enabled: true
  nodeSelector: {}
  tolerations: []
```

#### Victoria Metrics (Alternative to Prometheus)

Enabling it also deploys Node Exporter and Kube State Metrics, which it scrapes:

```yaml
sedaiVictoriaMetrics:
  enabled: true
  retentionPeriod: "1d"
  nodeSelector: {}
  tolerations: []

resources:
  victoriaMetrics:
    storage: "30Gi"
```

#### DCGM Exporter (GPU Metrics)

```yaml
sedaiDcgmExporter:
  enabled: true
  nodeSelector: {}
  tolerations:
    - key: "nvidia.com/gpu"
      operator: "Equal"
      value: "present"
      effect: "NoSchedule"
```

### Optimization Components

#### Sedai Pod Interceptor (Auto-Optimization)

```yaml
sedaiPodInterceptor:
  enabled: true
  logLevel: "error"  # trace, debug, info, warn, error
  nodeSelector: {}
  tolerations: []
  disruptionProtection: true  # Adds karpenter.sh/do-not-disrupt; see Karpenter Disruption Protection below
```

The controller and its DB are both single-replica by design (no leader election, no scale-up path), so `disruptionProtection` is the only lever here — there's no PDB, since blocking eviction outright on a true singleton would also block a graceful `kubectl drain` of its node with no way around it.

#### Kubeflow Spark Optimization

Deploys `vmalert` to evaluate recording rules that enrich Spark job metrics for optimization. `vmalert` reads from and writes to Sedai-managed Victoria Metrics, so enabling this also deploys Victoria Metrics, and with it Node Exporter and Kube State Metrics:

```yaml
kubeflowSparkOptimization:
  enabled: true
  evaluationInterval: "30s"
```

#### Application Performance Monitoring

```yaml
# Beyla for eBPF-based monitoring
sedaiBeyla:
  enabled: true
  nodeSelector: {}
  tolerations: []

# Grafana Alloy for telemetry collection
sedaiGrafanaAlloy:
  enabled: true
  nodeSelector: {}
  tolerations: []
```

### Scheduling Components

#### Sedai Smart Scheduler

A workload-aware bin-packing scheduler that improves node utilization. It requires the Pod Interceptor, so enabling it also deploys the Pod Interceptor, even if `sedaiPodInterceptor.enabled` is `false`:

```yaml
sedaiSmartScheduler:
  enabled: true
  replicaCount: 3
  disruptionProtection: true  # Adds karpenter.sh/do-not-disrupt; see Karpenter Disruption Protection below
```

The replicas use leader election: one schedules, the others are warm standbys that take over in about 2 seconds when the leader shuts down cleanly, and about 15-20 seconds when its node dies. To keep a single node or zone failure from taking out more than one replica, the chart adds by default:

- a soft spread across zones and nodes (`topologySpreadConstraints`, `whenUnsatisfiable: ScheduleAnyway`, so it never blocks scheduling). It uses the standard `topology.kubernetes.io/zone` node label; set `topologySpreadConstraints` to supply your own. It is applied when a replica is placed and not re-applied later, so after heavy node churn replicas can share a zone until the next rollout.
- a surge-first rollout (`maxSurge: 1`, `maxUnavailable: 0`), so a replica that cannot start stalls the rollout while the existing replicas keep serving.
- `nodeLostTolerationSeconds: 30`, which replaces a replica on a not-ready or unreachable node after 30s instead of the Kubernetes default of 300s. Set it to 0 to keep the default.
- readiness on `/readyz` for kube-scheduler 1.31+, which only passes once the replica's caches are synced.

Optionally enable the compactor, which evicts pods from underutilized nodes so cluster-autoscaler can drain them (off by default; the Smart Agent enables it when policy permits):

```yaml
sedaiSmartScheduler:
  compactor:
    enabled: true
    reconcileInterval: 4h
    disruptionProtection: true  # Same as sedaiSmartScheduler.disruptionProtection, for the compactor pod(s)
```

A PodDisruptionBudget (`maxUnavailable: 1`) is created automatically for the scheduler and, separately, the compactor whenever their respective `replicaCount`/`replicas` is above 1 — no value controls this directly; scale up if you want PDB coverage on top of `disruptionProtection`.

### Karpenter Integration

Opts the cluster in to Sedai-managed Karpenter installation and integration. Enabling this reports `optedEnableKarpenter: true` to Sedai during enrollment, and grants the Smart Agent's ServiceAccount the additional RBAC permissions (namespaces, ServiceAccounts, Services, ConfigMaps, Deployments, and RBAC objects) needed to deploy the Karpenter installer workload on your behalf:

```yaml
sedaiKarpenter:
  enabled: true
```

### Karpenter Disruption Protection

Separate from the integration above — this applies whenever Karpenter is managing your cluster's nodes, whether or not Sedai deployed it. Karpenter's node consolidation/expiration can evict any pod as it churns nodes; for the Smart Agent, the Pod Interceptor (+ its DB), the Smart Scheduler, and the compactor, that shows up as their health flapping. Each has its own `disruptionProtection` value (default `true`, shown above with each component) that adds the `karpenter.sh/do-not-disrupt: "true"` annotation to the pod, so Karpenter skips proactively consolidating any node hosting it. Set it to `false` per-component to let Karpenter churn those nodes freely.

Where a component also supports multiple replicas (Smart Agent, Smart Scheduler, compactor), a PodDisruptionBudget (`maxUnavailable: 1`) is created automatically once `replicaCount`/`replicas` is above 1 — this isn't controlled by `disruptionProtection` and has no toggle; scale to 2+ replicas if you want PDB coverage as well as the annotation. The Pod Interceptor and its DB are single-replica by design with no scale-up option, so they only get the annotation, never a PDB — a PDB there would permanently block a graceful `kubectl drain` of that node with no way around it.

## Global Labels and Annotations

Apply consistent metadata across all resources:

```yaml
# Global labels applied to all resources
globalLabels:
  environment: production
  team: platform
  cost-center: engineering
  project: sedai-monitoring

# Global annotations applied to all resources
globalAnnotations:
  company.io/owner: platform-team
  company.io/project: sedai-smart-agent
  compliance.io/required: "true"
  backup.io/enabled: "true"
```

## External Monitoring Integration

### Using Existing Prometheus

```yaml
monitoringProvider:
  prometheus:
    enabled: true
    serverUrl: "http://prometheus-server.monitoring.svc.cluster.local"
    credentialsProvider: "BASIC_AUTH"  # BASIC_AUTH, FEDERATEDPROMETHEUS_JWT, NO_AUTH
    prometheusUsername: "admin"
    prometheusPassword: "password"
```

### Using Datadog

```yaml
monitoringProvider:
  datadog:
    enabled: true
    datadogEndpoint: "https://api.datadoghq.com"
    datadogApiKey: "your-api-key"
    datadogApplicationKey: "your-app-key"
    datadogEnvDimensions: "env:production"
```

### Using Amazon Managed Prometheus (AMP)

```yaml
monitoringProvider:
  amp:
    enabled: true
    amp_query_endpoint: "https://aps-workspaces.us-west-2.amazonaws.com/workspaces/ws-xxx/api/v1/query"
    amp_iam_role: "arn:aws:iam::123456789012:role/SedaiAMPRole"
```

## Network Configuration

### Proxy Settings

For clusters behind corporate proxies:

```yaml
proxySettings:
  enabled: true
  proxyHost: "proxy.company.com"
  proxyPort: 3128
  proxyUsername: "proxy-user"
  proxyPassword: "proxy-password"
```

### Image Pull Secrets

For private registries:

```yaml
imagePullSecret:
  enabled: true
  secretName: "sedai-registry-secret"
```

### Cluster DNS Domain

In-cluster Services (e.g. the Pod Interceptor) are referenced by their short DNS name (`<svc>.<namespace>.svc`), which relies on the pod's search-domain expansion and works on virtually all clusters. If a cluster's kubelet/CoreDNS domain configuration has drifted apart and that expansion is failing — symptom: a Java/JVM `Name does not resolve` error on a `*.svc` address that otherwise resolves fine with the full FQDN appended — set `clusterDomain` to force fully-qualified Service DNS names instead:

```yaml
clusterDomain: "cluster.local"   # -> sedai-kube-spec-controller-svc.<namespace>.svc.cluster.local
```

Leave empty (the default) unless you're hitting that specific symptom.

## Advanced Configuration

### Resource Limits and Requests

Customize resource allocation for each component:

```yaml
resources:
  smartAgent:
    cpu:
      requests: "500m"
      limits: "1000m"
    memory:
      requests: "1024Mi"
      limits: "2048Mi"
  
  prometheus:
    cpu:
      requests: "2000m"
      limits: "4000m"
    memory:
      requests: "8192Mi"
      limits: "16384Mi"
    storage: "100Gi"
```

Helper containers take requests only by default. Add a `limits` block if you need limits:

```yaml
resources:
  smartAgentEnroll:        # enroll, duplicate-check, post-upgrade, cleanup, deregister and correct-cluster-name jobs
    requests:
      cpu: 50m
      memory: 256Mi
  reload:                  # config reloader sidecar of Sedai-managed Prometheus
    requests:
      cpu: 50m
      memory: 64Mi
  logForwarder:            # log forwarder sidecar of the smart scheduler and the compactor
    requests:
      cpu: 50m
      memory: 64Mi
```

### GKE Autopilot

Install with the profile [`examples/gke-autopilot.yaml`](examples/gke-autopilot.yaml) after your own values file. It sets
`gkeAutopilot.enabled: true` and keeps off the components that GKE Autopilot rejects (Beyla, DCGM Exporter,
Grafana Alloy, Node Exporter). With `gkeAutopilot.enabled: true` the chart fails at render time if one of them is
enabled. See [ONBOARDING.md](ONBOARDING.md), "Additional settings to avoid disruption", for the full list and the reasons.

### Node Placement

Control where components are scheduled:

```yaml
workload:
  smartAgent:
    nodeSelector:
      node-type: monitoring
    tolerations:
    - key: "monitoring"
      operator: "Equal"
      value: "true"
      effect: "NoSchedule"
```

### Debug Logging

Enable detailed logging for troubleshooting:

```yaml
enableAgentDebugLogs:
  enabled: true
  agentLogLevel: "DEBUG"
```

## Security Configuration

### RBAC Settings

```yaml
sedaiIntegrationSettings:
  rbacReadOnly: false  # Set to true for read-only Datapilot mode
```

### Using Kubernetes Secrets

Store sensitive data in Kubernetes secrets:

```yaml
sedaiIntegrationSettings:
  sedaiApiTokenSecret: "sedai-api-secret"
  sedaiApiTokenSecretKey: "api-token"
```

Create the secret:

```bash
kubectl create secret generic sedai-api-secret \
  --from-literal=api-token="your-api-token"
```

## Installation Examples

### Production AWS EKS Cluster

```yaml
# values-production.yaml
namespace: sedai-smart-agent

globalLabels:
  environment: production
  cluster: eks-prod-us-west-2

globalAnnotations:
  company.io/owner: platform-team
  compliance.io/required: "true"

sedaiIntegrationSettings:
  nickName: "Production EKS Cluster"
  clusterName: "eks-prod-us-west-2"
  clusterProvider: "AWS"
  sedaiBaseUrl: "https://app.sedai.io"
  sedaiApiTokenSecret: "sedai-api-secret"
  sedaiApiTokenSecretKey: "api-token"

# Enable full monitoring stack
sedaiPrometheus:
  enabled: true
  server:
    retention: '24h'

sedaiKSM:
  enabled: true

sedaiNodeExporter:
  enabled: true

sedaiPodInterceptor:
  enabled: true

# Resource allocation for production
resources:
  smartAgent:
    cpu:
      requests: "1000m"
      limits: "2000m"
    memory:
      requests: "2048Mi"
      limits: "4096Mi"
  
  prometheus:
    cpu:
      requests: "2000m"
      limits: "4000m"
    memory:
      requests: "8192Mi"
      limits: "16384Mi"
    storage: "200Gi"
```

### Development Cluster with External Prometheus

```yaml
# values-dev.yaml
globalLabels:
  environment: development

sedaiIntegrationSettings:
  clusterName: "dev-cluster"
  sedaiApiToken: "dev-api-token"

# Use existing Prometheus
monitoringProvider:
  prometheus:
    enabled: true
    serverUrl: "http://prometheus-server.monitoring.svc.cluster.local"
    credentialsProvider: "NO_AUTH"

# Minimal resource allocation
resources:
  smartAgent:
    cpu:
      requests: "200m"
      limits: "500m"
    memory:
      requests: "512Mi"
      limits: "1024Mi"
```

## Upgrading

### Upgrade the Chart

```bash
# Update repository
helm repo update

# Upgrade with new values
helm upgrade sedai-smart-agent sedai/sedai-smart-agent -f values.yaml
```

### Migration Notes

When upgrading between major versions, check the [CHANGELOG.md](CHANGELOG.md) for breaking changes.

## Troubleshooting

### Common Issues

1. **Agent not connecting to Sedai**
   - Verify API token is correct
   - Check network connectivity and proxy settings
   - Review agent logs: `kubectl logs -l app.kubernetes.io/name=sedai-smart-agent`

2. **Prometheus not scraping metrics**
   - Ensure KSM is enabled if using Sedai-managed Prometheus
   - Check Prometheus configuration and targets

3. **Resource constraints**
   - Monitor resource usage and adjust limits
   - Check node capacity and scheduling constraints

### Debug Commands

```bash
# Check agent status
kubectl get pods -l app.kubernetes.io/name=sedai-smart-agent

# View agent logs
kubectl logs -l app.kubernetes.io/name=sedai-smart-agent -f

# Check Prometheus targets (if enabled)
kubectl port-forward svc/sedai-prometheus-server-service 9090:80
# Visit http://localhost:9090/targets

# Validate configuration
helm template . -f values.yaml --debug
```

## Support

- Documentation: [https://docs.sedai.io](https://docs.sedai.io)
- Support: [support@sedai.io](mailto:support@sedai.io)
