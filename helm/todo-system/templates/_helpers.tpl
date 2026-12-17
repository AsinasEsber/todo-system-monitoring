{{/* Chart name, overridable. */}}
{{- define "todo-system.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Release-scoped base name. Release "todo-system" -> "todo-system"; release "demo" -> "demo-todo-system".
*/}}
{{- define "todo-system.fullname" -}}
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

{{/* Resource name of one component. Usage: include "todo-system.componentName" (dict "root" $ "component" "frontend") */}}
{{- define "todo-system.componentName" -}}
{{- printf "%s-%s" (include "todo-system.fullname" .root) .component | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/* Labels shared by every resource of the release (without instance, see below). */}}
{{- define "todo-system.commonLabels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/part-of: {{ include "todo-system.name" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/* Labels of release-wide resources that belong to no single component. */}}
{{- define "todo-system.labels" -}}
{{ include "todo-system.commonLabels" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/* Immutable selector labels of one component. Never add changing values (versions) here. */}}
{{- define "todo-system.selectorLabels" -}}
app.kubernetes.io/name: {{ .component }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- end }}

{{/* All labels of one component. Optional key "image" adds app.kubernetes.io/version. */}}
{{- define "todo-system.componentLabels" -}}
{{ include "todo-system.commonLabels" .root }}
{{ include "todo-system.selectorLabels" . }}
app.kubernetes.io/component: {{ .component }}
{{- with .image }}
app.kubernetes.io/version: {{ include "todo-system.imageVersion" (dict "root" $.root "image" .) | quote }}
{{- end }}
{{- end }}

{{/* Image version: tag, defaulting to the chart's appVersion. */}}
{{- define "todo-system.imageVersion" -}}
{{- default .root.Chart.AppVersion .image.tag }}
{{- end }}

{{/* Image reference: repository@digest if a digest is set (immutable), else repository:tag. */}}
{{- define "todo-system.image" -}}
{{- if .image.digest }}
{{- printf "%s@%s" .image.repository .image.digest }}
{{- else }}
{{- printf "%s:%s" .image.repository (include "todo-system.imageVersion" .) }}
{{- end }}
{{- end }}

{{/* Name of the Secret with the database passwords. */}}
{{- define "todo-system.databaseSecret" -}}
{{- default (include "todo-system.componentName" (dict "root" . "component" "database")) .Values.postgres.auth.existingSecret }}
{{- end }}

{{/* Postgres host:port, in-chart or external. */}}
{{- define "todo-system.postgresAddress" -}}
{{- if .Values.postgres.enabled }}
{{- printf "%s:5432" (include "todo-system.componentName" (dict "root" . "component" "postgres")) }}
{{- else }}
{{- printf "%s:%v" (required "postgres.external.host is required when postgres.enabled=false" .Values.postgres.external.host) .Values.postgres.external.port }}
{{- end }}
{{- end }}

{{/* NATS client URL, in-chart or external. */}}
{{- define "todo-system.natsUrl" -}}
{{- if .Values.nats.enabled }}
{{- printf "nats://%s:4222" (include "todo-system.componentName" (dict "root" . "component" "nats")) }}
{{- else }}
{{- required "nats.externalUrl is required when nats.enabled=false" .Values.nats.externalUrl }}
{{- end }}
{{- end }}

{{/* Fully qualified Service URL. nginx resolves upstreams itself and ignores DNS search domains. */}}
{{- define "todo-system.serviceUrl" -}}
{{- printf "http://%s.%s.svc.%s:8080" (include "todo-system.componentName" .) .root.Release.Namespace .root.Values.clusterDomain }}
{{- end }}

{{- define "todo-system.podSecurityContext" -}}
runAsNonRoot: true
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{- define "todo-system.containerSecurityContext" -}}
allowPrivilegeEscalation: false
capabilities:
  drop: ["ALL"]
{{- end }}

{{/*
PVC template labels are immutable. Older charts included helm.sh/chart here,
so preserve those labels on upgrades. New installations use stable selectors.
*/}}
{{- define "todo-system.postgresClaimLabels" -}}
{{- $name := include "todo-system.componentName" (dict "root" . "component" "postgres") }}
{{- $existing := lookup "apps/v1" "StatefulSet" .Release.Namespace $name }}
{{- if $existing }}
{{- range $existing.spec.volumeClaimTemplates }}
{{- if eq .metadata.name "data" }}
{{- default dict .metadata.labels | toYaml }}
{{- end }}
{{- end }}
{{- else }}
{{- include "todo-system.selectorLabels" (dict "root" . "component" "postgres") }}
{{- end }}
{{- end }}

{{/*
Pod annotation that changes whenever the chart-managed database Secret changes. Env vars from Secrets
are read only at container start, so a changed Secret needs new Pods. Empty when existingSecret is used.
*/}}
{{- define "todo-system.secretChecksum" -}}
checksum/database-secret: {{ include (print .Template.BasePath "/database-secret.yaml") . | sha256sum }}
{{- end }}
