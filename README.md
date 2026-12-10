# DevSecOps for infrastructure as code on Azure

[![PR checks](https://github.com/aoussix/iac-devsecops/actions/workflows/pr.yml/badge.svg)](https://github.com/aoussix/iac-devsecops/actions/workflows/pr.yml)
[![Deploy](https://github.com/aoussix/iac-devsecops/actions/workflows/deploy.yml/badge.svg)](https://github.com/aoussix/iac-devsecops/actions/workflows/deploy.yml)
[![Drift detection](https://github.com/aoussix/iac-devsecops/actions/workflows/drift.yml/badge.svg)](https://github.com/aoussix/iac-devsecops/actions/workflows/drift.yml)

A secure, passwordless delivery pipeline for Azure infrastructure, built with Terraform, GitHub Actions and OpenID Connect.

Every change to the infrastructure goes through a pull request, where it is security-scanned and previewed against Azure before it can be merged. Deployment waits for a person to approve the exact plan. The pipeline signs in to Azure without any stored password or secret, Azure Policy enforces the same rules for any tool, and a nightly check raises an alert if Azure drifts from the code.

*Built and tested by Aouss Al-Twaijry (Microsoft Certified: Azure Solutions Architect Expert) in an Azure for Students subscription. The full step-by-step build log, with evidence for every stage, is in [docs/DevSecOps_IaC_Build_Log.pdf](docs/DevSecOps_IaC_Build_Log.pdf).*

## Why this matters

Most cloud security incidents start with **misconfiguration** or **leaked credentials**. This design addresses both:

- Misconfigurations are caught in the code before deployment, blocked by policy at deployment, and detected afterwards.
- There are no long-lived credentials to leak. Each pipeline run receives a short-lived token that Azure trusts only for this repository and context.

## Methodology: security before, during and after deployment

> [!IMPORTANT]
> No single control is trusted on its own. Each phase of a change has its own independent check, so a gap in one layer is caught by the next. This is defence in depth applied to the whole delivery lifecycle.

```mermaid
flowchart LR
    subgraph before[BEFORE deployment]
        b1[Pull request<br/>Checkov scan<br/>fmt, validate, plan]
        b2[Required checks<br/>merge blocked on failure]
    end
    subgraph during[DURING deployment]
        d1[Saved plan<br/>human approval]
        d2[OIDC sign-in<br/>least-privilege RBAC]
        d3[Azure Policy<br/>deny non-compliant requests]
    end
    subgraph after[AFTER deployment]
        a1[Nightly drift check<br/>GitHub issue on difference]
        a2[Defender for Cloud<br/>posture and secure score]
        a3[Controlled destroy<br/>confirmation and approval]
    end
    before ==> during ==> after
```

| Phase | Question it answers | Controls | Proven by |
|---|---|---|---|
| **Before** deployment | Is the code safe to merge? | Checkov scan in every pull request, Terraform fmt, validate and plan, required checks on `main` | 8 findings triaged (3 fixed, 5 accepted with reasons); merge blocked until checks passed |
| **During** deployment | Is this exact change approved, by the right identity, within the rules? | Saved plan shown before approval, `production` environment reviewer, OIDC with no secrets, least-privilege RBAC, Azure Policy Deny | Approved deploy of exactly the planned changes; non-compliant request refused with `RequestDisallowedByPolicy` |
| **After** deployment | Does Azure still match the code, and is it secure over time? | Nightly drift detection, Defender for Cloud posture, controlled teardown | Manual portal change detected, fixed through an approved deployment and verified clean; destroy blocked by wrong confirmation and by a rejected approval |

The loop closes: anything found after deployment becomes a pull request, and goes back through the *before* checks.

## Architecture

```mermaid
flowchart TB
    dev([Engineer]) -->|1| repo[GitHub repository<br/>main protected by ruleset<br/>push protection]

    subgraph gha[GitHub Actions: GitHub-hosted runners]
        pr[PR checks<br/>Checkov scan<br/>fmt, validate, plan]
        plan[Deploy: Plan<br/>saved plan file]
        apply[Deploy: Apply<br/>exact approved plan]
        drift[Drift check<br/>nightly]
        destroy[Destroy<br/>typed confirmation]
    end

    repo -->|2| pr
    pr -->|3| sec[GitHub Security tab<br/>code scanning]
    pr -->|4 required checks| repo
    repo -->|5 merge to main| plan
    plan --> apply
    approve([Required reviewer<br/>production environment]) -->|6| apply
    approve --> destroy

    pr -.->|7 OIDC| entra[Microsoft Entra ID<br/>managed identity<br/>federated credentials]
    apply -.->|7 OIDC| entra

    subgraph azure[Azure subscription]
        state[(Terraform state<br/>account keys disabled)]
        subgraph rg[rg-iac-demo]
            vnet[VNet + subnet + NSG]
            st[Storage account<br/>no keys, no public access]
        end
        policy{{Azure Policy<br/>4 deny assignments}}
        dfc[Defender for Cloud<br/>free posture tier]
    end

    entra -.->|8 RBAC roles| azure
    apply -->|9| state
    apply -->|10| rg
    policy -.->|11 deny| rg
    dfc -.-> rg
    drift -->|12| issue[GitHub issue<br/>label: drift]
```

### Dataflow

1. An engineer proposes a change to the Terraform code through a pull request. The `protect-main` ruleset blocks direct pushes, force pushes and deletion of `main`.
2. The pull request triggers the PR checks on a GitHub-hosted runner.
3. Checkov scans the Terraform code. Results are uploaded to the GitHub Security tab as SARIF.
4. Terraform runs `fmt`, `validate` and `plan`. Both the security scan and the plan are **required checks**, so failing code cannot be merged.
5. The merge into `main` triggers the deploy workflow, which saves the plan to a file and shows it on the run summary.
6. The apply job targets the `production` environment and waits for the required reviewer to approve the plan. Production accepts deployments from `main` only.
7. Every job signs in to Microsoft Entra ID with a short-lived OIDC token, matched to a federated credential on a user-assigned managed identity. No secrets are stored in GitHub.
8. The identity acts only within its Azure RBAC roles: Contributor on the workload resource group, and Storage Blob Data Contributor on the state container.
9. Terraform reads and writes its state in a storage account with account keys disabled, using Entra ID only.
10. Apply builds exactly the approved plan.
11. Azure Policy denies non-compliant resources inside Azure, whoever creates them.
12. A nightly drift check compares Azure with the code and opens (or updates) a GitHub issue if they differ.

## Workflows

| Workflow | Trigger | What it does | Azure credential |
|---|---|---|---|
| `pr.yml` | Pull request to `main` | Checkov scan, then fmt, validate and plan | `gh-pr` |
| `deploy.yml` | Merge to `main` (infra changes) or manual | Plan, approval, apply the saved plan | `gh-main`, then `gh-prod-env` |
| `drift.yml` | Nightly or manual | Plan with `-detailed-exitcode`; opens a `drift` issue on differences | `gh-main` |
| `destroy.yml` | Manual only, typed confirmation | Destroy plan, approval, apply the saved destroy plan | `gh-main`, then `gh-prod-env` |

## What was built

| Resource | Purpose | Key settings |
|---|---|---|
| Virtual network and subnet | Network for workloads | 10.20.0.0/16, subnet 10.20.1.0/24 |
| Network security group | Default inbound deny on the subnet | Associated with the subnet |
| Storage account | Hardened data store | Account keys disabled, public network access disabled, TLS 1.2, soft delete 7 days, SAS expiry 1 hour |
| Terraform state (foundation) | Remote state with locking | Account keys disabled, Entra ID access only |
| Managed identity (foundation) | Pipeline identity | Three federated credentials, no secrets |

## Tested, not assumed

Each control was tested with a deliberate failure:

- **Security scan:** the first scan raised 8 findings. 3 were fixed and 5 were accepted with written reasons recorded in the code as Checkov skip comments.
- **Required checks:** merging was blocked until the scan and the plan passed.
- **Azure Policy:** a non-compliant storage account created from the command line was refused with `RequestDisallowedByPolicy`, and enabling account keys in the portal was blocked.
- **Drift:** a manual portal change (soft delete 7 to 3 days) was detected, raised as an issue, fixed through an approved deployment and verified clean.
- **Destroy safeguards:** wrong confirmation text stopped the run before Terraform started; the correct text produced a plan of 5 resources, and the approval was rejected so nothing was deleted.

## Design decisions

| Decision | Reason |
|---|---|
| User-assigned managed identity instead of an app registration | The subscription sits in a directory where app registrations are restricted; federated credentials work on both |
| New Zealand North region | The subscription policy blocks Australian regions; a production deployment for an Australian client would use Australian regions for data residency |
| Checkov in the pipeline plus Azure Policy at runtime | Free, early feedback in the pull request, with policy as the safety net for any tool |
| Saved plan applied after approval | The reviewer approves an exact set of changes; a stale plan is refused |
| Policy assigned by the subscription owner, not the pipeline | Separation of duties: the pipeline being governed cannot change its own guardrails |
| Drift fixed through an approved deployment, not automatically | An automatic fix could undo an intentional emergency change without review |
| Paid Defender plans left off | No sensitive data in a short-lived demo; Defender for Storage would be justified for real data |

## Production improvements

This is a single-environment demonstration. In production I would add:

- **Private runners** inside the virtual network (self-hosted or GitHub-hosted with Azure private networking), with **private endpoints** for the state and workload storage.
- **Separate identities per environment and purpose**, including a read-only identity for pull requests and drift checks.
- **Multiple environments** (dev, test, prod) with promotion between them and more than one reviewer.
- **Policy as code** in a separate platform repository, rolled out with Audit first, then Deny.
- **Diagnostic settings** and alerting to a Log Analytics workspace.

## Repository structure

```
.github/workflows/
  pr.yml        Pull request checks (Checkov, fmt, validate, plan)
  deploy.yml    Plan, approval, apply
  drift.yml     Nightly drift detection
  destroy.yml   Controlled teardown
infra/
  providers.tf  Terraform and azurerm provider, remote state backend (OIDC, Entra ID)
  variables.tf  Region and tags
  main.tf       Network, NSG and hardened storage account
  .terraform.lock.hcl  Pinned provider version
```

## Reproduce it

Prerequisites: an Azure subscription where you are Owner, and a GitHub repository.

1. Create the foundation by hand (once): a resource group for state with a storage account (keys disabled) and a `tfstate` container; the workload resource group; a user-assigned managed identity with federated credentials for pull requests, `main` and the `production` environment; role assignments (Contributor on the workload resource group, Storage Blob Data Contributor on the state container).
2. Add repository variables: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TF_STATE_SA`.
3. Create the `production` environment with a required reviewer and deployments from `main` only, and a ruleset on `main` requiring a pull request and the two checks.
4. Open a pull request with a change under `infra/`, let the checks pass, merge, and approve the deployment.
5. When finished, run **Destroy** and type `destroy-rg-iac-demo` to confirm.

## Cost

The workload costs cents per day: the network resources are free and the storage accounts are empty. GitHub-hosted runners are free for public repositories, Azure Policy and the Defender for Cloud posture tier are free, and the destroy workflow removes the workload when it is no longer needed.
