{{/*
Suffix to append after ".svc" when referencing an in-cluster Service by DNS name, e.g.
".cluster.local", or an empty string to use the short <svc>.<namespace>.svc form. Controlled by
.Values.clusterDomain (see values.yaml) -- most clusters resolve the short form fine via the
pod's search-domain expansion, but a cluster whose kubelet/CoreDNS domain configuration has
drifted apart needs the fully-qualified form instead.
*/}}
{{- define "sedai-smart-agent.svcDomainSuffix" -}}
{{- if .Values.clusterDomain }}.{{ .Values.clusterDomain }}{{- end -}}
{{- end -}}

{{/*
Expand the name of the chart.
*/}}
{{- define "sedai-smart-agent.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "sedai-smart-agent.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "sedai-smart-agent.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "sedai-smart-agent.labels" -}}
helm.sh/chart: {{ include "sedai-smart-agent.chart" . }}
{{ include "sedai-smart-agent.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Common labels for bundled components (vmalert, beyla, node-exporter, ...) that set their own
app.kubernetes.io/name. Same as "sedai-smart-agent.labels" minus the name, so the key is not
emitted twice — strict YAML parsers such as Flux's post-renderer reject duplicate keys.
*/}}
{{- define "sedai-smart-agent.componentLabels" -}}
helm.sh/chart: {{ include "sedai-smart-agent.chart" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "sedai-smart-agent.selectorLabels" -}}
app.kubernetes.io/name: {{ include "sedai-smart-agent.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "sedai-smart-agent.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "sedai-smart-agent.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Global annotations
*/}}
{{- define "sedai-smart-agent.globalAnnotations" -}}
{{- with .Values.globalAnnotations }}
{{- toYaml . }}
{{- end }}
{{- end }}

{{/*
Image repository helper - constructs full image URI
Usage: {{ include "sedai-smart-agent.imageRepository" (dict "globalRegistry" .Values.globalRegistry "repository" .Values.image.smartAgent.repository) }}
*/}}
{{- define "sedai-smart-agent.imageRepository" -}}
{{- if and .globalRegistry (not (or (contains "." .repository) (contains ":" .repository))) -}}
{{- printf "%s/%s" .globalRegistry .repository -}}
{{- else -}}
{{- .repository -}}
{{- end -}}
{{- end -}}

{{/*
sedai-smart-scheduler helpers — used by templates/sedai-smart-scheduler/*
*/}}
{{- define "smart-scheduler.name" -}}
{{- default "sedai-smart-scheduler" .Values.sedaiSmartScheduler.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "smart-scheduler.fullname" -}}
{{- if .Values.workload.smartScheduler.name -}}
{{- .Values.workload.smartScheduler.name | trunc 63 | trimSuffix "-" -}}
{{- else if .Values.sedaiSmartScheduler.fullnameOverride -}}
{{- .Values.sedaiSmartScheduler.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default "sedai-smart-scheduler" .Values.sedaiSmartScheduler.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "smart-scheduler.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "smart-scheduler.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "smart-scheduler.selectorLabels" -}}
app.kubernetes.io/name: {{ include "smart-scheduler.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "smart-scheduler.serviceAccountName" -}}
{{- printf "%s-sa" .Values.workload.smartAgent.name -}}
{{- end -}}

{{- define "smart-scheduler.serviceAccountNamespace" -}}
{{- .Release.Namespace -}}
{{- end -}}

{{- define "smart-scheduler.k8sMinor" -}}
{{- .Capabilities.KubeVersion.Minor | replace "+" "" | trimSuffix "*" -}}
{{- end -}}

{{/*
Scheduler version-skew lookup: exact minor, else N-1 (https://kubernetes.io/releases/version-skew-policy/#kube-apiserver-1). "" if neither is mapped.
*/}}
{{- define "smart-scheduler.resolveTag" -}}
{{- $minor := atoi .minor -}}
{{- $exact := toString $minor -}}
{{- $prior := toString (sub $minor 1) -}}
{{- if hasKey .tagByK8sMinor $exact -}}
{{- index .tagByK8sMinor $exact -}}
{{- else if hasKey .tagByK8sMinor $prior -}}
{{- index .tagByK8sMinor $prior -}}
{{- end -}}
{{- end -}}

{{/*
"true" when the tag came from the previous minor: no override and only N-1 is mapped.
*/}}
{{- define "smart-scheduler.tagFromPreviousMinor" -}}
{{- $minor := atoi .minor -}}
{{- if and (not .imageTag) (not (hasKey .tagByK8sMinor (toString $minor))) (hasKey .tagByK8sMinor (toString (sub $minor 1))) -}}true{{- end -}}
{{- end -}}

{{/*
Override, else lookup. May be empty if the cluster's minor is unsupported.
*/}}
{{- define "smart-scheduler.schedulerTagRaw" -}}
{{- if .Values.image.scheduler.imageTag -}}
{{- .Values.image.scheduler.imageTag -}}
{{- else -}}
{{- include "smart-scheduler.resolveTag" (dict "minor" (include "smart-scheduler.k8sMinor" .) "tagByK8sMinor" .Values.image.scheduler.tagByK8sMinor) -}}
{{- end -}}
{{- end -}}

{{/* Same N-1 fallback as the scheduler, so a minor the chart doesn't list yet doesn't drop the whole stack. */}}
{{- define "smart-scheduler.compactorTagRaw" -}}
{{- if .Values.image.compactor.imageTag -}}
{{- .Values.image.compactor.imageTag -}}
{{- else -}}
{{- include "smart-scheduler.resolveTag" (dict "minor" (include "smart-scheduler.k8sMinor" .) "tagByK8sMinor" .Values.image.compactor.tagByK8sMinor) -}}
{{- end -}}
{{- end -}}

{{/*
`required` is a defensive guardrail — templates are already gated on installOk, so this shouldn't trip.
*/}}
{{- define "smart-scheduler.imageTag" -}}
{{- $minor := include "smart-scheduler.k8sMinor" . -}}
{{- required (printf "Unsupported K8s minor 1.%s for scheduler image. Override image.scheduler.imageTag or extend image.scheduler.tagByK8sMinor." $minor) (include "smart-scheduler.schedulerTagRaw" .) -}}
{{- end -}}

{{- define "smart-scheduler.compactorImageTag" -}}
{{- $minor := include "smart-scheduler.k8sMinor" . -}}
{{- required (printf "Unsupported K8s minor 1.%s for compactor image. Override image.compactor.imageTag or extend image.compactor.tagByK8sMinor." $minor) (include "smart-scheduler.compactorTagRaw" .) -}}
{{- end -}}

{{/*
Compactor pod placement: sedaiSmartScheduler.compactor.{nodeSelector,tolerations,affinity}, each
falling back to the scheduler's when empty so both land on the same nodes by default. Only the
scheduler's nodeAffinity is borrowed: its pod (anti-)affinity targets scheduler pods.
globalTolerations are always added in front of the compactor's (or inherited) tolerations.
*/}}
{{- define "smart-scheduler.compactorPlacement" -}}
{{- $s := .Values.sedaiSmartScheduler -}}
{{- $c := $s.compactor -}}
{{- with $c.nodeSelector | default $s.nodeSelector }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with concat (.Values.globalTolerations | default list) ($c.tolerations | default $s.tolerations | default list) }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- $affinity := $c.affinity -}}
{{- if not $affinity -}}
{{- with dig "nodeAffinity" nil ($s.affinity | default dict) -}}
{{- $affinity = dict "nodeAffinity" . -}}
{{- end -}}
{{- end -}}
{{- with $affinity }}
affinity:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end -}}

