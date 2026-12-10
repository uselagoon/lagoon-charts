# Lagoon Logging Helm Chart

This chart installs a logging system that will collect and route logs.

Logs are collated into a single index per lagoon project.

## Requirements

- Helm 3.2.1 or newer

## How to install

Run these commands in the `charts/` directory (above `lagoon-logging/`).

1. Obtain dependency.

   ```
   helm repo add banzaicloud-stable https://kubernetes-charts.banzaicloud.com
   helm dependency build lagoon-logging
   ```

2. Create a `lagoon-logging.values.yaml` file inside `charts/` directory containing these fields with the relevant values added.
   For required values and documentation see the comment block at the end of the chart's `values.yaml`.

   **OpenShift only**

   You must set allow the fluentbit pods to run in privileged mode, and enable the haproxy logs collector:

   ```
   fluentbitPrivileged: true
   openshiftHaproxyLogsCollector:
     enabled: true
   ```

3. Test installation.

   ```
   helm template --debug --namespace lagoon-logging -f ./lagoon-logging.values.yaml lagoon-logging lagoon-logging
   ```

   ```
   helm upgrade --dry-run --install --debug --create-namespace --namespace lagoon-logging -f ./lagoon-logging.values.yaml lagoon-logging lagoon-logging
   ```

4. Run installation.
   ```
   helm upgrade --install --debug --create-namespace --namespace lagoon-logging -f ./lagoon-logging.values.yaml lagoon-logging lagoon-logging
   ```

   **OpenShift only**

   Give the various serviceaccounts permissions required:
   ```
   oc project lagoon-logging

   # fluentd statefulset serviceaccount (logging-operator chart)
   oc adm policy add-scc-to-user nonroot -z lagoon-logging-fluentd

   # fluentbit daemonset serviceaccount (logging-operator chart)
   oc adm policy add-scc-to-user privileged -z lagoon-logging-fluentbit

   # logs-dispatcher statefulset serviceaccount (lagoon-logging chart)
   oc adm policy add-scc-to-user anyuid -z lagoon-logging-logs-dispatcher
   ```

   And make the project network global:
   ```
   oc adm pod-network make-projects-global lagoon-logging
   ```

