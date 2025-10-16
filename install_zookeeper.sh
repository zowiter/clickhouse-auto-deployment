#!/bin/bash

set -e

if [ "$EUID" -ne 0 ]; then 
    echo "ОШИБКА: Скрипт должен запускаться с правами root. Используйте: sudo $0"
    exit 1
fi


apt-get update

apt-get install -y openjdk-11-jdk

if ! command -v java &> /dev/null; then
      apt-get install -y default-jdk
fi

java -version 

apt-get install -y zookeeper zookeeperd

cat > /etc/zookeeper/conf/zoo.cfg << EOF
tickTime=2000
initLimit=10
syncLimit=5
dataDir=/var/lib/zookeeper
clientPort=2181
maxClientCnxns=60
autopurge.snapRetainCount=3
autopurge.purgeInterval=1
clientPortAddress=0.0.0.0
server.1=10.2.58.5:2888:3888
EOF

echo "1" > /var/lib/zookeeper/myid

chown zookeeper:zookeeper /var/lib/zookeeper/myid
chmod 644 /var/lib/zookeeper/myid

systemctl enable zookeeper
systemctl start zookeeper

echo "Проверка запуска ZooKeeper..."
sleep 5

if systemctl is-active --quiet zookeeper; then
    echo "ZooKeeper успешно запущен"

    if netstat -tln | grep -q 2181; then
        echo "ZooKeeper слушает порт 2181"
    else
        echo "Предупреждение: порт 2181 не слушается"
    fi
    
    if command -v nc &> /dev/null; then
        echo "stat" | nc localhost 2181 | head -5 && echo "Проверка подключения: OK"
    fi
else
    echo "ОШИБКА: ZooKeeper не запустился"
    journalctl -u zookeeper -n 20 --no-pager
    exit 1
fi