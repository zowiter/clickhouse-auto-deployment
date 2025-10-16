# !/bin/bash

set -e

if [ "$EUID" -ne 0 ]; then 
    echo "ОШИБКА: Скрипт должен запускаться с правами root. Используйте: sudo $0"
    exit 1
fi


NODE_TYPE="${1:-shard1_replica1}"
CLICKHOUSE_PASSWORD="$2"
ZOOKEEPER_HOST="10.2.58.5" 
ZOOKEEPER_PORT="2181"  

echo "Узел: $NODE_TYPE"

if ! systemctl is-active --quiet clickhouse-server; then
    echo "Запускаем ClickHouse..."
    systemctl start clickhouse-server
    sleep 5
fi

mkdir -p /etc/clickhouse-server/config.d

cat > /etc/clickhouse-server/config.d/zookeeper.xml << EOF
<?xml version="1.0"?>
<yandex>
    <zookeeper>
        <node>
            <host>$ZOOKEEPER_HOST</host>
            <port>$ZOOKEEPER_PORT</port>
        </node>
    </zookeeper>
</yandex>
EOF

chown clickhouse:clickhouse /etc/clickhouse-server/config.d/zookeeper.xml

case $NODE_TYPE in
    "shard1_replica1") SHARD="1" REPLICA="1" ;;
    "shard1_replica2") SHARD="1" REPLICA="2" ;;
    "shard2_replica1") SHARD="2" REPLICA="1" ;;
    "shard2_replica2") SHARD="2" REPLICA="2" ;;
    *) SHARD="1" REPLICA="1" ;;
esac

cat > /etc/clickhouse-server/config.d/macros.xml << EOF
<?xml version="1.0"?>
<yandex>
    <macros>
        <shard>$SHARD</shard>
        <replica>$REPLICA</replica>
    </macros>
</yandex>
EOF

chown clickhouse:clickhouse /etc/clickhouse-server/config.d/macros.xml

echo "Перезапуск ClickHouse"
systemctl restart clickhouse-server
sleep 10  


echo "Проверка подключения к ZooKeeper"
if [ -n "$CLICKHOUSE_PASSWORD" ]; then
    if clickhouse-client --password "$CLICKHOUSE_PASSWORD" --query "SELECT name FROM system.zookeeper WHERE path = '/'"; then
        echo "Подключение к zookeeper установлено"
    else
        echo "Не удалось подключиться к ZooKeeper"
    fi
fi