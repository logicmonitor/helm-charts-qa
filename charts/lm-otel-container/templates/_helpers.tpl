{{/*
Expand the name of the chart.
*/}}
{{- define "lm-otel-container.name" -}}
lm-otel-container
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "lm-otel-container.clusterName" -}}
{{- default (default "" .Values.clusterName) (index .Values "k8s.cluster.name") -}}
{{- end -}}

{{- define "lm-otel-container.environment" -}}
{{- default (default "" .Values.environment) (index .Values "deployment.environment.name") -}}
{{- end -}}

{{- define "lm-otel-container.fullname" -}}
{{- $clusterName := include "lm-otel-container.clusterName" . -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else if and $clusterName (eq .Values.clusterIdentity.mode "explicit") }}
{{- $clusterName | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name (include "lm-otel-container.name" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
Chart label
*/}}
{{- define "lm-otel-container.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "lm-otel-container.labels" -}}
helm.sh/chart: {{ include "lm-otel-container.chart" . }}
{{ include "lm-otel-container.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "lm-otel-container.selectorLabels" -}}
app.kubernetes.io/name: {{ include "lm-otel-container.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Collector component labels
*/}}
{{- define "lm-otel-container.agent.labels" -}}
{{ include "lm-otel-container.labels" . }}
app.kubernetes.io/component: otel-agent
{{- end }}

{{- define "lm-otel-container.cluster.labels" -}}
{{ include "lm-otel-container.labels" . }}
app.kubernetes.io/component: otel-cluster
{{- end }}

{{/*
ServiceAccount name
*/}}
{{- define "lm-otel-container.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "lm-otel-container.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
ServiceAccount used by the node agent. It may be isolated from the cluster
collector when it needs hostPath access or an OpenShift SCC grant.
*/}}
{{- define "lm-otel-container.agentServiceAccountName" -}}
{{- if .Values.agent.serviceAccount.name }}
{{- .Values.agent.serviceAccount.name }}
{{- else if .Values.agent.serviceAccount.create }}
{{- printf "%s-agent" (include "lm-otel-container.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- include "lm-otel-container.serviceAccountName" . }}
{{- end }}
{{- end }}

{{/*
Secret holding Bearer token (created by chart or existing)
*/}}
{{- define "lm-otel-container.secretName" -}}
{{- if .Values.auth.existingSecret }}
{{- .Values.auth.existingSecret }}
{{- else }}
{{- printf "%s-auth" (include "lm-otel-container.fullname" .) }}
{{- end }}
{{- end }}

{{/*
LogicMonitor OTLP/HTTP metrics endpoint URL (uses portalName and portalDomain).
Kept for internal use by partial templates; new config blocks use
${env:LOGICMONITOR_ACCOUNT} and ${env:LOGICMONITOR_DOMAIN} directly.
*/}}
{{- define "lm-otel-container.metricsEndpoint" -}}
{{- printf "https://%s.%s/rest/api/v1/metrics" (include "lm-otel-container.account" .) (.Values.portalDomain | default "logicmonitor.com") }}
{{- end }}

{{/*
Bundled kube-state-metrics scrape target host:port (no scheme).
External ksm.url must be host:port as used by Prometheus static_configs.
*/}}
{{- define "lm-otel-container.ksmScrapeTarget" -}}
{{- if .Values.ksm.url }}
{{- .Values.ksm.url }}
{{- else }}
{{- printf "%s:8080" (include "lm-otel-container.ksmFullname" .) }}
{{- end }}
{{- end }}

{{/*
Bundled kube-state-metrics resource name.
Defaults to "{fullname}-ksm" when kube-state-metrics.fullnameOverride is unset.
*/}}
{{- define "lm-otel-container.ksmFullname" -}}
{{- $ksm := index .Values "kube-state-metrics" | default dict }}
{{- if $ksm.fullnameOverride }}
{{- $ksm.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else if $ksm.nameOverride }}
{{- printf "%s-%s" .Release.Name ($ksm.nameOverride | trunc 63 | trimSuffix "-") | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-kube-state-metrics" .Release.Name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
LM collector registration env for the cluster collector (lm-otel type only).
Cluster collector is StatefulSet-only, so registration uses the stable pod ordinal.
*/}}
{{- define "lm-otel-container.clusterOtelNameEnv" -}}
{{- if eq .Values.collector.type "lm-otel" }}
- name: LOGICMONITOR_OTEL_NAME
  value: "$(CLUSTER_NAME)_cluster_$(MY_POD_ORDINAL)"
{{- end }}
{{- end }}

{{/*
Fail fast validation - invoked from templates/validate.yaml
*/}}
{{- define "lm-otel-container.validateRequiredValues" -}}
{{- if not (include "lm-otel-container.account" .) }}
{{- fail "lm-otel-container: portalName or global.account is required" }}
{{- end }}
{{- if .Values.operatorFramework.enabled }}
{{- include "lm-otel-container.validateOperatorValues" . }}
{{- else }}
{{- include "lm-otel-container.validateCollectorValues" . }}
{{- end }}
{{- end }}

{{/*
Operator mode: the operator owns the collectors, so only the values it needs
to start and authenticate are checked here.
*/}}
{{- define "lm-otel-container.validateOperatorValues" -}}
{{- if not .Values.clusterName }}
{{- fail "lm-otel-container: clusterName is required when operatorFramework.enabled is true" }}
{{- end }}
{{- if not .Values.global.userDefinedSecret }}
{{- if not (and .Values.global.accessID .Values.global.accessKey) }}
{{- fail "lm-otel-container: operatorFramework.enabled requires global.accessID and global.accessKey, or global.userDefinedSecret" }}
{{- end }}
{{- end }}
{{- if ne .Values.collector.type "lm-otel" }}
{{- fail "lm-otel-container: operatorFramework.enabled requires collector.type: lm-otel" }}
{{- end }}
{{- if .Values.ksm.bundled.enabled }}
{{- fail "lm-otel-container: set ksm.bundled.enabled to false when operatorFramework.enabled is true; the operator installs kube-state-metrics" }}
{{- end }}
{{- if not .Values.operatorFramework.image.repository }}
{{- fail "lm-otel-container: operatorFramework.image.repository is required" }}
{{- end }}
{{- end }}

{{- define "lm-otel-container.validateCollectorValues" -}}
{{- $hasToken := and .Values.auth.bearerToken (ne .Values.auth.bearerToken "") }}
{{- $hasExisting := and .Values.auth.existingSecret (ne .Values.auth.existingSecret "") }}
{{- if and $hasToken $hasExisting }}
{{- fail "lm-otel-container: set either auth.bearerToken or auth.existingSecret, not both" }}
{{- end }}
{{- if not (or $hasToken $hasExisting) }}
{{- fail "lm-otel-container: provide auth.bearerToken or auth.existingSecret" }}
{{- end }}
{{- if eq .Values.clusterIdentity.mode "explicit" }}
{{- if not (include "lm-otel-container.clusterName" .) }}
{{- fail "lm-otel-container: k8s.cluster.name (or legacy clusterName) is required when clusterIdentity.mode is explicit" }}
{{- end }}
{{- end }}
{{- if and .Values.ksm.url .Values.ksm.bundled.enabled }}
{{- fail "lm-otel-container: when ksm.url is set, set ksm.bundled.enabled to false (bundled kube-state-metrics is not installed with an external endpoint)" }}
{{- end }}
{{- if and .Values.clusterCollector.enabled (not .Values.ksm.url) (not .Values.ksm.bundled.enabled) }}
{{- fail "lm-otel-container: cluster collector requires kube-state-metrics - set ksm.url (external) or ksm.bundled.enabled true (bundled sub-chart)" }}
{{- end }}
{{- if and (hasKey .Values.clusterCollector "kind") (ne (.Values.clusterCollector.kind | default "StatefulSet") "StatefulSet") }}
{{- fail "lm-otel-container: clusterCollector.kind=Deployment is no longer supported; the cluster collector is StatefulSet-only" }}
{{- end }}
{{- if and .Values.controlPlaneMonitoring.enabled (not .Values.clusterCollector.enabled) }}
{{- fail "lm-otel-container: controlPlaneMonitoring requires clusterCollector.enabled true" }}
{{- end }}
{{- $supportedSignalCollector := or (eq .Values.collector.type "lm-otel") (eq .Values.collector.type "otel-collector-contrib") }}
{{- if not $supportedSignalCollector }}
{{- fail "lm-otel-container: collector.type must be lm-otel or otel-collector-contrib" }}
{{- end }}
{{- if and (or .Values.logs.enabled .Values.events.enabled .Values.traces.enabled) (not $supportedSignalCollector) }}
{{- fail "lm-otel-container: logs.enabled, events.enabled, and traces.enabled require collector.type: lm-otel or otel-collector-contrib" }}
{{- end }}
{{- if and .Values.traces.enabled (not .Values.clusterCollector.enabled) }}
{{- fail "lm-otel-container: traces.enabled requires clusterCollector.enabled true" }}
{{- end }}
{{- if and .Values.traces.enabled (not (or .Values.traces.otlpGrpc.enabled .Values.traces.otlpHttp.enabled)) }}
{{- fail "lm-otel-container: traces.enabled requires traces.otlpGrpc.enabled or traces.otlpHttp.enabled" }}
{{- end }}
{{- if and .Values.traces.enabled .Values.traces.tailSampling.enabled (empty .Values.traces.tailSampling.policies) }}
{{- fail "lm-otel-container: traces.tailSampling.enabled requires at least one traces.tailSampling.policies item" }}
{{- end }}
{{- if .Values.debugExporter.enabled }}
{{- $debugLogsPipeline := and .Values.debugExporter.logs.enabled $supportedSignalCollector (or .Values.logs.enabled .Values.events.enabled) }}
{{- if not (or .Values.debugExporter.metrics.enabled $debugLogsPipeline) }}
{{- fail "lm-otel-container: debugExporter.enabled requires debugExporter.metrics.enabled or an enabled logs/events pipeline" }}
{{- end }}
{{- end }}
{{- if .Values.diagnosticFileExporter.enabled }}
{{- if not (and $supportedSignalCollector (or .Values.logs.enabled .Values.events.enabled)) }}
{{- fail "lm-otel-container: diagnosticFileExporter.enabled requires logs.enabled or events.enabled" }}
{{- end }}
{{- if not .Values.diagnosticFileExporter.path }}
{{- fail "lm-otel-container: diagnosticFileExporter.path is required when diagnosticFileExporter.enabled=true" }}
{{- end }}
{{- end }}
{{- $additionalHostPathMounts := .Values.logs.additionalHostPathMounts | default (list) }}
{{- if and (not .Values.logs.enabled) (gt (len $additionalHostPathMounts) 0) }}
{{- fail "lm-otel-container: logs.additionalHostPathMounts requires logs.enabled=true" }}
{{- end }}
{{- if and .Values.agent.serviceAccount.create (eq (include "lm-otel-container.agentServiceAccountName" .) (include "lm-otel-container.serviceAccountName" .)) }}
{{- fail "lm-otel-container: agent.serviceAccount.name must differ from serviceAccount.name when creating a dedicated agent ServiceAccount" }}
{{- end }}
{{- $reservedVolumeNames := list "otel-config" "varlogpods" "varlogcontainers" "filelog-offsets" }}
{{- $seenAdditionalVolumeNames := dict }}
{{- range $mount := $additionalHostPathMounts }}
{{- $name := get $mount "name" | default "" }}
{{- if not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $name) }}
{{- fail (printf "lm-otel-container: logs.additionalHostPathMounts.name must be a DNS label: %q" $name) }}
{{- end }}
{{- if gt (len $name) 63 }}
{{- fail (printf "lm-otel-container: logs.additionalHostPathMounts.name must be at most 63 characters: %q" $name) }}
{{- end }}
{{- if has $name $reservedVolumeNames }}
{{- fail (printf "lm-otel-container: logs.additionalHostPathMounts.name conflicts with an existing chart volume: %q" $name) }}
{{- end }}
{{- if hasKey $seenAdditionalVolumeNames $name }}
{{- fail (printf "lm-otel-container: duplicate logs.additionalHostPathMounts.name: %q" $name) }}
{{- end }}
{{- $_ := set $seenAdditionalVolumeNames $name true }}
{{- $hostPath := get $mount "hostPath" | default "" }}
{{- if not (regexMatch "^/" $hostPath) }}
{{- fail (printf "lm-otel-container: logs.additionalHostPathMounts.hostPath must be an absolute path: %q" $hostPath) }}
{{- end }}
{{- $mountPath := get $mount "mountPath" | default "" }}
{{- if not (regexMatch "^/" $mountPath) }}
{{- fail (printf "lm-otel-container: logs.additionalHostPathMounts.mountPath must be an absolute path: %q" $mountPath) }}
{{- end }}
{{- end }}
{{- include "lm-otel-container.filtering.validate" . }}
{{- end }}

{{/*
OTTL helper: (ns == "a") or (ns == "b") for namespace allowlist membership
*/}}
{{- define "lm-otel-container.ottlNamespaceOrEquals" -}}
({{- range $i, $n := . }}{{ if $i }} or {{ end }}resource.attributes["k8s.namespace.name"] == {{ $n | quote }}{{ end }})
{{- end }}


{{/*
YAML list items for the KSM-only cluster metrics pipeline. KSM represents
cluster object state, so it must not share Kubernetes pod association with
connection-oriented control-plane telemetry.
*/}}
{{- define "lm-otel-container.clusterKsmMetricsReceivers" }}
            - prometheus/ksm
{{- end }}

{{/*
YAML list items for the non-KSM cluster metrics pipeline. This path preserves
the existing k8sattributes connection fallback for receivers that carry pod
connection context.
*/}}
{{- define "lm-otel-container.clusterPlatformMetricsReceivers" }}
{{- if and .Values.controlPlaneMonitoring.enabled .Values.controlPlaneMonitoring.components.controlPlane.enabled (or .Values.controlPlaneMonitoring.components.controlPlane.apiserver .Values.controlPlaneMonitoring.components.controlPlane.scheduler .Values.controlPlaneMonitoring.components.controlPlane.controllerManager .Values.controlPlaneMonitoring.components.controlPlane.etcd) }}
            - prometheus/control-plane
{{- end }}
{{- if and .Values.controlPlaneMonitoring.enabled .Values.controlPlaneMonitoring.components.coredns.enabled }}
            - prometheus/coredns
{{- end }}
{{- if and .Values.controlPlaneMonitoring.enabled .Values.controlPlaneMonitoring.components.kubeProxy.enabled }}
            - prometheus/kube-proxy
{{- end }}
{{- if .Values.collectorMetrics.enabled }}
            - prometheus/self
{{- end }}
{{- end }}

{{/*
Resolved LogicMonitor portal subdomain (portalName).
*/}}
{{- define "lm-otel-container.account" -}}
{{- .Values.portalName | default .Values.global.account }}
{{- end }}

{{- define "lm-otel-container.operator.name" -}}
{{- printf "%s-operator" (include "lm-otel-container.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "lm-otel-container.operator.labels" -}}
{{ include "lm-otel-container.labels" . }}
app.kubernetes.io/component: operator
{{- end }}

{{- define "lm-otel-container.operator.selectorLabels" -}}
{{ include "lm-otel-container.selectorLabels" . }}
app.kubernetes.io/component: operator
{{- end }}

{{/*
Secret holding the LMv1 API token (keys accessID, accessKey, account).
*/}}
{{- define "lm-otel-container.credentialsSecretName" -}}
{{- if .Values.global.userDefinedSecret }}
{{- .Values.global.userDefinedSecret }}
{{- else }}
{{- printf "%s-lm-credentials" (include "lm-otel-container.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "lm-otel-container.operator.backendURL" -}}
{{- if .Values.operatorFramework.backendURL }}
{{- .Values.operatorFramework.backendURL }}
{{- else }}
{{- printf "https://%s.%s/santaba/rest" (include "lm-otel-container.account" .) (.Values.portalDomain | default "logicmonitor.com") }}
{{- end }}
{{- end }}

{{/*
Absolute path where the OTel ConfigMap is mounted as a single file (subPath: config.yaml).
The container binary (createCollector) looks up external config at Getwd() + "/external_config.yaml".
The lm-otel image WORKDIR is /opt/logicmonitor, so the effective path is
/opt/logicmonitor/external_config.yaml. K8S_CONFIG_PATH uses the same file for lmotel.
*/}}
{{- define "lm-otel-container.configMountPath" -}}
/opt/logicmonitor/external_config.yaml
{{- end }}

{{/*
Full --config argument passed to the collector container.
For otel-collector-contrib this is consumed directly. For lm-otel, entrypoint.sh
starts lmotel with its generated config first; the file: form is passed through
and overlays the mounted Helm config so fields unsupported by createCollector are
still present in the effective Collector config.
*/}}
{{- define "lm-otel-container.configArgs" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
--config=file:{{ include "lm-otel-container.configMountPath" . }}
{{- else -}}
--config={{ include "lm-otel-container.configMountPath" . }}
{{- end -}}
{{- end }}

{{/*
Agent (DaemonSet) container image.
  lm-otel -> collector.lmOtelImage
  contrib -> agent.image
*/}}
{{- define "lm-otel-container.agentImage" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ printf "%s:%s" .Values.collector.lmOtelImage.repository .Values.collector.lmOtelImage.tag | quote }}
{{- else -}}
{{ printf "%s:%s" .Values.agent.image.repository .Values.agent.image.tag | quote }}
{{- end -}}
{{- end }}

{{/*
Agent (DaemonSet) image pull policy.
*/}}
{{- define "lm-otel-container.agentImagePullPolicy" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ .Values.collector.lmOtelImage.pullPolicy }}
{{- else -}}
{{ .Values.agent.image.pullPolicy }}
{{- end -}}
{{- end }}

{{/*
Cluster collector StatefulSet container image.
*/}}
{{- define "lm-otel-container.clusterImage" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ printf "%s:%s" .Values.collector.lmOtelImage.repository .Values.collector.lmOtelImage.tag | quote }}
{{- else -}}
{{ printf "%s:%s" .Values.clusterCollector.image.repository .Values.clusterCollector.image.tag | quote }}
{{- end -}}
{{- end }}

{{/*
Cluster collector image pull policy.
*/}}
{{- define "lm-otel-container.clusterImagePullPolicy" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ .Values.collector.lmOtelImage.pullPolicy }}
{{- else -}}
{{ .Values.clusterCollector.image.pullPolicy }}
{{- end -}}
{{- end }}

{{/*
Common environment variables injected into every collector container.
Includes all variables required by the lm-otel binary (lmotel) and by OTel
config YAML via ${env:...} substitution.
*/}}
{{- define "lm-otel-container.commonEnv" -}}
- name: LOGICMONITOR_ACCOUNT
  value: {{ include "lm-otel-container.account" . | quote }}
- name: LOGICMONITOR_DOMAIN
  value: {{ .Values.portalDomain | default "logicmonitor.com" | quote }}
- name: LM_BEARER_TOKEN
  valueFrom:
    secretKeyRef:
      name: {{ include "lm-otel-container.secretName" . }}
      key: {{ .Values.auth.secretKey }}
- name: LOGICMONITOR_BEARER_TOKEN
  valueFrom:
    secretKeyRef:
      name: {{ include "lm-otel-container.secretName" . }}
      key: {{ .Values.auth.secretKey }}
- name: LOGICMONITOR_OTEL_VERSION
  value: {{ .Values.otel.lmOtelVersion | quote }}
- name: CLUSTER_NAME
  value: {{ include "lm-otel-container.clusterName" . | quote }}
- name: K8S_LOG_LEVEL
  value: {{ .Values.otel.logLevel | quote }}
{{- if eq .Values.collector.type "lm-otel" }}
- name: K8S_MODE
  value: "true"
- name: K8S_CONFIG_PATH
  value: {{ include "lm-otel-container.configMountPath" . | quote }}
{{- end }}
{{- end }}

{{/*
UID/GID used by the init container that prepares filelog offset storage.
*/}}
{{- define "lm-otel-container.filelogStorageRunAsUser" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ printf "%d" (int64 .Values.agent.lmOtelRunAsUser) }}
{{- else -}}
{{ printf "%d" (int64 .Values.agent.otelContribRunAsUser) }}
{{- end -}}
{{- end }}

{{- define "lm-otel-container.filelogStorageRunAsGroup" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ printf "%d" (int64 .Values.agent.lmOtelRunAsGroup) }}
{{- else -}}
{{ printf "%d" (int64 .Values.agent.otelContribRunAsGroup) }}
{{- end -}}
{{- end }}

{{- define "lm-otel-container.filelogStorageInitImage" -}}
{{ printf "%s:%s" .Values.agent.filelogStorageInitImage.repository .Values.agent.filelogStorageInitImage.tag | quote }}
{{- end }}

{{/*
Host path for filelog offsets. Keep the collector's mount path stable while
isolating each Helm release's backing directory on a shared node.
*/}}
{{- define "lm-otel-container.filelogStorageHostPath" -}}
{{- default (printf "/var/lib/otelcol/file_storage/%s/%s" .Release.Namespace (include "lm-otel-container.fullname" .)) .Values.logs.storageHostPath -}}
{{- end }}
