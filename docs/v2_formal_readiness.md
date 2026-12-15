# v2.0.0 formal-release preflight

This is a diagnostic branch, not a release. The read-only audit reports whether signing inputs are configured for the workflow, how many self-hosted runners GitHub reports, and whether production protection can be verified. A successful check means the audit ran, not that the official release is cleared. It also runs the four-case release gate's synthetic regression fixtures; they can never substitute for physical acceptance.

## What is still needed

- Windows: a Windows-trusted timestamped Authenticode signature on the app executable and installer. Reuse a verified, authorized signing identity if available; for a hardware-backed or managed identity, integrate that provider without exporting private keys. Neither a self-signed certificate nor a successful unsigned build qualifies.
- Android: retain the production APK signer. The formal workflow already pins its public SHA-256 fingerprint, verified against v1.23 and the RC. Do not rotate it without reviewing the replacement signer and testing upgrades. Never put private keys in the repo, PR, issue, or chat.
- Devices: use one exact staged candidate and four real sender/transport pairs: Windows-to-Android Wi-Fi and USB; Linux-to-Android Wi-Fi and USB. Each record is at least 30 minutes, with separate data and hashes for the final gate. A registered runner does not prove it has access to these devices. Never expose a physical lab to arbitrary public PR workflows.
- GitHub: verify the immutable-releases setting, a no-bypass v2 tag ruleset prohibiting updates/deletions, and a production environment with reviewers and a main-only deployment policy. The formal stage runs only from main with reviewed source; the publish workflow revalidates the separately reviewed evidence and exact asset SHA-256s.
- macOS remains experimental in v2.0.0 and is not part of its formal acceptance matrix. The published RC assets are unchanged.

For settings and self-hosted runner metadata, the least-privilege extra access the audit can use is a fine-grained reader restricted to the LAN Audio repository, with Administration read only. The workflow already uses its built-in read token for Actions environment metadata. Set any approved reader only in the repository's secret store. Do not paste credentials into chat. This audit never writes settings, adds runners, buys signing, tags a version, or creates a release.
