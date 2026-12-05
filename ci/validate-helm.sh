#!/bin/bash

source ./ci/functions.sh

set -e

cd tmp/cas-overlay

imageTag=${1}
echo "Image tag is ${imageTag}"

cd helm
chmod +x *.sh

export NAMESPACE=${2:-default}
if [[ $NAMESPACE != "default" ]]; then
  kubectl create namespace $NAMESPACE || true
fi

echo "Creating Keystore and secret for keystore"
set +e
./create-cas-server-keystore-secret.sh $NAMESPACE > tmp.out 2>&1
if [[ $? -ne 0 ]]; then
  cat tmp.out
  exit 1
fi
set -e
rm tmp.out

echo "Creating tls secret for ingress to use"
set +e
./create-ingress-tls.sh $NAMESPACE > tmp.out 2>&1
if [[ $? -ne 0 ]]; then
  cat tmp.out
  exit 1
fi
set -e
rm tmp.out

echo "Creating truststore with server/ingress certs and put in configmap"
set +e
./create-truststore.sh $NAMESPACE > tmp.out 2>&1
if [[ $? -ne 0 ]]; then
  cat tmp.out
  exit 1
fi
set -e
rm tmp.out

# Set KUBECONFIG for helm
export KUBECONFIG=${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}

# Lint chart
echo Lint check on cas-server helm chart
helm lint cas-server

set +e
helm list -n ingress-nginx | grep ingress
if [[ $? -ne 0 ]]; then
  set -e
  # k3s comes with Traefik so we could try using that instead at some point
  echo "Installing ingress controller and waiting for it to start"
  helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx

  kubectl create namespace ingress-nginx || true
  controller_options=()
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    # Work around AppArmor denying the NGINX reload signal on the hosted k3s runner.
    controller_options+=(--set controller.podSecurityContext.appArmorProfile.type=Unconfined)
  fi
  # install with some options that we don't necessarily need here but may be important in some deployments
  # proxy-buffer-size is needed for nginx to handle large OIDC related headers and avoids 502 error from nginx
  # use-forwarded-headers is needed if your ingress controller is behind another proxy, should be false if not behind another proxy
  # enable-underscores-in-headers is important if you are trying to use a header with an underscore from another proxy
  helm upgrade --install --namespace ingress-nginx ingress-nginx ingress-nginx/ingress-nginx \
    "${controller_options[@]}" \
    --set controller.config.enable-underscores-in-headers= \
    --set controller.config.use-forwarded-headers= \
    --set controller.config.proxy-buffer-size=16k \
    --set "controller.extraArgs.enable-ssl-passthrough="

  controller_pods=(--namespace ingress-nginx --selector=app.kubernetes.io/component=controller)
  kubectl wait --for condition=ready pod "${controller_pods[@]}" --timeout=120s || {
    wait_status=$?
    echo "Ingress controller readiness check failed. Describing controller pods:"
    kubectl describe pods "${controller_pods[@]}" || true
    echo "Events in the ingress-nginx namespace:"
    kubectl get events --namespace ingress-nginx --sort-by=.metadata.creationTimestamp || true
    echo "Current ingress controller container logs:"
    kubectl logs "${controller_pods[@]}" --all-containers --prefix --tail=200 || true
    echo "Previous ingress controller container logs:"
    kubectl logs "${controller_pods[@]}" --all-containers --prefix --tail=200 --previous || true
    exit "$wait_status"
  }
fi
set -e

echo "Deleting cas-server helm chart if it already exists"
helm delete cas-server --namespace $NAMESPACE || true
# make sure everything is gone
sleep 5

echo "Listing local jib image imported into k3s"
sudo k3s ctr image list -q

echo "Install cas-server helm chart"
helm upgrade --install cas-server --namespace $NAMESPACE --set image.pullPolicy=Never --set mgmtimage.pullPolicy=Never --set image.tag="${imageTag}" ./cas-server

# make sure resources are created before waiting on their status
sleep 35

set +e
echo "Waiting for startup $(date)"
kubectl wait --for condition=ready --timeout=180s --namespace $NAMESPACE pod cas-server-0
echo "Done waiting for startup $(date)"

echo "Checking rollout status"
kubectl rollout --namespace $NAMESPACE status sts cas-server --timeout=5s
echo "Done checking rollout status"
set -e

kubectl describe pod --namespace $NAMESPACE cas-server-0

echo "Pod Status:"
kubectl get pods --namespace $NAMESPACE

sleep 10

echo "CAS Server Logs..."
kubectl logs cas-server-0 --namespace $NAMESPACE | tee cas.out

echo "Checking cas server log for startup message"
grep "Started CasWebApplication" cas.out

echo "Running chart built-in test"
helm test --namespace $NAMESPACE cas-server

echo "Checking login page"
curl -k -H "Host: cas.example.org" https://127.0.0.1/cas/login > login.txt
set +e
grep "password" login.txt
if [[ $? -ne 0 ]]; then
  echo "Password not found in login page:"
  cat login.txt
  exit 1
fi
set -e
rm login.txt
