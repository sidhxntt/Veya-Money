# Grafana Alloy for Railway: scrapes the API's and worker's /metrics over Railway's private network and sends
# them to Grafana Cloud. Logs don't go through it: the API and worker push them to Loki themselves
# (LOKI_URL), because Railway doesn't expose container output to other services.
FROM grafana/alloy:v1.22.0
COPY config.alloy /etc/alloy/config.alloy
CMD ["run", "/etc/alloy/config.alloy", "--storage.path=/var/lib/alloy/data", "--server.http.listen-addr=0.0.0.0:12345"]
