#!/bin/bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Installing Docker..."
if ! command -v docker >/dev/null 2>&1; then
    echo "Docker not found. Installing Docker..."
    "$SCRIPT_DIR/install_docker.sh"
else
    echo "Docker is already installed."
fi

echo "Installing kubectl..."
if ! command -v kubectl >/dev/null 2>&1; then
    echo "kubectl not found. Installing kubectl..."
    "$SCRIPT_DIR/install_kubectl.sh"
else
    echo "kubectl is already installed."
fi

echo "Installing K3d..."
if ! command -v k3d >/dev/null 2>&1; then
    echo "K3d not found. Installing K3d..."
    "$SCRIPT_DIR/install_k3d.sh"
else
    echo "K3d is already installed."
fi

echo "Installing Helm..."
if ! command -v helm >/dev/null 2>&1; then
    echo "Helm not found. Installing Helm..."
    "$SCRIPT_DIR/install_helm.sh"
else
    echo "Helm is already installed."
fi

echo "All tools installed successfully."