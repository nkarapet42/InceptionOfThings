#!/bin/bash

set -e

NAMESPACE="gitlab"
ARGO_NAMESPACE="argocd"

PROJECT_DIR="/vagrant"
CONFS_DIR="$PROJECT_DIR/confs"

PROJECT_NAME="iot-nkarapet"
PROJECT_PATH="iot-nkarapet"

GITLAB_API="http://127.0.0.1:8081/api/v4"

TOKEN_SECRET="gitlab-bootstrap-token"

echo "======================================"
echo "Configuring local GitLab..."
echo "======================================"


echo "Waiting for GitLab API..."

for i in $(seq 1 60); do

    if curl -fsS \
        "http://127.0.0.1:8081/-/readiness" \
        >/dev/null 2>&1; then

        echo "GitLab API is ready."
        break
    fi

    if [ "$i" -eq 60 ]; then
        echo "GitLab did not become ready."
        exit 1
    fi

    sleep 5
done


TOOLBOX_POD=$(kubectl get pod \
    --namespace "$NAMESPACE" \
    --selector=app=toolbox \
    -o jsonpath='{.items[0].metadata.name}')

if [ -z "$TOOLBOX_POD" ]; then
    echo "GitLab Toolbox pod not found."
    exit 1
fi

echo "Toolbox pod: $TOOLBOX_POD"


TOKEN=""

if kubectl get secret "$TOKEN_SECRET" \
    --namespace "$NAMESPACE" \
    >/dev/null 2>&1; then

    echo "Bootstrap token secret already exists."

    TOKEN=$(kubectl get secret "$TOKEN_SECRET" \
        --namespace "$NAMESPACE" \
        -o jsonpath='{.data.token}' \
        | base64 -d)

    echo "Checking existing token..."

    if curl -fsS \
        --header "PRIVATE-TOKEN: $TOKEN" \
        "$GITLAB_API/user" \
        >/dev/null 2>&1; then

        echo "Existing bootstrap token is valid."

    else

        echo "Existing token is no longer valid."

        kubectl delete secret "$TOKEN_SECRET" \
            --namespace "$NAMESPACE"

        TOKEN=""
    fi
fi


if [ -z "$TOKEN" ]; then

    echo "Creating GitLab bootstrap token..."

    TOKEN="glpat-$(openssl rand -hex 20)"

    kubectl exec \
        --namespace "$NAMESPACE" \
        "$TOOLBOX_POD" \
        -- gitlab-rails runner -e production "
user = User.find_by_username('root')

user.personal_access_tokens
    .where(name: 'iot-bootstrap')
    .each(&:revoke!)

token = user.personal_access_tokens.create!(
    name: 'iot-bootstrap',
    scopes: ['api'],
    expires_at: 365.days.from_now
)

token.set_token('$TOKEN')
token.save!
"

    kubectl create secret generic "$TOKEN_SECRET" \
        --namespace "$NAMESPACE" \
        --from-literal=token="$TOKEN"

    echo "Bootstrap token created."
fi

echo "======================================"
echo "Checking GitLab project..."
echo "======================================"

PROJECT_RESPONSE=$(curl -s \
    --header "PRIVATE-TOKEN: $TOKEN" \
    "$GITLAB_API/projects/root%2F$PROJECT_PATH")

PROJECT_ID=$(echo "$PROJECT_RESPONSE" \
    | python3 -c "
import sys, json

try:
    print(json.load(sys.stdin).get('id', ''))
except:
    print('')
")


if [ -z "$PROJECT_ID" ]; then

    echo "Creating GitLab project: $PROJECT_NAME"

    PROJECT_RESPONSE=$(curl -fsS \
        --request POST \
        --header "PRIVATE-TOKEN: $TOKEN" \
        --data-urlencode "name=$PROJECT_NAME" \
        --data-urlencode "path=$PROJECT_PATH" \
        --data-urlencode "visibility=public" \
        "$GITLAB_API/projects")

    PROJECT_ID=$(echo "$PROJECT_RESPONSE" \
        | python3 -c "
import sys, json
print(json.load(sys.stdin)['id'])
")

    echo "Project created with ID: $PROJECT_ID"

else

    echo "GitLab project already exists."
    echo "Project ID: $PROJECT_ID"

fi


upload_file()
{
    LOCAL_FILE="$1"
    REMOTE_FILE="$2"

    echo "Syncing $REMOTE_FILE..."

    CONTENT=$(base64 -w 0 "$LOCAL_FILE")

    HTTP_CODE=$(curl -s \
        -o /dev/null \
        -w "%{http_code}" \
        --header "PRIVATE-TOKEN: $TOKEN" \
        "$GITLAB_API/projects/$PROJECT_ID/repository/files/$REMOTE_FILE?ref=main")

    if [ "$HTTP_CODE" = "200" ]; then

        echo "$REMOTE_FILE already exists. Updating..."

        curl -fsS \
            --request PUT \
            --header "PRIVATE-TOKEN: $TOKEN" \
            --header "Content-Type: application/json" \
            --data "{
                \"branch\": \"main\",
                \"content\": \"$CONTENT\",
                \"encoding\": \"base64\",
                \"commit_message\": \"Update $REMOTE_FILE\"
            }" \
            "$GITLAB_API/projects/$PROJECT_ID/repository/files/$REMOTE_FILE" \
            >/dev/null

    else

        echo "Creating $REMOTE_FILE..."

        curl -fsS \
            --request POST \
            --header "PRIVATE-TOKEN: $TOKEN" \
            --header "Content-Type: application/json" \
            --data "{
                \"branch\": \"main\",
                \"content\": \"$CONTENT\",
                \"encoding\": \"base64\",
                \"commit_message\": \"Add $REMOTE_FILE\"
            }" \
            "$GITLAB_API/projects/$PROJECT_ID/repository/files/$REMOTE_FILE" \
            >/dev/null

    fi
}


upload_file \
    "$CONFS_DIR/deployment.yaml" \
    "deployment.yaml"

upload_file \
    "$CONFS_DIR/service.yaml" \
    "service.yaml"


echo "======================================"
echo "Configuring Argo CD..."
echo "======================================"

kubectl apply \
    -f "$CONFS_DIR/application.yaml"

echo "Waiting for Argo CD..."

sleep 10

kubectl get application \
    playground \
    --namespace "$ARGO_NAMESPACE"


echo
echo "======================================"
echo "Local GitLab configured successfully"
echo "======================================"
echo
echo "Project:"
echo "http://192.168.56.120:8081/root/$PROJECT_PATH"
echo