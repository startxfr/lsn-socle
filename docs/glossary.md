# Glossary

The words that the README, the ADRs and the WPs use without explaining. Alphabetical in each group.

## Clusters and installers

| Term | Meaning |
|---|---|
| **ABI**, Agent-based Installer | An OpenShift installer for bare metal and disconnected sites: it builds an image that you boot on the machines, and an agent on them installs the cluster. It needs no separate bootstrap machine. |
| **AKS**, **EKS**, **GKE** | The managed Kubernetes services of Azure, AWS and Google Cloud. |
| **ARO** | Azure Red Hat OpenShift, OpenShift managed on Azure. |
| **Compact cluster** | A cluster of 3 nodes that are both control plane and workers. |
| **Elastic Metal** | The bare metal servers of Scaleway. |
| **IPI**, Installer-Provisioned Infrastructure | The OpenShift installer creates the infrastructure itself (instances, network, load balancers) on a supported platform, such as AWS. |
| **Kapsule** | The managed Kubernetes service of Scaleway. |
| **OKD** | The community distribution of Kubernetes that OpenShift is built from. No Red Hat subscription, so no Red Hat pull secret. |
| **OpenShift** | The Red Hat distribution of Kubernetes, with its own installer, router, security model and operators. |
| **ROSA** | Red Hat OpenShift Service on AWS, OpenShift managed on AWS. |
| **SNO**, single-node OpenShift | The control plane and the workloads run on one node. No high availability. The STARTX lab is one. |
| **Standard cluster** | 3 control plane nodes and separate worker nodes. |
| **UPI**, User-Provisioned Infrastructure | You create the machines, the network, the load balancers and the DNS yourself; the installer only generates what the nodes boot with. |

## On the cluster

| Term | Meaning |
|---|---|
| **CNPG**, CloudNativePG | The Kubernetes operator that runs the PostgreSQL clusters of the suite. |
| **Default StorageClass** | The storage class that a volume claim gets when it names none. The suite needs one. |
| **MetalLB** | A load balancer for clusters without a cloud: it gives a Service of type `LoadBalancer` an address. In *L2* mode it answers ARP requests, so it needs a network where that works (not a public cloud). |
| **NLB** | The AWS Network Load Balancer. On AWS it replaces MetalLB for the inbound TCP of a Service, such as the mail port. |
| **OBC**, ObjectBucketClaim | A request for an S3 bucket that a provisioner answers. On OpenShift the provisioner is ODF. |
| **ODF** | OpenShift Data Foundation, the storage layer of OpenShift. It needs several nodes, so not a single node. |
| **OLM** | Operator Lifecycle Manager: installs and upgrades operators from a catalog (`CatalogSource`, `Subscription`, `InstallPlan`, `ClusterServiceVersion`). |
| **RHBK** | Red Hat build of Keycloak, the supported Keycloak operator on OpenShift. The community Keycloak operator is the alternative, and the one for OKD. |
| **SCC**, Security Context Constraints | The OpenShift rules for what a pod may do (user ID, volumes, capabilities). Most pods run under `restricted-v2`. OpenSearch gets a dedicated SCC. |
| **Tuned profile** | A node setting applied by the OpenShift Node Tuning Operator. OpenSearch needs `vm.max_map_count` raised through one. |
| **UWM**, user workload monitoring | The OpenShift option that scrapes the metrics of applications outside the platform namespaces. |

## Credentials and outputs

| Term | Meaning |
|---|---|
| **kubeadmin** | The temporary administrator that an OpenShift installer creates. Its password and the kubeconfig are written in the installer directory. Secret. |
| **kubeconfig** | The file that gives access to a cluster. Secret. |
| **Pull secret** | The Red Hat file that lets a cluster pull the OpenShift images. Secret. OKD does not need the Red Hat one. |
| **Hosted zone** (Route 53) | The DNS zone of a domain in AWS. An IPI install on AWS needs one for the base domain, or a delegated sub-zone. |

## Tools

| Term | Meaning |
|---|---|
| **Ansible collection** | A versioned package of roles, playbooks and modules. This repository is one, `startx.lasuite_socle`. |
| **Backend** (OpenTofu) | Where OpenTofu keeps its state. Here, an S3 bucket ([ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md)). |
| **Module**, **root** (OpenTofu) | A module is reusable code; a root is the directory that you plan and apply, with its own state. |
| **OpenTofu** | The open source fork of Terraform, the reference tool of this project. |
| **Plan file** | The saved result of `tofu plan`. Only a plan that was saved and read is applied. |
| **Role**, **playbook** (Ansible) | A role is a reusable set of tasks; a playbook runs roles on a target. |
| **State** (OpenTofu) | What OpenTofu knows about the resources it manages. It can hold secret values. |

## This project

| Term | Meaning |
|---|---|
| **ADR**, **WP** | An Architecture Decision Record, and a Work Package. See [ADR-0001](adr/ADR-0001-record-decisions.md). |
| **Environment file** | The file that describes one cluster for a playbook. It holds paths and settings, never a secret. |
| **lsn-operator** | The Kubernetes operator that deploys La Suite numérique on a cluster. |
| **lsn-startx-context** | The repository that coordinates the STARTX work on La Suite numérique: rules, roadmap, lab. |
| **Socle** | French for "base". The layer under the suite: the cluster and what the operator needs on it. |
| **Suite**, **SuitePlatform** | The two main resources of `lsn-operator`: a `SuitePlatform` holds what tenants share (Keycloak, OpenSearch); a `Suite` is one tenant. |
| **Target** | One place and one way to get a cluster, such as `aws_ipi`. One playbook each. |
