#!/bin/bash

set -e

NAMESPACE="gitlab"

POSTGRES_PASSWORD="gitlab-postgres-password"
REDIS_PASSWORD="gitlab-redis-password"

GARAGE_REPO="https://git.deuxfleurs.fr/Deuxfleurs/garage"
GARAGE_DIR="/tmp/garage"
GARAGE_RELEASE="gitlab-garage"

echo "======================================"
echo "Adding Helm repositories..."
echo "======================================"

if ! helm repo list 2>/dev/null | awk 'NR>1 {print $1}' | grep -qx "bitnami"; then
    echo "Adding Bitnami repository..."
    helm repo add bitnami https://charts.bitnami.com/bitnami
else
    echo "Bitnami repository already exists."
fi

helm repo update


echo "======================================"
echo "Installing PostgreSQL..."
echo "======================================"

echo "======================================"
echo "PostgreSQL"
echo "======================================"

if helm status gitlab-postgresql \
    --namespace "$NAMESPACE" >/dev/null 2>&1; then

    echo "PostgreSQL is already installed."

else

    echo "Installing PostgreSQL 17..."

    helm install gitlab-postgresql \
    bitnami/postgresql \
    --version 16.7.27 \
    --namespace "$NAMESPACE" \
    --set image.repository=bitnamilegacy/postgresql \
    --set image.tag=17.6.0-debian-12-r4 \
    --set auth.username=gitlab \
    --set auth.password="$POSTGRES_PASSWORD" \
    --set auth.database=gitlabhq_production \
    --set primary.persistence.size=8Gi \
    --set primary.resources.requests.cpu=250m \
    --set primary.resources.requests.memory=512Mi \
    --set primary.resources.limits.cpu=1000m \
    --set primary.resources.limits.memory=1Gi
fi

echo "======================================"
echo "Installing Redis..."
echo "======================================"


if helm status gitlab-redis \
    --namespace "$NAMESPACE" >/dev/null 2>&1; then

    echo "Redis is already installed."

else

    echo "Installing Redis..."

    helm install gitlab-redis \
        bitnami/redis \
        --namespace "$NAMESPACE" \
        --set architecture=standalone \
        --set auth.enabled=true \
        --set auth.password="$REDIS_PASSWORD" \
        --set master.persistence.size=2Gi

fi

echo "======================================"
echo "Preparing Garage..."
echo "======================================"


if [ -d "$GARAGE_DIR/.git" ]; then
    echo "Garage repository already exists."
else
    echo "Cloning Garage repository..."
    git clone "$GARAGE_REPO" "$GARAGE_DIR"
fi


echo "======================================"
echo "Installing Garage..."
echo "======================================"

if helm status "$GARAGE_RELEASE" \
    --namespace "$NAMESPACE" >/dev/null 2>&1; then

    echo "Garage is already installed."

else

    echo "Installing Garage..."

    helm install "$GARAGE_RELEASE" \
        "$GARAGE_DIR/script/helm/garage" \
        --namespace "$NAMESPACE" \
        -f /vagrant/confs/garage-values.yaml

fi

echo "======================================"
echo "Waiting for PostgreSQL..."
echo "======================================"

kubectl wait \
    --namespace "$NAMESPACE" \
    --for=condition=Ready \
    pod \
    --selector=app.kubernetes.io/instance=gitlab-postgresql \
    --timeout=300s


echo "======================================"
echo "Waiting for Redis..."
echo "======================================"

kubectl wait \
    --namespace "$NAMESPACE" \
    --for=condition=Ready \
    pod \
    --selector=app.kubernetes.io/instance=gitlab-redis \
    --timeout=300s


echo "======================================"
echo "Waiting for Garage..."
echo "======================================"

kubectl rollout status \
    statefulset/"$GARAGE_RELEASE" \
    --namespace "$NAMESPACE" \
    --timeout=300s


echo "======================================"
echo "Configuring Garage layout..."
echo "======================================"

GARAGE_POD=$(kubectl get pods \
    --namespace "$NAMESPACE" \
    -l app.kubernetes.io/instance="$GARAGE_RELEASE" \
    -o jsonpath='{.items[0].metadata.name}')