{{/*
"true" if scheduler is compatible and (compactor is disabled or also compatible) — skips both if either fails.
*/}}
{{/* /readyz (cache sync aware) exists from kube-scheduler 1.31; older images only serve /healthz. */}}
{{- define "smart-scheduler.readyPath" -}}
{{- $minor := regexFind "^v?1\\.[0-9]+" (include "smart-scheduler.imageTag" .) | regexFind "[0-9]+$" | default "0" | atoi -}}
{{- if ge $minor 31 }}/readyz{{ else }}/healthz{{ end -}}
{{- end -}}

{{- define "smart-scheduler.versionCompatible" -}}
{{- $schedulerOk := ne (include "smart-scheduler.schedulerTagRaw" .) "" -}}
{{- $compactorOk := or (not .Values.sedaiSmartScheduler.compactor.enabled) (ne (include "smart-scheduler.compactorTagRaw" .) "") -}}
{{- if and $schedulerOk $compactorOk -}}true{{- end -}}
{{- end -}}

{{/*
Single flag every sedai-smart-scheduler/* template gates on: enabled AND version-compatible.
*/}}
{{- define "smart-scheduler.installOk" -}}
{{- if and .Values.sedaiSmartScheduler.enabled (eq (include "smart-scheduler.versionCompatible" .) "true") -}}true{{- end -}}
{{- end -}}

