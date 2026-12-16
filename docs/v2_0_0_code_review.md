# LAN Audio v2.0.0 release review

The repository owner directed two source-code reviews, no test runs and retention of the v1 signing policy for v2.0.0. This is not a record of hardware, emulator or automated test acceptance. Compilation, package metadata and hashes, and APK signature verification are release integrity checks, not product tests.

1. **Release and trust path.** Reviewed the v1.23 publication workflow, the v2 stage and publish workflow, tag and environment protections, asset names and manifest handling, and all Android signer references. v1.23 Windows was published without Authenticode; v2.0.0 uses the same unsigned signing policy with the v2 Windows x64 installer. Android reuses the existing v1 keystore, with a pinned public SHA-256 signer fingerprint verified against v1.23. Both workflow paths require exact source, exact artifacts, GitHub production review and the repository's existing publication immutability requirement. No production gate is deemed passed by this document.
2. **Shipping code.** Independently reviewed Windows desktop launch and update entry points, Linux default-output selection and Pulse monitor ownership, and Android release debug-command gating and playback integration at the base candidate `e56e705a56eae3cd17f743ef555a335afe05c749`. No definite shipping-code blocker was found from source inspection; this does not establish runtime behavior.

macOS remains experimental and is not a stable download. Existing RC assets are not republished. Later v2 stable tags retain the normal testing and Windows signing requirements.
