#!/bin/bash

dpkg --purge clickhouse-server clickhouse-client
apt-get autoremove -y
apt-get autoclean

rm -rf /etc/clickhouse-server/
rm -f /etc/apt/sources.list.d/clickhouse.list
rm -f /usr/share/keyrings/clickhouse-keyring.gpg

apt-get clean

apt-get update
apt-get install -f -y
dpkg --configure -a
apt-get install --reinstall apt -y
apt-get install --reinstall dpkg -y

set -e 


if [ "$EUID" -ne 0 ]; then 
    echo "ОШИБКА: Скрипт должен запускаться с правами root. Используйте: sudo su"
    exit 1
fi

handle_error() {
    echo "ОШИБКА: Произошла ошибка на шаге: $1"
    exit 1
}

apt-get install -y \
    curl \
    wget \
    gnupg \
    ca-certificates \
    apt-transport-https \
    lsb-release

apt-get update || handle_error "apt-get update"
apt-get install -y apt-transport-https ca-certificates curl gnupg lsb-release || handle_error "Установка зависимостей"

if ! command -v gpg &> /dev/null; then
    apt-get install -y gnupg || handle_error "Установка gnupg"
fi

curl -fsSL 'https://packages.clickhouse.com/rpm/lts/repodata/repomd.xml.key' | gpg --dearmor -o /usr/share/keyrings/clickhouse-keyring.gpg || handle_error "Добавление GPG-ключа"

ARCH=$(dpkg --print-architecture)
echo "Архитектура системы: $ARCH"

echo "deb [signed-by=/usr/share/keyrings/clickhouse-keyring.gpg arch=${ARCH}] https://packages.clickhouse.com/deb stable main" | tee /etc/apt/sources.list.d/clickhouse.list || handle_error "Добавление репозитория"

apt-get update || handle_error "Обновление списка пакетов"

apt-get install -y dirmngr || true
apt-get install -y libreadline-dev zlib1g-dev || true

export DEBIAN_FRONTEND=noninteractive

apt-get install -y -f 

apt-get install -y clickhouse-server clickhouse-client || handle_error "Установка ClickHouse пакетов"

systemctl enable clickhouse-server || handle_error "Включение автозапуска ClickHouse"
systemctl start clickhouse-server || handle_error "Запуск ClickHouse"

echo "Ожидание полного запуска ClickHouse"
sleep 10

if ! systemctl is-active --quiet clickhouse-server; then
    echo "Перезапуск ClickHouse-server..."
    systemctl restart clickhouse-server
    sleep 5
fi

CLICKHOUSE_PASSWORD=$1

echo "ALTER USER default IDENTIFIED BY '$CLICKHOUSE_PASSWORD'" | clickhouse-client --host localhost --user default --password "" || {
    echo "Попытка установки пароля не удалась, пробуем альтернативный метод"
    systemctl stop clickhouse-server
    cp /etc/clickhouse-server/users.xml /etc/clickhouse-server/users.xml.backup
    PASSWORD_HASH=$(echo -n "$CLICKHOUSE_PASSWORD" | sha256sum | cut -d' ' -f1)
    sed -i "s/<password><\/password>/<password_sha256_hex>$PASSWORD_HASH<\/password_sha256_hex>/" /etc/clickhouse-server/users.xml
    systemctl start clickhouse-server
    sleep 5
}

if clickhouse-client --password "$CLICKHOUSE_PASSWORD" --query "SELECT version()"; then
    echo "Подключение к ClickHouse установлено!"
else
    echo "Не удалось подключиться с паролем, проверяем подключение без пароля"
    if clickhouse-client --query "SELECT version()"; then
        echo "Соединение без пароля установлено"
        CLICKHOUSE_PASSWORD=""
    else
        echo "Не удалось подключиться к ClickHouse"
        exit 1
    fi
fi

clickhouse-client --password "$CLICKHOUSE_PASSWORD" --query "CREATE DATABASE IF NOT EXISTS test_db" || echo "Не удалось создать тестовую базу данных"