{{/*
VerticalPodAutoscaler for the VictoriaMetrics StatefulSet: rendered when the StatefulSet is
(VM, Spark or Grafana Alloy enabled), sedaiVictoriaMetrics.vpa.enabled is true, and the VPA CRD is
installed. Without a cluster (`helm template`), pass
--api-versions autoscaling.k8s.io/v1/VerticalPodAutoscaler to render it.
*/}}
{{- define "victoria-metrics.vpaEnabled" -}}
{{- $vmDeployed := or .Values.sedaiGrafanaAlloy.enabled (eq (include "victoria-metrics.enabled" .) "true") -}}
{{- $vpaEnabled := dig "vpa" "enabled" false (.Values.sedaiVictoriaMetrics | default dict) -}}
{{- if and $vmDeployed $vpaEnabled (.Capabilities.APIVersions.Has "autoscaling.k8s.io/v1/VerticalPodAutoscaler") -}}true{{- end -}}
{{- end -}}

{{/*
Default VPA updateMode for a component whose vpa.updateMode is "": InPlaceOrRecreate when Kubernetes >= 1.33
(in-place pod resize on by default) and the installed VPA CRD accepts that mode (VPA >= 1.4), else Recreate.
lookup returns nothing under `helm template` and ArgoCD, so those get Recreate.
*/}}
{{- define "sedai-smart-agent.vpaDefaultUpdateMode" -}}
{{- $mode := "Recreate" -}}
{{- if semverCompare ">=1.33-0" .Capabilities.KubeVersion.Version -}}
{{- $crd := lookup "apiextensions.k8s.io/v1" "CustomResourceDefinition" "" "verticalpodautoscalers.autoscaling.k8s.io" -}}
{{- range (dig "spec" "versions" (list) $crd) -}}
{{- if eq (dig "name" "" .) "v1" -}}
{{- if has "InPlaceOrRecreate" (dig "schema" "openAPIV3Schema" "properties" "spec" "properties" "updatePolicy" "properties" "updateMode" "enum" (list) .) -}}
{{- $mode = "InPlaceOrRecreate" -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $mode -}}
{{- end -}}

{{/*
VPA updateMode for VictoriaMetrics: sedaiVictoriaMetrics.vpa.updateMode if set, else sedai-smart-agent.vpaDefaultUpdateMode.
*/}}
{{- define "victoria-metrics.vpaUpdateMode" -}}
{{- dig "vpa" "updateMode" "" (.Values.sedaiVictoriaMetrics | default dict) | default (include "sedai-smart-agent.vpaDefaultUpdateMode" .) -}}
{{- end -}}

{{/*
VerticalPodAutoscaler for the KSM Deployment: rendered when KSM is deployed (KSM, VM or Grafana Alloy enabled),
sedaiKSM.vpa.enabled is true, and the VPA CRD is installed. Without a cluster (`helm template`), pass
--api-versions autoscaling.k8s.io/v1/VerticalPodAutoscaler to render it.
*/}}
{{- define "ksm.vpaEnabled" -}}
{{- $ksmDeployed := or .Values.sedaiGrafanaAlloy.enabled (eq (include "ksm.enabled" .) "true") -}}
{{- $vpaEnabled := dig "vpa" "enabled" false (.Values.sedaiKSM | default dict) -}}
{{- if and $ksmDeployed $vpaEnabled (.Capabilities.APIVersions.Has "autoscaling.k8s.io/v1/VerticalPodAutoscaler") -}}true{{- end -}}
{{- end -}}

