#!/bin/bash

set -e

PROJECT_DIR="/vagrant"
SCRIPT_DIR="$PROJECT_DIR/scripts"

CLUSTER_NAME="iot"

echo "======================================"
echo "Installing required tools..."
echo "======================================"

"$SCRIPT_DIR/install.sh"

echo "======================================"
echo "Setting up K3d cluster ..."
echo "======================================"

if k3d cluster list | awk 'NR>1 {print $1}' | grep -qx "$CLUSTER_NAME"; then
    echo "K3d cluster '$CLUSTER_NAME' already exists."
else
    echo "Creating K3d cluster..."
    k3d cluster create "$CLUSTER_NAME"
fi

echo "Waiting for Kubernetes node..."

kubectl wait \
    --for=condition=Ready \
    node \
    --all \
    --timeout=120s

echo "======================================"
echo "Creating namespaces..."
echo "======================================"

for namespace in argocd dev gitlab; do
    kubectl create namespace "$namespace" \
        --dry-run=client \
        -o yaml | kubectl apply -f -
done

echo "======================================"
echo "Installing ArgoCD ..."
echo "======================================"

if ! command -v argocd >/dev/null 2>&1; then
    echo "ArgoCD not found. Installing ArgoCD ..."
    "$SCRIPT_DIR/install_argocd.sh"
else
    echo "ArgoCD is already installed."
fi


echo "======================================"
echo " Creating Argo CD Application"
echo "======================================"

kubectl apply -f "$PROJECT_DIR/confs/application.yaml"


echo "Waiting for Argo CD application..."

kubectl wait \
    --for=jsonpath='{.status.health.status}'=Healthy \
    application/playground \
    -n argocd \
    --timeout=300s || true

echo "======================================"
echo " Starting Argo CD UI"
echo "======================================"

if ss -lnt | grep -q ':8080 '; then
    echo "Port 8080 is already in use. Port-forward was not started."
else
    nohup kubectl port-forward \
        --address 0.0.0.0 \
        svc/argocd-server \
        -n argocd \
        8080:443 \
        > /tmp/argocd-port-forward.log 2>&1 &

    echo $! > /tmp/argocd-port-forward.pid

    sleep 2
fi

echo "======================================"
echo " Argo CD credentials"
echo "======================================"

echo "Waiting for initial admin password..."

while ! kubectl get secret argocd-initial-admin-secret \
    -n argocd >/dev/null 2>&1; do
    sleep 2
done

ARGOCD_PASSWORD=$(kubectl \
    -n argocd \
    get secret argocd-initial-admin-secret \
    -o jsonpath="{.data.password}" | base64 -d)

echo
echo "Argo CD UI:"
echo "https://<VM-IP>:8080"
echo
echo "Username: admin"
echo "Password: $ARGOCD_PASSWORD"
echo
echo "VM addresses:"
hostname -I

echo "======================================"
echo "Installing GitLab dependencies..."
echo "======================================"

"$SCRIPT_DIR/install_gitlab_dependencies.sh"

echo "======================================"
echo "Installing GitLab..."
echo "======================================"

"$SCRIPT_DIR/install_gitlab.sh"

echo "======================================"
echo "Starting GitLab port-forward..."
echo "======================================"

pkill -f \
    "kubectl port-forward.*gitlab-webservice-default.*8081:8181" \
    >/dev/null 2>&1 || true

nohup kubectl port-forward \
    --address 0.0.0.0 \
    --namespace gitlab \
    svc/gitlab-webservice-default \
    8081:8181 \
    >/tmp/gitlab-port-forward.log \
    2>&1 &

sleep 3

if curl -fsS \
    http://127.0.0.1:8081 \
    >/dev/null 2>&1; then

    echo "GitLab port-forward started."

else

    echo "GitLab port-forward is starting..."
fi

echo "======================================"
echo "Configuring local GitLab repository..."
echo "======================================"

"$SCRIPT_DIR/configure_gitlab.sh"


echo
echo "======================================"
echo " Setup completed successfully"
echo "======================================"
echo
echo "Argo CD:"
echo "http://192.168.56.120:8080"
echo
echo "GitLab:"
echo "http://192.168.56.120:8081"
echo