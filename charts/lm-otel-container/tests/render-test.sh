#!/usr/bin/env bash
# Template tests for operator mode. Requires helm and a built charts/ directory
# (helm dependency build).
set -euo pipefail

chart="$(cd "$(dirname "$0")/.." && pwd)"
failures=0

kinds() {
  grep -E '^kind: ' | awk '{print $2}' | sort
}

expect() {
  local name="$1" cond="$2"
  if eval "$cond"; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    failures=$((failures + 1))
  fi
}

expect_fail() {
  local name="$1" message="$2"
  shift 2
  local out
  if out="$(helm template t "$chart" "$@" 2>&1)"; then
    echo "FAIL $name (rendered without error)"
    failures=$((failures + 1))
  elif grep -qF "$message" <<<"$out"; then
    echo "ok   $name"
  else
    echo "FAIL $name (wrong error: $(tail -1 <<<"$out"))"
    failures=$((failures + 1))
  fi
}

operator="$(helm template t "$chart" -f "$chart/tests/operator-mode-values.yaml")"
operator_kinds="$(kinds <<<"$operator")"

expect "operator mode renders the CRD" 'grep -qx CustomResourceDefinition <<<"$operator_kinds"'
expect "operator mode renders the operator Deployment" 'grep -qx Deployment <<<"$operator_kinds"'
expect "operator mode renders no DaemonSet" '! grep -qx DaemonSet <<<"$operator_kinds"'
expect "operator mode renders no StatefulSet" '! grep -qx StatefulSet <<<"$operator_kinds"'
expect "operator mode renders no ConfigMap" '! grep -qx ConfigMap <<<"$operator_kinds"'
expect "operator mode renders one Secret" '[ "$(grep -cx Secret <<<"$operator_kinds")" = 1 ]'
expect "credentials Secret holds the LMv1 pair" 'grep -q "accessID: \"ci-access-id\"" <<<"$operator" && grep -q "accessKey: \"ci-access-key\"" <<<"$operator"'
expect "no bearer token is rendered" '! grep -q bearer-token <<<"$operator"'
expect "backend URL derives from global.account" 'grep -q "https://testportal.logicmonitor.com/santaba/rest" <<<"$operator"'

user_secret="$(helm template t "$chart" -f "$chart/tests/operator-mode-values.yaml" \
  --set global.accessID= --set global.accessKey= --set global.userDefinedSecret=lm-creds)"
expect "userDefinedSecret skips the chart Secret" '! grep -qx Secret <<<"$(kinds <<<"$user_secret")"'
expect "userDefinedSecret is referenced" 'grep -q "name: lm-creds" <<<"$user_secret"'

expect_fail "operator mode needs the LMv1 pair" "requires global.accessID and global.accessKey" \
  -f "$chart/tests/operator-mode-values.yaml" --set global.accessKey=
expect_fail "operator mode needs lm-otel" "requires collector.type: lm-otel" \
  -f "$chart/tests/operator-mode-values.yaml" --set collector.type=otel-collector-contrib
expect_fail "operator mode needs bundled KSM off" "set ksm.bundled.enabled to false" \
  -f "$chart/tests/operator-mode-values.yaml" --set ksm.bundled.enabled=true
expect_fail "operator mode needs clusterName" "/clusterName" \
  -f "$chart/tests/operator-mode-values.yaml" --set clusterName=

direct="$(helm template t "$chart" -f "$chart/ci/base-sanity-values.yaml")"
direct_kinds="$(kinds <<<"$direct")"
expect "direct mode still renders the DaemonSet" 'grep -qx DaemonSet <<<"$direct_kinds"'
expect "direct mode renders no CRD" '! grep -qx CustomResourceDefinition <<<"$direct_kinds"'
expect_fail "direct mode still needs a bearer token" "provide auth.bearerToken or auth.existingSecret" \
  -f "$chart/ci/base-sanity-values.yaml" --set auth.bearerToken=

if [ "$failures" -gt 0 ]; then
  echo "$failures failure(s)"
  exit 1
fi
echo "all passed"
