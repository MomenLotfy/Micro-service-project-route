# Microshop Helm chart

The chart deploys two replicas of each stateless service, Postgres and Redis
as StatefulSets with persistent volumes, ClusterIP Services, a gateway-only
Ingress, HorizontalPodAutoscalers, PodDisruptionBudgets, and default-deny
NetworkPolicies with explicit application flows.

Pods run as non-root with the restricted Pod Security profile controls:
RuntimeDefault seccomp, no privilege escalation, all Linux capabilities
dropped, read-only root filesystems, and no automatically mounted
service-account token.

The chart does not contain or render secrets. Create the namespace and the
`microshop-secrets` Secret first, using an explicit Kubernetes context:

    ./scripts/generate-secrets.sh
    ./scripts/k8s-create-secrets.sh --context microshop --namespace microshop

For a local cluster, load the locally built images into the cluster, then
install the chart:

    helm upgrade --install microshop ./helm/microshop \
      --kube-context microshop \
      --namespace microshop \
      --wait --timeout 5m

Run the integration test hook after the release is ready:

    helm test microshop --kube-context microshop --namespace microshop

For registry deployments, override every application image repository and set
its immutable digest. Configure `global.imagePullSecrets` with the name of a
registry pull Secret created outside the chart. Enable Ingress TLS only after
creating the referenced TLS Secret through the environment's certificate
process.
