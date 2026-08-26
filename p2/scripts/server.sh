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

echo "k3s server is up and running."


echo "Applying Kubernetes manifests..."

kubectl apply -f /vagrant/confs/app1.yaml
kubectl apply -f /vagrant/confs/app2.yaml
kubectl apply -f /vagrant/confs/app3.yaml
kubectl apply -f /vagrant/confs/ingress.yaml

echo "Waiting for deployments to be ready..."

kubectl rollout status deployment/app1
kubectl rollout status deployment/app2
kubectl rollout status deployment/app3

echo "All deployments are ready."