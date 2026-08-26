#!/bin/bash

set -e

NAMESPACE="gitlab"
PROJECT_DIR="/vagrant"
VALUES_FILE="$PROJECT_DIR/confs/gitlab-values.yaml"

echo "======================================"
echo "Reading Garage credentials..."
echo "======================================"

GARAGE_ACCESS_KEY=$(kubectl get secret \
    gitlab-garage-credentials \
    -n "$NAMESPACE" \
    -o jsonpath='{.data.access-key}' \
    | base64 -d)

GARAGE_SECRET_KEY=$(kubectl get secret \
    gitlab-garage-credentials \
    -n "$NAMESPACE" \
    -o jsonpath='{.data.secret-key}' \
    | base64 -d)


echo "======================================"
echo "Preparing GitLab Rails object storage..."
echo "======================================"

cat > /tmp/gitlab-object-storage.yaml <<EOF
provider: AWS
region: garage
aws_access_key_id: ${GARAGE_ACCESS_KEY}
aws_secret_access_key: ${GARAGE_SECRET_KEY}
endpoint: http://gitlab-garage.gitlab.svc.cluster.local:3900
path_style: true
EOF

kubectl create secret generic gitlab-object-storage \
    --namespace "$NAMESPACE" \
    --from-file=connection=/tmp/gitlab-object-storage.yaml \
    --dry-run=client \
    -o yaml \
    | kubectl apply -f -

rm -f /tmp/gitlab-object-storage.yaml


echo "======================================"
echo "Preparing GitLab Registry storage..."
echo "======================================"

cat > /tmp/gitlab-registry-storage.yaml <<EOF
s3:
  accesskey: ${GARAGE_ACCESS_KEY}
  secretkey: ${GARAGE_SECRET_KEY}
  region: garage
  regionendpoint: http://gitlab-garage.gitlab.svc.cluster.local:3900
  bucket: gitlab-registry
  secure: false
  v4auth: true
  pathstyle: true
EOF

kubectl create secret generic gitlab-registry-storage \
    --namespace "$NAMESPACE" \
    --from-file=config=/tmp/gitlab-registry-storage.yaml \
    --dry-run=client \
    -o yaml \
    | kubectl apply -f -

rm -f /tmp/gitlab-registry-storage.yaml


echo "======================================"
echo "Preparing GitLab backup storage..."
echo "======================================"

cat > /tmp/gitlab-backup-storage <<EOF
[default]
access_key = ${GARAGE_ACCESS_KEY}
secret_key = ${GARAGE_SECRET_KEY}

host_base = gitlab-garage.gitlab.svc.cluster.local:3900
host_bucket = gitlab-garage.gitlab.svc.cluster.local:3900/%(bucket)

use_https = False
bucket_location = garage
signature_v2 = False
EOF

kubectl create secret generic gitlab-backup-storage \
    --namespace "$NAMESPACE" \
    --from-file=config=/tmp/gitlab-backup-storage \
    --dry-run=client \
    -o yaml \
    | kubectl apply -f -

rm -f /tmp/gitlab-backup-storage


echo "======================================"
echo "Checking object storage secrets..."
echo "======================================"

kubectl get secret \
    gitlab-object-storage \
    gitlab-registry-storage \
    gitlab-backup-storage \
    -n "$NAMESPACE"


echo "======================================"
echo "Adding GitLab Helm repository..."
echo "======================================"

if helm repo list 2>/dev/null \
    | awk 'NR>1 {print $1}' \
    | grep -qx "gitlab"; then

    echo "GitLab Helm repository already exists."

else

    helm repo add gitlab https://charts.gitlab.io/

fi


echo "======================================"
echo "Installing GitLab..."
echo "======================================"

if helm status gitlab \
    --namespace "$NAMESPACE" >/dev/null 2>&1; then

    echo "GitLab is already installed."
    echo "Applying current configuration..."

    helm upgrade gitlab \
        gitlab/gitlab \
        --namespace "$NAMESPACE" \
        --values "$VALUES_FILE" \
        --timeout 15m

else

    helm install gitlab \
        gitlab/gitlab \
        --namespace "$NAMESPACE" \
        --values "$VALUES_FILE" \
        --timeout 15m

fi


echo "======================================"
echo "Waiting for GitLab webservice..."
echo "======================================"

kubectl wait \
    --namespace "$NAMESPACE" \
    --for=condition=Available \
    deployment \
    --selector=app=webservice \
    --timeout=900s


echo "======================================"
echo "GitLab status"
echo "======================================"

kubectl get pods -n "$NAMESPACE"

echo
echo "======================================"
echo "GitLab services"
echo "======================================"

kubectl get svc -n "$NAMESPACE"


echo
echo "======================================"
echo "GitLab initial root password"
echo "======================================"

if kubectl get secret \
    gitlab-gitlab-initial-root-password \
    -n "$NAMESPACE" >/dev/null 2>&1; then

    kubectl get secret \
        gitlab-gitlab-initial-root-password \
        -n "$NAMESPACE" \
        -o jsonpath='{.data.password}' \
        | base64 -d

    echo

else

    echo "Initial root password secret not found."
fi

echo
echo "======================================"
echo "GitLab installation completed"
echo "======================================"