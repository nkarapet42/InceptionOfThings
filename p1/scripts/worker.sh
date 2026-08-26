#!/bin/bash

set -e

SERVER_IP="$1"
WORKER_IP="$2"
TOKEN_FILE="/vagrant/.k3s-token"

if [ -z "$SERVER_IP" ]; then
    echo "Error: server IP was not provided."
    exit 1
fi

if [ -z "$WORKER_IP" ]; then
    echo "Error: worker IP was not provided."
    exit 1
fi

while [ ! -f "$TOKEN_FILE" ]; do
    echo "Waiting for k3s server to generate node token..."
    sleep 1
done

TOKEN=$(cat "$TOKEN_FILE")

curl -sfL https://get.k3s.io | \
    K3S_URL="https://${SERVER_IP}:6443" \
    K3S_TOKEN="$TOKEN" \
    INSTALL_K3S_EXEC="agent --node-ip ${WORKER_IP}" \
    sh -