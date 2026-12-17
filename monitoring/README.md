# Local monitoring

For the Helm-based deployment, see [Kubernetes monitoring](KUBERNETES.md).

This Compose setup is for local development. The course project still requires
deployment on Kubernetes using Helm; this setup does not satisfy that requirement.

From the project root, run:

```bash
docker compose -f compose.yaml -f compose.monitoring.yaml up -d --build
```

Use `sudo` if your Docker installation requires it. This starts the application,
Prometheus and Grafana. No latency or failure injection is enabled by these files.

- Application: http://localhost:8080
- Prometheus targets: http://localhost:9090/targets
- Grafana: http://localhost:3000

Grafana loads the `TODO Prometheus` data source and the `TODO System Monitoring`
dashboard in the `TODO System` folder from the files in `grafana/`. On a fresh
Grafana data volume, complete Grafana's initial login flow. Existing Grafana data
remains in the `grafana_data` volume. The provisioned dashboard and data source
use separate identifiers from the original manually configured dashboard and
data source, so both can coexist.

The dashboard contains:

- **Successful Todo Creations:** successful POST requests to `/api/todos` since
  each service process started. Deleting a task does not decrease this counter;
  restarting the service resets its counter. With multiple service instances,
  separate series can appear.
- **Avg Todo Read Response Time:** request-weighted mean duration of GET requests
  to `/api/todos`, calculated from rates of duration sum and request count and
  converted from seconds to milliseconds. It is not full browser loading time.

Prometheus scrapes every 15 seconds. Generate traffic in the application and wait
for collection. The creation metric may be absent until the first successful POST.
The average needs enough samples and GET traffic in its rate interval; `No data`
does not mean zero tasks or zero response time.

Dashboard titles, queries, layout and units were exported from the saved local
dashboard. Change the version-controlled JSON to update the provisioned copy;
UI changes cannot be saved to that copy. The original manual dashboard remains
editable. Removing the provisioning file does not delete the provisioned dashboard
because `disableDeletion` is enabled.

These provisioning mounts take effect when the Grafana container is recreated
with this Compose configuration. Grafana's database, user accounts and passwords
are not included in the exported dashboard.

Reference: [Grafana provisioning documentation](https://grafana.com/docs/grafana/latest/administration/provisioning/).