{{/*
VPA updateMode for KSM: sedaiKSM.vpa.updateMode if set, else sedai-smart-agent.vpaDefaultUpdateMode.
*/}}
{{- define "ksm.vpaUpdateMode" -}}
{{- dig "vpa" "updateMode" "" (.Values.sedaiKSM | default dict) | default (include "sedai-smart-agent.vpaDefaultUpdateMode" .) -}}
{{- end -}}

{{/*
The smart scheduler needs the pod interceptor, so installing it forces the interceptor on (SED-24384).
*/}}
{{- define "pod-interceptor.enabled" -}}
{{- if or .Values.sedaiPodInterceptor.enabled (eq (include "smart-scheduler.installOk" .) "true") -}}true{{- end -}}
{{- end -}}

{{/*
Spark optimization's vmalert reads from and writes to Sedai-managed VictoriaMetrics, so Spark forces it on.
*/}}
{{- define "victoria-metrics.enabled" -}}
{{- if or .Values.sedaiVictoriaMetrics.enabled .Values.kubeflowSparkOptimization.enabled -}}true{{- end -}}
{{- end -}}

{{/*
"true" when the values say that the cluster is GKE Autopilot (gkeAutopilot.enabled).
*/}}
{{- define "sedai-smart-agent.gkeAutopilot" -}}
{{- if dig "enabled" false (.Values.gkeAutopilot | default dict) -}}true{{- end -}}
{{- end -}}

{{/*
Sedai-managed VictoriaMetrics scrapes node exporter and KSM, so enabling it forces both on.
On GKE Autopilot it does not force node exporter on: Autopilot rejects the node exporter pods
(hostNetwork, hostPID, hostPath).
*/}}
{{- define "node-exporter.enabled" -}}
{{- $forcedByVm := and (eq (include "victoria-metrics.enabled" .) "true") (ne (include "sedai-smart-agent.gkeAutopilot" .) "true") -}}
{{- if or .Values.sedaiNodeExporter.enabled $forcedByVm -}}true{{- end -}}
{{- end -}}

{{/*
GKE Autopilot validation: fails the render when gkeAutopilot.enabled is true and a setting is on that makes
the chart render host access that Autopilot rejects. Called from templates/validate-gke-autopilot.yaml.
Keep this list in step with the templates: add an entry when a template gets hostNetwork, hostPID, hostIPC,
hostPort, a hostPath volume, a privileged container or added capabilities.
*/}}
{{- define "sedai-smart-agent.validateGkeAutopilot" -}}
{{- if eq (include "sedai-smart-agent.gkeAutopilot" .) "true" -}}
{{- $errors := list -}}
{{- if .Values.sedaiBeyla.enabled -}}
{{- $errors = append $errors "sedaiBeyla.enabled=true: Beyla uses hostNetwork, hostPID and a privileged container" -}}
{{- end -}}
{{- if .Values.sedaiDcgmExporter.enabled -}}
{{- $errors = append $errors "sedaiDcgmExporter.enabled=true: DCGM exporter uses a privileged container, the SYS_ADMIN capability and a hostPath volume (/var/lib/kubelet/pod-resources)" -}}
{{- end -}}
{{- if .Values.sedaiGrafanaAlloy.enabled -}}
{{- $errors = append $errors "sedaiGrafanaAlloy.enabled=true: Grafana Alloy uses hostPID and a privileged container" -}}
{{- end -}}
{{- if .Values.sedaiNodeExporter.enabled -}}
{{- $errors = append $errors "sedaiNodeExporter.enabled=true: Node Exporter uses hostNetwork, hostPID and hostPath volumes (/proc, /sys, /)" -}}
{{- end -}}
{{- if .Values.sedaiPodInterceptor.isHostAddress -}}
{{- $errors = append $errors "sedaiPodInterceptor.isHostAddress=true: the pod interceptor then uses hostNetwork" -}}
{{- end -}}
{{- $pvs := dict "sedaiPrometheus.persistentVolume" .Values.sedaiPrometheus.persistentVolume "sedaiVictoriaMetrics.persistentVolume" .Values.sedaiVictoriaMetrics.persistentVolume "sedaiPodInterceptor.db.persistentVolume" .Values.sedaiPodInterceptor.db.persistentVolume -}}
{{- range $key := keys $pvs | sortAlpha -}}
{{- $pv := get $pvs $key | default dict -}}
{{- if and (dig "enabled" false $pv) (hasKey (dig "volumeSource" dict $pv | default dict) "hostPath") -}}
{{- $errors = append $errors (printf "%s.volumeSource.hostPath: a hostPath volume needs node access" $key) -}}
{{- end -}}
{{- end -}}
{{- if $errors -}}
{{- fail (printf "\n\ngkeAutopilot.enabled=true, but these settings need host access that GKE Autopilot rejects:\n  - %s\nSet them to false (or remove them), or set gkeAutopilot.enabled=false if this is not an Autopilot cluster.\n" (join "\n  - " $errors)) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "ksm.enabled" -}}
{{- if or .Values.sedaiKSM.enabled (eq (include "victoria-metrics.enabled" .) "true") -}}true{{- end -}}
{{- end -}}

