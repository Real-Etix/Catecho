# ZIPFoundation provenance

Official repository: https://github.com/weichsel/ZIPFoundation
Release: 0.9.20 (annotated tag object `86fc841708997c5bce8545e23845125f4eb28493`).
Resolved immutable commit: `22787ffb59de99e5dc1fbfe80b19c97a904ad48d`.
Fetched from https://codeload.github.com/weichsel/ZIPFoundation/tar.gz/22787ffb59de99e5dc1fbfe80b19c97a904ad48d
Source archive SHA-256: `ba757a26a7a7cdad2729e0f19b24aace24f7a06264fed0ba69afb6bb1e1091c3`.
License: MIT; original LICENSE retained. Sources (including CZLib and PrivacyInfo.xcprivacy) copied unchanged. `original-sha256.json` records every copied upstream file.

On macOS the original sources use Apple's Compression framework. The local static-module build does not generate or modify upstream code. SwiftPM uses the same original local source target and its privacy manifest. Catecho reads archive entries through bounded consumers, verifies returned CRCs, and never extracts archive paths to disk. No dependency fetch occurs at runtime.
