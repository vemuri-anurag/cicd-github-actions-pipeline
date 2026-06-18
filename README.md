# CI/CD Pipeline: Canary Deployments with Automated Rollback

A GitHub Actions pipeline demonstrating a test → build → canary deploy → health check → promote workflow, with automatic rollback on failure.

## Why this pipeline is structured this way

This reflects the kind of CI/CD transformation work I led at FanDuel, where I took deployment pipelines from slow, manual, weekly releases to fully automated, zero-downtime deployments running multiple times a day. The specific design choices below come from real production lessons, not just best-practice checklists:

- **Tests run before anything touches infrastructure.** The `build` and `terraform-plan` jobs both depend on `test` passing first. Fast, cheap feedback (lint + unit tests) happens before slower, more expensive steps (container builds, infra changes).
- **Terraform plan runs on every PR, but never auto-applies.** Infrastructure changes always go through a visible plan output for human review before merge. Auto-apply on PR is a common shortcut that removes a critical safety check — I don't use it.
- **Canary before full rollout, not straight to 100%.** The pipeline deploys a single canary replica first, health-checks it, and only then promotes to the full release. This catches bad deploys (crash loops, failed health checks, misconfigurations) while they're only affecting a small fraction of capacity, not the whole service.
- **The health check script checks restart counts, not just "is it running."** A pod can report `Ready` while still being in an early crash-loop-backoff cycle. Checking `restartCount` catches this class of failure that a simple readiness check alone would miss — this came directly from a real incident where a "healthy-looking" canary was actually silently restarting.
- **Automatic rollback on failure, not just an alert.** If the health check fails, the canary is torn down and the pipeline exits before ever touching the main release. If the full promotion step itself fails, `helm rollback` runs automatically rather than leaving the cluster in a half-deployed state for someone to notice and fix manually at 2am.
- **AWS authentication uses IAM role assumption (OIDC), not long-lived access keys**, for the deploy job — reducing the blast radius if credentials were ever compromised.

## Pipeline stages

```
PR opened/updated
  → test (lint + unit tests)
  → terraform-plan (visible diff, no apply)

Merge to main
  → test
  → build (container image → ECR)
  → deploy
      → canary release (1 replica)
      → health check (readiness + restart count)
      → promote to full rollout (if healthy)
      → automatic rollback (if any step fails)
```

## Files

- `.github/workflows/deploy.yml` — the pipeline definition
- `scripts/health-check.sh` — the canary health verification script, checking both replica readiness and restart counts

## What this doesn't cover (by design)

This example omits secrets scanning, container image vulnerability scanning (e.g. Trivy or Snyk), and multi-environment promotion (dev → staging → production gates), since those would roughly double the length of this example without adding much to the core canary-and-rollback pattern this is meant to demonstrate. In a real production pipeline, I'd add an image scanning step between `build` and `deploy`, failing the pipeline on critical CVEs before they ever reach a cluster.