{{/*
"true" when compactor.kind is Window (suspended CronJob template for agent-created Jobs); fails on an unknown kind.
*/}}
{{- define "smart-scheduler.compactorWindowMode" -}}
{{- $kind := default "Deployment" .Values.sedaiSmartScheduler.compactor.kind -}}
{{- if not (has $kind (list "Deployment" "Window")) -}}
{{- fail (printf "sedaiSmartScheduler.compactor.kind must be Deployment or Window, got %q" $kind) -}}
{{- end -}}
{{- /* Window mode needs Job writes, which a read-only install must not grant. */ -}}
{{- if and (eq $kind "Window") .Values.sedaiIntegrationSettings.rbacReadOnly -}}
{{- fail "sedaiSmartScheduler.compactor.kind=Window needs write access and can't be used with sedaiIntegrationSettings.rbacReadOnly=true" -}}
{{- end -}}
{{- if eq $kind "Window" -}}
{{- /* Without the chart's Role the agent can't create window Jobs. */ -}}
{{- if not .Values.sedaiSmartScheduler.rbac.create -}}
{{- fail "sedaiSmartScheduler.compactor.kind=Window needs sedaiSmartScheduler.rbac.create=true: without the chart's Role the agent can't start window Jobs" -}}
{{- end -}}
{{- /* Window pods take the compactor lease, which the descheduler refuses without an interval. */ -}}
{{- $interval := .Values.sedaiSmartScheduler.compactor.reconcileInterval | default "" | toString -}}
{{- if or (not $interval) (regexMatch "^(0+(ms|s|m|h)?)+$" $interval) -}}
{{- fail "sedaiSmartScheduler.compactor.kind=Window needs a non-zero sedaiSmartScheduler.compactor.reconcileInterval: window pods take the compactor lease, which the descheduler refuses without an interval" -}}
{{- end -}}
true
{{- end -}}
{{- end -}}

{{/*
Window PriorityClass name: the set name, else one per install and value, since an existing class's value can't change.
*/}}
{{- define "smart-scheduler.compactorWindowPriorityClassName" -}}
{{- $pc := .Values.sedaiSmartScheduler.compactor.window.priorityClass -}}
{{- if $pc.name -}}
{{- $pc.name -}}
{{- else if $pc.create -}}
{{- printf "%s-%s-compactor-window-%d" .Release.Namespace .Release.Name (int64 $pc.value) -}}
{{- end -}}
{{- end -}}

