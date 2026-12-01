{{/*
LogicMonitor log/event ingest helpers.

Both lmexporter and upstream logicmonitor exporter can send logs directly in
k8s mode. The transforms below add logsource and identity fields while removing
file path fields from log records. lmextension is lm-otel-only and loads install.yaml collector
metadata for fleet/log ingest behavior when islogsenabled is true.
*/}}

{{/*
lmextension block - include under extensions for lm-otel fleet/log ingest behavior.
Omit filepath to use the default install.yaml next to the lmotel binary (../config/install.yaml).
*/}}
{{- define "lm-otel-container.lmExtension" -}}
lmextension:
  backend:
    endpoint: https://${env:LOGICMONITOR_ACCOUNT}.${env:LOGICMONITOR_DOMAIN}/santaba/api
  islogsenabled: true
  properties:
    system.collector.type: otel
    type: opentelemetry
{{- end }}

{{/*
Copy resource identity to log-record attributes after enrichment and filtering.
The original resource attributes remain available to resource mapping.
*/}}
{{- define "lm-otel-container.logIdentityStatements" -}}
{{- range $key := list "k8s.cluster.name" "deployment.environment.name" "k8s.namespace.name" "k8s.pod.name" "k8s.pod.uid" "k8s.container.name" "k8s.deployment.name" "k8s.statefulset.name" "k8s.daemonset.name" "k8s.job.name" "k8s.cronjob.name" }}
{{- if not (and $.event (eq $key "k8s.container.name")) }}
- set(attributes["{{ $key }}"], resource.attributes["{{ $key }}"]) where resource.attributes["{{ $key }}"] != nil
{{- end }}
{{- end }}
{{- end }}

{{/*
Map filelog attributes to fields LogicMonitor log ingest can use.
logSourceId is optional in k8s mode and is rendered only when explicitly
configured.
*/}}
{{- define "lm-otel-container.transformLmFilelog" -}}
transform/lm_filelog:
  error_mode: ignore
  log_statements:
    - context: log
      statements:
        - set(attributes["type"], {{ default "logs" .Values.logs.type | quote }})
        - set(attributes["logtype"], {{ default "container_logs" .Values.logs.logType | quote }})
        - delete_key(attributes, "log.file.path")
        - delete_key(attributes, "log.file.name")
        - delete_key(attributes, "filename")
        - delete_key(attributes, "_filepath")
        - set(attributes["_lm.logsource_type"], "logfile")
{{ include "lm-otel-container.logIdentityStatements" (dict "event" false) | nindent 8 }}
{{- if .Values.logs.logSourceId }}
        - set(attributes["_lm.logsource_id"], {{ .Values.logs.logSourceId | quote }})
{{- end }}
{{- if .Values.logs.logSourceName }}
        - set(attributes["_lm.logsource_name"], {{ default "k8s-container-logs" .Values.logs.logSourceName | quote }})
{{- end }}
{{- end }}

{{/*
Prepare Kubernetes Events for enrichment and filtering. The receiver stores
the involved object in k8s.object.* resource attributes. Mirror Pod identity
for k8sattributes, and direct workload object names for workload filters.
*/}}
{{- define "lm-otel-container.transformLmK8sEventPodAttrs" -}}
transform/lm_k8s_event_pod_attrs:
  error_mode: ignore
  log_statements:
    - context: log
      statements:
        - set(resource.attributes["k8s.namespace.name"], attributes["k8s.namespace.name"]) where attributes["k8s.namespace.name"] != nil
        - delete_key(resource.attributes, "k8s.namespace.name") where resource.attributes["k8s.namespace.name"] == ""
{{- range $kind, $attribute := dict "Deployment" "k8s.deployment.name" "StatefulSet" "k8s.statefulset.name" "DaemonSet" "k8s.daemonset.name" "Job" "k8s.job.name" "CronJob" "k8s.cronjob.name" }}
        - set(resource.attributes["{{ $attribute }}"], resource.attributes["k8s.object.name"]) where resource.attributes["k8s.object.kind"] == "{{ $kind }}" and resource.attributes["k8s.object.name"] != nil
{{- end }}
        - set(resource.attributes["k8s.pod.name"], resource.attributes["k8s.object.name"]) where resource.attributes["k8s.object.kind"] == "Pod" and resource.attributes["k8s.object.name"] != nil
        - set(resource.attributes["k8s.pod.uid"], resource.attributes["k8s.object.uid"]) where resource.attributes["k8s.object.kind"] == "Pod" and resource.attributes["k8s.object.uid"] != nil
        - set(resource.attributes["k8s.container.name"], resource.attributes["k8s.object.fieldpath"]) where resource.attributes["k8s.object.kind"] == "Pod" and resource.attributes["k8s.object.fieldpath"] != nil and IsMatch(resource.attributes["k8s.object.fieldpath"], "^spec\\.containers\\{[^}]+\\}$")
        - replace_pattern(resource.attributes["k8s.container.name"], "^spec\\.containers\\{([^}]*)\\}$", "$1") where resource.attributes["k8s.container.name"] != nil
{{- end }}

