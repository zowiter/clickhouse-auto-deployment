#!/bin/bash

set -e

if [ "$EUID" -ne 0 ]; then 
    echo "ОШИБКА: Скрипт должен запускаться с правами root. Используйте: sudo $0"
    exit 1
fi


CLICKHOUSE_NODES=("10.2.58.4" "10.2.58.6" "10.2.58.7" "10.2.58.8")
HAPROXY_PORT_HTTP=8123
HAPROXY_PORT_NATIVE=9000
HAPROXY_STATS_PORT=1936

apt-get update
apt-get install -y haproxy

cat > /etc/haproxy/haproxy.cfg << EOF
global
    log /dev/log local0
    log /dev/log local1 notice
    chroot /var/lib/haproxy
    stats socket /run/haproxy/admin.sock mode 660 level admin expose-fd listeners
    stats timeout 30s
    user haproxy
    group haproxy
    daemon

defaults
    log global
    mode tcp
    option tcplog
    option dontlognull
    timeout connect 5000
    timeout client 50000
    timeout server 50000
    errorfile 400 /etc/haproxy/errors/400.http
    errorfile 403 /etc/haproxy/errors/403.http
    errorfile 408 /etc/haproxy/errors/408.http
    errorfile 500 /etc/haproxy/errors/500.http
    errorfile 502 /etc/haproxy/errors/502.http
    errorfile 503 /etc/haproxy/errors/503.http
    errorfile 504 /etc/haproxy/errors/504.http

frontend stats
    bind *:$HAPROXY_STATS_PORT
    mode http
    stats enable
    stats uri /
    stats refresh 5s
    stats show-legends
    stats show-node
    no log

frontend clickhouse_http
    bind *:$HAPROXY_PORT_HTTP
    mode tcp
    option tcplog
    default_backend clickhouse_http_backend

backend clickhouse_http_backend
    mode tcp
    balance roundrobin
    option tcp-check
    tcp-check connect port 8123
    tcp-check send PING\r\n
    tcp-check expect string OK
    timeout server 30s
EOF

for i in "${!CLICKHOUSE_NODES[@]}"; do
    cat >> /etc/haproxy/haproxy.cfg << EOF
    server ch-node-$((i+1)) ${CLICKHOUSE_NODES[i]}:8123 check inter 5s fall 3 rise 2
EOF
done

cat >> /etc/haproxy/haproxy.cfg << EOF

frontend clickhouse_native
    bind *:$HAPROXY_PORT_NATIVE
    mode tcp
    option tcplog
    default_backend clickhouse_native_backend

backend clickhouse_native_backend
    mode tcp
    balance roundrobin
    option tcp-check
    tcp-check connect port 9000
    timeout server 30s
EOF

for i in "${!CLICKHOUSE_NODES[@]}"; do
    cat >> /etc/haproxy/haproxy.cfg << EOF
    server ch-node-$((i+1)) ${CLICKHOUSE_NODES[i]}:9000 check inter 5s fall 3 rise 2
EOF
done

systemctl enable haproxy
systemctl restart haproxy

echo "Проверка установки..."
sleep 3

if systemctl is-active --quiet haproxy; then
    echo "Haproxy успешно запущен"
    
    echo "Проверка портов:"
    netstat -tln | grep -E ":$HAPROXY_PORT_HTTP|:$HAPROXY_PORT_NATIVE|:$HAPROXY_STATS_PORT"
    done
else
    echo "Haproxy не запустился"
    journalctl -u haproxy -n 20 --no-pager
    exit 1
fi