5. Update application-logs and router-logs services

   The `application-logs` service in the `lagoon` namespace needs to be updated to point to the `lagoon-logging-logs-dispatcher` service in the `lagoon-logging` namespace (or wherever you've installed it).

## View logs

### For namespaces without a lagoon.sh/project label

Logs will appear in indices matching these patterns:

```
application-logs-*_$CLUSTERNAME-*
container-logs-*_$CLUSTERNAME-*
router-logs-*_$CLUSTERNAME-*
```

e.g. if `clusterName: test1`

```
application-logs-*_test1-*
container-logs-*_test1-*
router-logs-*_test1-*
```

### For namespaces with a lagoon.sh/project label

Logs will appear in indices matching these patterns:

```
application-logs-$PROJECT-*
container-logs-$PROJECT-*
router-logs-$PROJECT-*
```

e.g. if `lagoon.sh/project: drupal-example`

```
application-logs-drupal-example-*
container-logs-drupal-example-*
router-logs-drupal-example-*
```

## How to upgrade

NOTE: If the `logging-operator` chart upgrade doesn't work, just uninstall the helm release and install it again. Logs won't be lost since fluentbit will send the contents of the log files once it is reinstalled.

```
helm upgrade --debug --namespace lagoon-logging --reuse-values lagoon-logging lagoon-logging
```

## Generating certificates

Some components of this chart use server or client TLS authentication.
These can be generated using the instructions in the `lagoon-logs-concentrator` chart README.

The convention for SAN and CN naming is along the lines of:

* `logs-dispatcher.cluster1.example.com` for the lagoon-logging "client" and `logs-concentrator.cluster2.example.com` for the `lagoon-logs-concentrator` "server".
* `cdn.cluster1.example.com` for the CDN "client" and `cdn-logs-collector.cluster1.example.com` for the `cdn-logs-collector` "server".

## Log export

The `logs-dispatcher` includes support for sending logs to external sinks such as [cloudwatch](https://github.com/fluent-plugins-nursery/fluent-plugin-cloudwatch-logs) or [S3](https://docs.fluentd.org/output/s3).
This feature uses the [fluentd copy plugin](https://docs.fluentd.org/output/copy), so see that link for syntax.

For example configure the `exportLogs` value like so:

```
exportLogs:
  s3.conf: |
    <store ignore_error>
      @type s3
      ...
    </store>
  cloudwatch.conf: |
    <store ignore_error>
      @type cloudwatch_logs
      ...
    </store>
```

IMPORTANT: use `ignore_error` so that the main log flow to elasticsearch is not interrupted.

Optionally you may also set `enableDefaultForwarding: false` to disable the default logs forwarding to logs-concentrator and Elasticsearch.

### OpenTelemetry export

Set `otlpExporter.enabled: true` to also send all logs to an OpenTelemetry (OTLP/HTTP) endpoint.
The chart deploys a small [Fluent Bit](https://docs.fluentbit.io/manual/pipeline/outputs/opentelemetry) `otlp-exporter`, and the `logs-dispatcher` sends it a copy of the same records it sends to the logs-concentrator.
This runs in parallel with the default forwarding, which is not affected if the OTLP endpoint is unavailable.

```
otlpExporter:
  enabled: true
  host: otlp.example.com
  headers:
    Authorization: Bearer ${OTLP_TOKEN}
  resourceAttributes:
    deployment.environment.name: production
  extraEnvsFrom:
  - secretRef:
      name: lagoon-logging-otlp-exporter-env  # contains OTLP_TOKEN
```

Requests are gzip-compressed by default (`compress: gzip`; set `zstd`, or `""` to disable).
`resourceAttributes` are static [OTLP resource attributes](https://opentelemetry.io/docs/specs/semconv/resource/) added to every record, so the backend can identify the source (e.g. `deployment.environment.name`).
The otlp-exporter uses the Fluent Bit YAML config format, which is required for the processors that set them.

The `service.name` resource attribute is `<serviceName>-<log type>`, where the log type is the first part of the record's index name:

| Logs | `service.name` (default `serviceName: lagoon-logging`) |
|---|---|
| container logs, including Lagoon build logs | `lagoon-logging-container` |
| application logs | `lagoon-logging-application` |
| router logs | `lagoon-logging-router` |
| CDN logs | `lagoon-logging-cdn` |
| Lagoon logs | `lagoon-logging-lagoon` |

This overrides `service.name` in `resourceAttributes`. Set `serviceName: ""` to use the `service.name` from `resourceAttributes` for all records instead.
The otlp-exporter has one output per log type for this, named `otlp_<log type>` in its metrics.

Each record becomes an OTLP log record:

* container logs: the body is the log line (`message` on containerd, `log` on the docker runtime), the other fields (`kubernetes`, `cluster`, `index_name`, ...) are attributes.
* application logs: the body is the `message`, the other fields are attributes. The `application` attribute is set to `<project>-<environment>` (from the `lagoon.sh/project` and `lagoon.sh/environment` namespace labels, or the namespace name if they are missing) instead of the application type (e.g. `drupal`).
* router and CDN logs: the body is a `<method> <host><path> <status>` line (e.g. `POST www.example.com/graphql 200`), the fields of the record are attributes.

The OTLP export differs from the default forwarding (which is not changed):

* Only Lagoon environments are exported: logs from namespaces without the `lagoon.sh/project` label (lagoon-core, ingress controllers, monitoring, ...) are dropped. Records with no namespace (lagoon and CDN logs) and application logs are kept.
* Router logs: HTTP request logs are kept whatever the namespace of the ingress. The ingress controllers' own logs (e.g. `Error configuring TLS`, which have no `host` field and are not request logs) are dropped, even with `traefikLogProcessing` or `keepIngressNginxController` set.
* Logs with an empty or blank body are dropped.
* Lagoon build pods (`lagoon-build` container) log one record per line. Their lines are merged into one record per `buildLogsMergeMs` (default 5 seconds) for each build pod. With more than one otlp-exporter replica, a build's lines can be split between replicas, so a merged record may not hold every line of that interval.

## Local testing

This is useful for quick local testing of `fluent.conf` snippets.

Prerequisite: Ruby gems set up correctly with gems `/bin` dir in `$PATH`.

Install `fluentd`.

```
gem install fluentd
```

Create `fluent.conf`:

```
<source>
  @type                forward
  @id                  in_router_openshift
  tag                  "lagoon.test.router.openshift.unmatched"
</source>

<filter lagoon.*.router.openshift.unmatched>
  @type grep
  <exclude>
    key message
    pattern /my_test_pattern/
  </exclude>
</filter>
# keep the rest
<filter lagoon.*.router.openshift.unmatched>
  @type record_modifier
  <record>
    index_name router-logs-openshift_parse_error_test-${Time.at(time).strftime("%Y.%m")}
  </record>
</filter>

<match lagoon.**>
  @type stdout
</match>
```

Start `fluentd`:

```
fluentd -c fluent.conf
```

Send some test logs:

```
fluent-cat --none tag.discard < sample.log
```