{{/*
k8seventsreceiver emits event messages as log bodies. Keep the logsource fields
and expose involved-object identity for non-Pod events.
*/}}
{{- define "lm-otel-container.transformLmK8sEvents" -}}
transform/lm_k8s_events:
  error_mode: ignore
  log_statements:
    - context: log
      statements:
        - set(attributes["type"], {{ default "events" .Values.events.type | quote }})
        - delete_key(attributes, "log.file.path")
        - delete_key(attributes, "log.file.name")
        - delete_key(attributes, "filename")
        - delete_key(attributes, "_filepath")
        - set(attributes["_lm.logsource_type"], "logfile")
{{ include "lm-otel-container.logIdentityStatements" (dict "event" true) | nindent 8 }}
        - delete_key(attributes, "k8s.container.name")
        - set(attributes["k8s.container.name"], resource.attributes["k8s.object.fieldpath"]) where resource.attributes["k8s.object.kind"] == "Pod" and resource.attributes["k8s.object.fieldpath"] != nil and IsMatch(resource.attributes["k8s.object.fieldpath"], "^spec\\.containers\\{[^}]+\\}$")
        - replace_pattern(attributes["k8s.container.name"], "^spec\\.containers\\{([^}]+)\\}$", "$1") where attributes["k8s.container.name"] != nil
        - delete_key(resource.attributes, "container.image.name") where attributes["k8s.container.name"] == nil or resource.attributes["k8s.container.name"] == nil or resource.attributes["k8s.container.name"] != attributes["k8s.container.name"]
        - delete_key(resource.attributes, "container.image.tag") where attributes["k8s.container.name"] == nil or resource.attributes["k8s.container.name"] == nil or resource.attributes["k8s.container.name"] != attributes["k8s.container.name"]
        - delete_key(resource.attributes, "k8s.container.name") where attributes["k8s.container.name"] == nil
        - set(resource.attributes["k8s.container.name"], attributes["k8s.container.name"]) where attributes["k8s.container.name"] != nil
        - set(attributes["k8s.object.kind"], resource.attributes["k8s.object.kind"]) where resource.attributes["k8s.object.kind"] != nil and resource.attributes["k8s.object.kind"] != "Pod"
        - set(attributes["k8s.object.name"], resource.attributes["k8s.object.name"]) where resource.attributes["k8s.object.kind"] != nil and resource.attributes["k8s.object.kind"] != "Pod" and resource.attributes["k8s.object.name"] != nil
        - set(attributes["k8s.object.uid"], resource.attributes["k8s.object.uid"]) where resource.attributes["k8s.object.kind"] != nil and resource.attributes["k8s.object.kind"] != "Pod" and resource.attributes["k8s.object.uid"] != nil
{{- range $kind, $attribute := dict "Deployment" "k8s.deployment.name" "StatefulSet" "k8s.statefulset.name" "DaemonSet" "k8s.daemonset.name" "Job" "k8s.job.name" "CronJob" "k8s.cronjob.name" }}
        - delete_key(attributes, "{{ $attribute }}") where resource.attributes["k8s.object.kind"] == "{{ $kind }}" and attributes["{{ $attribute }}"] != nil and attributes["{{ $attribute }}"] == attributes["k8s.object.name"]
{{- end }}
        # Serialize the map as JSON so the portal keeps one record-level field.
        - set(cache["event_details"], ParseJSON("{}"))
{{- range $field := list "name" "uid" "type" "action" "count" "start_time" "reporting_controller" "reporting_instance" }}
        - set(cache["event_details"]["{{ $field }}"], attributes["k8s.event.{{ $field }}"]) where attributes["k8s.event.{{ $field }}"] != nil
{{- end }}
        - set(cache["event_details"]["type"], severity_text) where cache["event_details"]["type"] == nil and severity_text != ""
        - set(attributes["k8s.event.details"], String(cache["event_details"]))
{{- range $field := list "name" "uid" "type" "action" "count" "start_time" "reporting_controller" "reporting_instance" }}
        - delete_key(attributes, "k8s.event.{{ $field }}") where IsString(attributes["k8s.event.details"]) and cache["event_details"]["{{ $field }}"] != nil
{{- end }}
{{- if .Values.events.logSourceId }}
        - set(attributes["_lm.logsource_id"], {{ .Values.events.logSourceId | quote }})
{{- end }}
{{- if .Values.events.logSourceName }}
        - set(attributes["_lm.logsource_name"], {{ default "k8s-events" .Values.events.logSourceName | quote }})
{{- end }}
{{- end }}

{{/*
lmexporter block shared by lm-otel agent/cluster logs, events, and traces.
*/}}
{{- define "lm-otel-container.lmExporter" -}}
lmexporter:
  url: "https://${env:LOGICMONITOR_ACCOUNT}.${env:LOGICMONITOR_DOMAIN}/rest"
  headers:
    Authorization: "Bearer ${env:LOGICMONITOR_BEARER_TOKEN}"
{{- end }}

{{/*
Upstream OpenTelemetry Collector Contrib LogicMonitor exporter.
Used for logs, Kubernetes Events, and traces when collector.type is
otel-collector-contrib. Fleet management remains lm-otel/lmextension only.
*/}}
{{- define "lm-otel-container.logicmonitorContribExporter" -}}
logicmonitor:
  endpoint: "https://${env:LOGICMONITOR_ACCOUNT}.${env:LOGICMONITOR_DOMAIN}/rest"
  headers:
    Authorization: "Bearer ${env:LOGICMONITOR_BEARER_TOKEN}"
  logs:
    resource_mapping_op: "OR"
{{- end }}

{{- define "lm-otel-container.logicmonitorSignalExporter" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
{{ include "lm-otel-container.lmExporter" . }}
{{- else -}}
{{ include "lm-otel-container.logicmonitorContribExporter" . }}
{{- end -}}
{{- end }}

{{- define "lm-otel-container.logicmonitorSignalExporterName" -}}
{{- if eq .Values.collector.type "lm-otel" -}}
lmexporter
{{- else -}}
logicmonitor
{{- end -}}
{{- end }}
