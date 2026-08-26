#!/bin/bash

set -e

echo "Installing Helm 4..."

curl -fsSL \
    https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 \
    | bash

echo "Helm installed."