# Secure supply chain demo

From commit to running pod: no secrets in Git, a scanned image, an SBOM, a keyless signature,
and a cluster that refuses anything else. Everything runs on GitHub's runners.

```mermaid
flowchart LR
  A[Commit] --> B{gitleaks}
  B -->|clean| C[Build once]
  C --> D{Trivy gate}
  D -->|pass| E[Push to GHCR]
  E --> F[Syft SBOM]
  F --> G[cosign sign + attest<br/>keyless]
  G --> H[cosign verify]
  H --> I{Kyverno admission}
  I -->|our signature| J[Pod runs]
  I -->|anything else| K[Rejected]
  L[Falco] -. watches at runtime .-> J
```

Falco is tested in its own throwaway cluster (job 5).

## How signing works

```mermaid
sequenceDiagram
  participant P as Pipeline
  participant G as GitHub OIDC
  participant F as Fulcio
  participant R as Rekor log
  participant C as GHCR
  participant K as Kyverno
  P->>G: who am I?
  G-->>P: token (repo, workflow, branch)
  P->>F: token + temporary public key
  F-->>P: short-lived certificate
  P->>R: record the signature
  P->>C: store signature and SBOM next to the image
  K->>C: read them at deploy time
  K->>K: is it our workflow on main?
```

No private key is stored anywhere.

## Threats and controls

| Threat | Control | Proof (pipeline job) |
|---|---|---|
| Secret committed to Git | gitleaks over full history | 1 |
| Vulnerable image shipped | Trivy gate, SARIF report | 2 |
| Unknown contents | Syft SBOM, signed attestation | 2, 3 |
| Image swapped in the registry | Deploy by digest, verify signature | 3, 4 |
| Someone else's signature | Kyverno trusts only this workflow on `main` | 4 |
| Root or unbounded pod | Kyverno hardening rules | 4 |
| Attack inside a running container | Falco alert | 5 |
| Tampered pipeline dependency | Actions and base images pinned by SHA | workflow file |

## Results

- [Passing run](https://github.com/syedammarsuhail/secure-supply-chain-demo/actions/runs/51187481075) and [its key output](docs/evidence/pipeline-results.txt).
- [The first run](https://github.com/syedammarsuhail/secure-supply-chain-demo/actions/runs/51182694896) was **stopped by the Trivy gate** (5 fixable HIGH findings in libraries bundled with `pip`). The fix was to remove `pip` from the runtime image, not to loosen the gate.

## Verify it yourself

```bash
cosign verify ghcr.io/syedammarsuhail/secure-supply-chain-demo@sha256:481064c232e39af2dd626e0c045f53321989144c6a3a1b4428a258700c92dea7 \
  --certificate-identity https://github.com/syedammarsuhail/secure-supply-chain-demo/.github/workflows/pipeline.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Limits

- A demo on a throwaway `kind` cluster, not a production platform.
- A signature proves origin and integrity, not that the image has no flaws.
- The Trivy gate ignores flaws that have no fix yet.
- Protecting `main` matters: whoever can change the workflow there can sign.
- No network policies, DAST or dependency update automation yet.
- The "signed but no SBOM" rejection is written in the policy but not tested.
- Python's indirect dependencies are not hash-locked. The Kyverno manifest, Falco chart and busybox image are pinned by version, not digest.
- The `unsigned-*` and `wrongkey-*` tags in the package are deliberate test images. Do not run them.
