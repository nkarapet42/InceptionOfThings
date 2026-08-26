#!/bin/bash

set -e

echo "Installing Argo CD..."

kubectl apply \
    --server-side \
    --force-conflicts \
    -n argocd \
    -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

echo "Waiting for Argo CD..."

kubectl wait \
    --for=condition=Available \
    deployment/argocd-server \
    -n argocd \
    --timeout=300s

echo "Argo CD installed."