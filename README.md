# Inception of Things

Kubernetes and GitOps lab from the 42 curriculum (graded 125/100). Three parts plus a bonus, each one reproducible from scripts.

## Part 1 — K3s cluster with Vagrant (`p1/`)

- Two Ubuntu 24.04 VMs on VirtualBox with fixed private IPs
- `nkarapetS` runs the K3s server (control plane), `nkarapetSW` joins as an agent (worker) using the node token
- `kubectl` configured on the server

## Part 2 — Three applications behind Ingress (`p2/`)

- Single K3s node
- Three Deployments + Services (`app2` runs 3 replicas)
- Traefik Ingress routes by host: `app1.com`, `app2.com`, everything else to `app3`

## Part 3 — K3d and Argo CD (`p3/`)

- K3d cluster created by script; namespaces `argocd` and `dev`
- Argo CD installed and an `Application` that tracks the manifests repository [nkarapet42/iot-nkarapet](https://github.com/nkarapet42/iot-nkarapet)
- Automated sync with `prune` and `selfHeal`: changing the image tag (`v1` → `v2`) in Git redeploys the app with no manual `kubectl`

## Bonus — self-hosted GitLab (`bonus/`)

- GitLab installed inside the K3d cluster with its Helm chart (`gitlab` namespace)
- The manifests repository is pushed to that GitLab, and Argo CD syncs from the in-cluster GitLab URL instead of GitHub
- Install scripts are idempotent: they check for existing Helm repos, releases and clusters before creating them

## Tools

Vagrant, VirtualBox, K3s, K3d, kubectl, Traefik, Argo CD, Helm, GitLab, Docker, Bash, YAML.

## Run

```sh
cd p1 && vagrant up        # part 1
cd p2 && vagrant up        # part 2
cd p3 && ./scripts/setup.sh  # part 3
cd bonus && vagrant up     # bonus (needs ~12 GB RAM for the VM)
```
