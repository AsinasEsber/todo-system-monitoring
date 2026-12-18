"""Cleanup regression checks; these tests never contact Kubernetes or send traffic."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / "scripts/study/latency-demo.py"
SPEC = importlib.util.spec_from_file_location("latency_demo", SOURCE)
demo = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(demo)


class CleanupTests(unittest.TestCase):
    def test_already_restored_does_not_upgrade_again(self):
        pods = {"items": [{"metadata": {}, "spec": {"containers": [{"env": [
            {"name": "CHAOS_LATENCY_MS", "value": "0"}
        ]}]}}]}
        with patch.object(demo, "deployment_latency", return_value=0), \
             patch.object(demo, "release_latency", return_value=0), \
             patch.object(demo, "command", return_value=json.dumps(pods)), \
             patch.object(demo, "apply_latency") as apply, patch.object(demo, "log"):
            demo.restore()
            apply.assert_not_called()

    def test_helm_reset_failure_resets_live_deployment_and_reports_reconciliation(self):
        with patch.object(demo, "deployment_latency", return_value=300), \
             patch.object(demo, "apply_latency", side_effect=RuntimeError("Helm pending")), \
             patch.object(demo, "command", return_value="") as command, patch.object(demo, "log"):
            with self.assertRaisesRegex(RuntimeError, "Helm release still needs reconciliation"):
                demo.restore()
            args = command.call_args_list[0].args[0]
            self.assertIn("CHAOS_LATENCY_MS=0", args)
            self.assertIn("CHAOS_FAILURE_RATE=0", args)
            self.assertIn("rollout", command.call_args_list[1].args[0])

    def test_failed_delay_measurement_still_resets_and_records_failure(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / "results.json"
            with patch("sys.argv", [str(SOURCE), "--output", str(output)]), \
                 patch.object(demo, "deployment_latency", return_value=0), \
                 patch.object(demo, "release_latency", return_value=0), \
                 patch.object(demo, "measure", side_effect=[{"phase": "before"}, RuntimeError("traffic failed")]), \
                 patch.object(demo, "apply_latency") as apply, \
                 patch.object(demo, "restore") as restore, patch.object(demo.signal, "signal"):
                with self.assertRaisesRegex(RuntimeError, "traffic failed"):
                    demo.main()
                apply.assert_called_once_with(300)
                self.assertEqual(restore.call_count, 2)
            result = json.loads(output.read_text())
            self.assertEqual(result["error"], "traffic failed")
            self.assertIn("delay_reset_verified_at", result)
            self.assertNotIn("completed", result)


if __name__ == "__main__":
    unittest.main()
