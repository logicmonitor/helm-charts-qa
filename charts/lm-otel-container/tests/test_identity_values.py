#!/usr/bin/env python3
"""Verify OTel identity values and compatibility with existing releases."""
import subprocess
import unittest
from pathlib import Path

CHART = Path(__file__).resolve().parent.parent
BASE = ["helm", "template", "identity-test", str(CHART),
        "--set", "portalName=example", "--set", "auth.existingSecret=test",
        "--set", "logs.enabled=true", "--set", "events.enabled=true",
        "--set", "traces.enabled=true"]


def render(*settings, check=True):
    command = BASE.copy()
    for setting in settings:
        command.extend(["--set-string", setting])
    return subprocess.run(command, capture_output=True, text=True, check=check)


class IdentityValuesTest(unittest.TestCase):
    def test_new_and_legacy_values_render_identically(self):
        old = render("clusterName=test-cluster", "environment=staging").stdout
        new = render(r"k8s\.cluster\.name=test-cluster",
                     r"deployment\.environment\.name=staging").stdout
        self.assertEqual(old, new)
        self.assertIn('key: k8s.cluster.name', new)
        self.assertIn('key: deployment.environment.name', new)
        self.assertIn('name: test-cluster-agent-otel-config', new)

    def test_new_values_override_legacy_values(self):
        combined = render("clusterName=old-cluster", "environment=old-env",
                          r"k8s\.cluster\.name=new-cluster",
                          r"deployment\.environment\.name=new-env").stdout
        expected = render(r"k8s\.cluster\.name=new-cluster",
                          r"deployment\.environment\.name=new-env").stdout
        self.assertEqual(combined, expected)

    def test_cloud_auto_keeps_fallback_and_environment(self):
        old = render("clusterIdentity.mode=cloudAuto",
                     "clusterIdentity.fallbackClusterName=fallback",
                     "environment=staging").stdout
        new = render("clusterIdentity.mode=cloudAuto",
                     "clusterIdentity.fallbackClusterName=fallback",
                     r"deployment\.environment\.name=staging").stdout
        self.assertEqual(old, new)
        self.assertIn('value: ${env:LM_CLUSTER_FALLBACK}', new)

    def test_explicit_mode_requires_cluster_name(self):
        result = render(check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("k8s.cluster.name", result.stderr)

    def test_removed_legacy_values_have_no_effect(self):
        name = r"k8s\.cluster\.name=test-cluster"
        current = render(name).stdout
        legacy = render(name, "logs.type=logs", "events.type=events",
                        "events.syntheticFilename=/tmp/old-events.log",
                        "ksm.extraArgs[0]=ignored",
                        "filtering.includeResources[0]=pods",
                        "filtering.excludeResources[0]=jobs").stdout
        self.assertEqual(current, legacy)


if __name__ == "__main__":
    unittest.main()