{{/*
Compactor pod spec shared by the Deployment and the window CronJob. Usage: (dict "root" $ "window" bool).
*/}}
{{- define "smart-scheduler.compactorPodSpec" -}}
{{- $root := .root -}}
{{- $window := .window -}}
{{- $c := $root.Values.sedaiSmartScheduler.compactor -}}
{{- /* Window pods always take the lease, so a new window pod waits for the previous one to stop. */ -}}
{{- $leader := or $window $c.leaderElection.enabled -}}
serviceAccountName: {{ include "smart-scheduler.serviceAccountName" $root }}
securityContext:
  runAsNonRoot: true
  {{- with $c.podSecurityContext.runAsUser }}
  runAsUser: {{ int64 . }}
  {{- end }}
  seccompProfile:
    type: RuntimeDefault
{{- if $window }}
# Crash or failed probe restarts the compactor in the same pod; counts toward the Job's backoffLimit.
restartPolicy: OnFailure
terminationGracePeriodSeconds: {{ int64 $c.window.terminationGracePeriodSeconds }}
{{- end }}
containers:
  - name: compactor
    image: "{{ include "sedai-smart-agent.imageRepository" (dict "globalRegistry" $root.Values.globalRegistry "repository" $root.Values.image.compactor.repository) }}:{{ include "smart-scheduler.compactorImageTag" $root }}"
    imagePullPolicy: {{ $root.Values.image.compactor.imagePullPolicy }}
    command:
      - /bin/descheduler
      - --policy-config-file=/policy-dir/policy.yaml
      - --descheduling-interval={{ $c.reconcileInterval }}
      - --leader-elect={{ $leader }}
      {{- if $leader }}
      - --leader-elect-resource-name={{ $c.leaderElection.leaseName }}
      - --leader-elect-resource-namespace={{ $root.Release.Namespace }}
      {{- end }}
      - --v={{ $c.verbosity }}
    ports:
      - name: https
        containerPort: 10258
    livenessProbe:
      httpGet:
        path: /healthz
        port: 10258
        scheme: HTTPS
      initialDelaySeconds: 15
      periodSeconds: 30
      timeoutSeconds: 10
      failureThreshold: 3
    readinessProbe:
      httpGet:
        path: /healthz
        port: 10258
        scheme: HTTPS
      initialDelaySeconds: 10
      periodSeconds: 10
      timeoutSeconds: 5
      failureThreshold: 3
    resources:
      {{- if $window }}
      {{- toYaml ($c.window.resources | default $root.Values.resources.compactor) | nindent 6 }}
      {{- else }}
      {{- toYaml $root.Values.resources.compactor | nindent 6 }}
      {{- end }}
    securityContext:
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
      readOnlyRootFilesystem: true
    volumeMounts:
      - name: policy
        mountPath: /policy-dir
        readOnly: true
  - name: log-forwarder
    image: "{{ include "sedai-smart-agent.imageRepository" (dict "globalRegistry" $root.Values.globalRegistry "repository" $root.Values.image.logForwarder.repository) }}:{{ $root.Values.image.logForwarder.imageTag }}"
    imagePullPolicy: {{ $root.Values.image.logForwarder.imagePullPolicy }}
    env:
      - name: POD_NAME
        valueFrom:
          fieldRef:
            fieldPath: metadata.name
      - name: POD_NAMESPACE
        valueFrom:
          fieldRef:
            fieldPath: metadata.namespace
      - name: CONTAINER_NAME
        value: compactor
      - name: CONTAINER_LABEL
        value: sedai-smart-compactor
      - name: AGENT_TENANT
        valueFrom:
          secretKeyRef:
            name: {{ $root.Values.workload.smartAgent.secret }}
            key: AGENT_TENANT
            optional: true
      - name: AGENT_ACCOUNTID
        valueFrom:
          secretKeyRef:
            name: {{ $root.Values.workload.smartAgent.secret }}
            key: AGENT_ACCOUNTID
            optional: true
    {{- with $root.Values.resources.logForwarder }}
    resources:
      {{- toYaml . | nindent 6 }}
    {{- end }}
    securityContext:
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
      readOnlyRootFilesystem: true
    volumeMounts:
      - name: sidecar-tmp
        mountPath: /tmp
{{- if $window }}
{{- with include "smart-scheduler.compactorWindowPriorityClassName" $root }}
priorityClassName: {{ . }}
{{- end }}
{{- else }}
{{- with $c.priorityClassName }}
priorityClassName: {{ . }}
{{- end }}
{{- end }}
{{- with include "smart-scheduler.compactorPlacement" $root | trim }}
{{ . }}
{{- end }}
volumes:
  - name: policy
    configMap:
      name: {{ $root.Values.workload.smartCompactor.name | default "sedai-smart-compactor" }}-config
  - name: sidecar-tmp
    emptyDir: {}
{{- end -}}
