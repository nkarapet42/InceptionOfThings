#!/bin/bash

set -e

SERVER_IP="$1"

if [ -z "$SERVER_IP" ]; then
    echo "Error: server IP was not provided."
    exit 1
fi

MAX_RETRIES=5
RETRY_DELAY=10

for attempt in $(seq 1 "$MAX_RETRIES"); do
    echo "K3s installation attempt ${attempt}/${MAX_RETRIES}..."

    if curl -sfL https://get.k3s.io | \
        INSTALL_K3S_EXEC="server --node-ip=${SERVER_IP} --advertise-address=${SERVER_IP}" \
        sh -; then

        echo "K3s installation completed."
        break
    fi

    if [ "$attempt" -eq "$MAX_RETRIES" ]; then
        echo "Error: K3s installation failed after ${MAX_RETRIES} attempts."
        exit 1
    fi

    echo "Installation failed. Retrying in ${RETRY_DELAY} seconds..."
    sleep "$RETRY_DELAY"
done

while ! kubectl get nodes > /dev/null 2>&1; do
    echo "Waiting for k3s server to be ready..."
    sleep 5
done

while [ ! -f /var/lib/rancher/k3s/server/node-token ]; do
    echo "Waiting for k3s server to generate node token..."
    sleep 1
done

cp /var/lib/rancher/k3s/server/node-token /vagrant/.k3s-token
chmod 600 /vagrant/.k3s-token