echo "Garage pod: $GARAGE_POD"

NODE_ID=$(kubectl exec \
    --namespace "$NAMESPACE" \
    "$GARAGE_POD" \
    -- ./garage status \
    | awk '/NO ROLE ASSIGNED/ {print $1; exit}')

if [ -n "$NODE_ID" ]; then

    echo "Assigning Garage node: $NODE_ID"

    kubectl exec \
        --namespace "$NAMESPACE" \
        "$GARAGE_POD" \
        -- ./garage layout assign \
        -z dc1 \
        -c 5G \
        "$NODE_ID"

    kubectl exec \
        --namespace "$NAMESPACE" \
        "$GARAGE_POD" \
        -- ./garage layout apply \
        --version 1
else
    echo "Garage layout already configured."
fi


echo "======================================"
echo "Creating Garage S3 key..."
echo "======================================"

if kubectl exec \
    --namespace "$NAMESPACE" \
    "$GARAGE_POD" \
    -- ./garage key info gitlab-key \
    >/dev/null 2>&1; then

    echo "Garage key already exists."

else

    KEY_OUTPUT=$(kubectl exec \
        --namespace "$NAMESPACE" \
        "$GARAGE_POD" \
        -- ./garage key create gitlab-key 2>&1)

    echo "$KEY_OUTPUT"

    GARAGE_ACCESS_KEY=$(echo "$KEY_OUTPUT" \
        | awk '/Key ID:/ {print $3}')

    GARAGE_SECRET_KEY=$(echo "$KEY_OUTPUT" \
        | awk '/Secret key:/ {print $3}')

    kubectl create secret generic gitlab-garage-credentials \
        --namespace "$NAMESPACE" \
        --from-literal=access-key="$GARAGE_ACCESS_KEY" \
        --from-literal=secret-key="$GARAGE_SECRET_KEY" \
        --dry-run=client \
        -o yaml | kubectl apply -f -

fi


echo "======================================"
echo "Creating GitLab buckets..."
echo "======================================"

BUCKETS=(
    gitlab-artifacts
    gitlab-lfs
    gitlab-uploads
    gitlab-packages
    gitlab-external-diffs
    gitlab-terraform-state
    gitlab-dependency-proxy
    gitlab-pages
    gitlab-backups
    gitlab-backup-tmp
    gitlab-registry
)

for bucket in "${BUCKETS[@]}"; do

    if kubectl exec \
        --namespace "$NAMESPACE" \
        "$GARAGE_POD" \
        -- ./garage bucket info "$bucket" \
        >/dev/null 2>&1; then

        echo "Bucket $bucket already exists."

    else

        kubectl exec \
            --namespace "$NAMESPACE" \
            "$GARAGE_POD" \
            -- ./garage bucket create "$bucket"

    fi

done


echo "======================================"
echo "Granting bucket permissions..."
echo "======================================"

echo "======================================"
echo "Checking bucket permissions..."
echo "======================================"

for bucket in "${BUCKETS[@]}"; do

    if kubectl exec \
        --namespace "$NAMESPACE" \
        "$GARAGE_POD" \
        -- ./garage bucket info "$bucket" \
        2>/dev/null \
        | grep -q "gitlab-key"; then

        echo "Permissions for $bucket already configured."

    else

        echo "Granting permissions for $bucket..."

        kubectl exec \
            --namespace "$NAMESPACE" \
            "$GARAGE_POD" \
            -- ./garage bucket allow \
            --read \
            --write \
            --owner \
            "$bucket" \
            --key gitlab-key

    fi

done


echo "======================================"
echo "GitLab dependencies installed"
echo "======================================"

kubectl get pods -n "$NAMESPACE"

echo
echo "Garage status:"
kubectl exec \
    --namespace "$NAMESPACE" \
    "$GARAGE_POD" \
    -- ./garage status

echo
echo "Garage key:"
kubectl exec \
    --namespace "$NAMESPACE" \
    "$GARAGE_POD" \
    -- ./garage key info gitlab-key