#!/usr/bin/env python3
"""Check Helm's KSM filters against native KSM labels for all workload types."""
import subprocess
import unittest
from pathlib import Path

CHART = Path(__file__).resolve().parent.parent
BASE = ["helm", "template", "ksm-filter-test", str(CHART),
        "--set", "portalName=example", "--set", r"k8s\.cluster\.name=test",
        "--set", "auth.existingSecret=test", "--set", "logs.enabled=true",
        "--set", "events.enabled=true"]


def render(*values):
    command = BASE.copy()
    for key, value in values:
        command.extend(["--set", f"{key}={value}"])
    return subprocess.check_output(command, text=True, stderr=subprocess.PIPE)


class KsmFilterRenderTest(unittest.TestCase):
    def test_native_filters_and_other_signal_filters(self):
        dimensions = [("Namespaces", "namespace", "k8s.namespace.name"),
                      ("Deployments", "deployment", "k8s.deployment.name"),
                      ("StatefulSets", "statefulset", "k8s.statefulset.name"),
                      ("DaemonSets", "daemonset", "k8s.daemonset.name"),
                      ("Jobs", "job_name", "k8s.job.name"),
                      ("CronJobs", "cronjob", "k8s.cronjob.name")]
        for dimension, raw, resource in dimensions:
            for mode in ("include", "exclude"):
                with self.subTest(dimension=dimension, mode=mode):
                    output = render((f"filtering.{mode}{dimension}[0]", "target"))
                    self.assertNotIn("transform/ksmnormalize", output)
                    self.assertIn(f'IsMatch(metric.name, "^kube_") and attributes["{raw}"]', output)
                    self.assertIn(f'resource.attributes["{resource}"]', output)

    def test_metrics_filter_switch(self):
        output = render(("filtering.includeJobs[0]", "target"),
                        ("filtering.includeMetrics[0]", "kube_job_status_active"),
                        ("filtering.applyTo.metrics", "false"))
        self.assertNotIn("transform/ksmnormalize", output)
        self.assertNotIn("filter/ksm:", output)
        self.assertNotIn("metric_relabel_configs:", output)
        self.assertIn('resource.attributes["k8s.job.name"]', output)

    def test_metric_name_filters_remain(self):
        output = render(("filtering.includeMetrics[0]", "kube_pod_info"),
                        ("filtering.excludeMetrics[0]", "kube_node_info"))
        self.assertIn('IsMatch(metric.name, "kube_node_info")', output)
        self.assertIn('not IsMatch(metric.name, "^(kube_pod_info)$")', output)
        self.assertIn("metric_relabel_configs:", output)


if __name__ == "__main__":
    unittest.main()
