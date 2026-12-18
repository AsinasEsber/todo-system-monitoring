#!/usr/bin/env python3
"""Read-only HTTP load with a temporary Helm latency setting and mandatory reset."""
import argparse
import json
import math
import signal
import statistics
import subprocess
import time
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KUBE = ["--kubeconfig", str(Path.home() / ".kube/todo-study.yaml"), "--context", "kind-todo-study"]
HELM = ["helm", "--kubeconfig", KUBE[1], "--kube-context", "kind-todo-study"]
KUBECTL = ["kubectl", *KUBE, "-n", "todo"]


def command(args, timeout=180):
    result = subprocess.run(args, cwd=ROOT, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=timeout)
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {' '.join(args)}\n{result.stdout}")
    return result.stdout


def log(message):
    print(datetime.now(timezone.utc).isoformat(), message, flush=True)


def deployment_latency():
    model = json.loads(command([*KUBECTL, "get", "deployment/todo-system-todo-service", "-o", "json"]))
    env = model["spec"]["template"]["spec"]["containers"][0]["env"]
    return int(next(x["value"] for x in env if x["name"] == "CHAOS_LATENCY_MS"))


def release_latency():
    values = json.loads(command([*HELM, "get", "values", "todo-system", "-n", "todo", "-o", "json"]))
    return int((values or {}).get("todoService", {}).get("chaos", {}).get("latencyMs", 0))


def apply_latency(value):
    log(f"Applying latencyMs={value} using Helm")
    command([*HELM, "upgrade", "--install", "todo-system", "./helm/todo-system",
             "--namespace", "todo", "--create-namespace",
             "-f", "./helm/environments/kind.yaml", "-f", "./helm/environments/study.yaml",
             "-f", "./helm/environments/monitoring.yaml", "--set-file",
             "monitoring.grafana.dashboard=monitoring/grafana/dashboards/todo-system-monitoring.json",
             "--set", f"todoService.chaos.latencyMs={value}",
             "--set", "todoService.chaos.failureRate=0", "--wait", "--timeout", "150s"], timeout=170)
    command([*KUBECTL, "rollout", "status", "deployment/todo-system-todo-service", "--timeout=90s"], 100)
    assert deployment_latency() == value


def restore():
    if deployment_latency() != 0 or release_latency() != 0:
        try:
            apply_latency(0)
        except Exception as error:
            # Keep the application safe even if Helm is unavailable or has a pending operation.
            log(f"Helm reset failed; resetting the Deployment directly: {error}")
            command([*KUBECTL, "set", "env", "deployment/todo-system-todo-service",
                     "CHAOS_LATENCY_MS=0", "CHAOS_FAILURE_RATE=0"])
            command([*KUBECTL, "rollout", "status", "deployment/todo-system-todo-service", "--timeout=90s"], 100)
            raise RuntimeError("Live Deployment reset to zero; Helm release still needs reconciliation") from error
    assert deployment_latency() == 0
    pods = json.loads(command([*KUBECTL, "get", "pods", "-l", "app.kubernetes.io/name=todo-service", "-o", "json"]))
    for pod in pods["items"]:
        if pod["metadata"].get("deletionTimestamp"):
            continue
        env = pod["spec"]["containers"][0]["env"]
        assert next(x["value"] for x in env if x["name"] == "CHAOS_LATENCY_MS") == "0"
    log("Verified: Deployment, Helm values and active Pods have latencyMs=0")


def prom_average():
    active = '(up{job="todo-service",namespace="todo"} == 1)'
    labels = '{job="todo-service",namespace="todo",method="GET",uri="/api/todos"}'
    numerator = f'sum(rate(http_server_requests_seconds_sum{labels}[1m]) and on(job,instance) {active})'
    denominator = f'sum(rate(http_server_requests_seconds_count{labels}[1m]) and on(job,instance) {active})'
    query = urllib.parse.urlencode({"query": f"1000 * ({numerator}) / ({denominator})"})
    with urllib.request.urlopen("http://localhost:9091/api/v1/query?" + query, timeout=10) as response:
        data = json.load(response)
    rows = data["data"]["result"]
    if not rows:
        raise RuntimeError("No Prometheus average available for the phase")
    value = float(rows[0]["value"][1])
    if not math.isfinite(value):
        raise RuntimeError("Prometheus average is not finite")
    return value


def measure(name, seconds):
    log(f"Phase {name}: {seconds}s, target 2 GET requests/s on localhost:8081")
    start = time.monotonic()
    samples, errors, served_by = [], [], {}
    while time.monotonic() - start < seconds:
        request_start = time.monotonic()
        try:
            with urllib.request.urlopen("http://localhost:8081/api/todos", timeout=5) as response:
                response.read()
                if response.status != 200:
                    raise RuntimeError(f"HTTP {response.status}")
                pod = response.headers.get("X-Served-By", "unknown")
                served_by[pod] = served_by.get(pod, 0) + 1
            samples.append((time.monotonic() - request_start) * 1000)
        except Exception as error:
            errors.append(str(error))
        remaining = seconds - (time.monotonic() - start)
        if remaining > 0:
            time.sleep(min(max(0, 0.5 - (time.monotonic() - request_start)), remaining))
    if not samples or errors:
        raise RuntimeError(f"Phase {name}: {len(samples)} successes, errors={errors}")
    result = {"phase": name, "duration_s": seconds, "successful_gets": len(samples),
              "http_errors": errors, "served_by": served_by,
              "client_mean_ms": statistics.mean(samples), "client_median_ms": statistics.median(samples),
              "prometheus_mean_ms": prom_average(), "finished_at": datetime.now(timezone.utc).isoformat()}
    log(json.dumps(result))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--restore-only", action="store_true")
    args = parser.parse_args()
    if args.restore_only:
        restore()
        return
    if args.output.exists():
        raise RuntimeError("Output exists; choose a new experiment file")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    if deployment_latency() != 0 or release_latency() != 0:
        raise RuntimeError("Experiment requires an initial latency setting of zero")
    results = {"started_at": datetime.now(timezone.utc).isoformat(), "latency_ms": 300,
               "delayed_measurement_s": 120, "traffic": "2 GET/s, no task mutations", "phases": []}

    def save():
        args.output.write_text(json.dumps(results, indent=2) + "\n")

    def interrupted(signum, frame):
        raise InterruptedError(f"Interrupted by signal {signum}")

    for signum in (signal.SIGTERM, signal.SIGINT):
        signal.signal(signum, interrupted)
    try:
        results["phases"].append(measure("before", 75))
        save()
        apply_latency(300)
        results["delay_ready_at"] = datetime.now(timezone.utc).isoformat()
        try:
            results["phases"].append(measure("delay", 120))
            save()
        finally:
            restore()
            results["delay_reset_verified_at"] = datetime.now(timezone.utc).isoformat()
            save()
        results["phases"].append(measure("recovery", 75))
        results["completed"] = True
    except Exception as error:
        results["error"] = str(error)
        raise
    finally:
        restore()
        results["finished_at"] = datetime.now(timezone.utc).isoformat()
        save()


if __name__ == "__main__":
    main()
