# Craken SBOM Action

Generates an SBOM with your build system's own tool and uploads it to [Craken](https://craken.tinysentinel.com).
Add it as one step after your build.

```yaml
on:
  push:
    tags: ['v*']

jobs:
  sbom:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      # ... your build ...
      - uses: tinysentinel/craken-sbom-action@v0.1.1
        with:
          product: Gateway
          version: ${{ github.ref_name }}
          token: ${{ secrets.CRAKEN_TOKEN }}
```

## Setup

1. In Craken, an organization admin creates a CI token under Settings → Organization → CI tokens. It is shown once and
   starts with `crk_`.
2. In your GitHub repository, add it as an Actions secret named `CRAKEN_TOKEN`.
3. Add the step above to the workflow that builds your release.

## Inputs

| Input | Default | |
|---|---|---|
| `build-system` | `auto` | `auto` or `generic`. Support for wolfBoot, ESP-IDF and Zephyr is coming. |
| `product` | required | Product name in Craken. Created on first upload. |
| `version` | required | Release version, usually the tag. |
| `token` | | Craken CI token (`crk_…`). Keep it in a secret. |
| `path` | `.` | Directory to scan. |
| `upload` | `true` | `false` generates and checks the SBOM without uploading it. No token needed. |
| `supabase-url`, `publishable-key` | Craken | Craken's API. Only change these if Craken tells you to. |

Output `release-id`: the Craken release id. It is empty when `upload` is `false`, and when that release already had
an SBOM of this format.

## What it does

1. **Detect** (`auto`): wolfBoot if `Makefile` has an `sbom:` target; ESP-IDF if `sdkconfig` and `CMakeLists.txt`
   with `idf_component`/`project(`; Zephyr if `west.yml` or `prj.conf`; otherwise `generic`. Set `build-system` to
   override.
2. **Generate**: `generic` runs [Syft](https://github.com/anchore/syft) (pinned, checksum-verified) on `path` and
   writes CycloneDX JSON. Syft reads lockfiles, so commit yours.
3. **Upload**: checks the file is JSON with `bomFormat` + `specVersion` (CycloneDX) or `spdxVersion` (SPDX) and at most
   20 MB, then uploads it with your token. If that release already has an SBOM of this format, it prints a notice and
   succeeds, so rerunning a tag doesn't fail your build. Stored SBOMs are never replaced; ship a new version instead.
4. **Artifact**: keeps the SBOM as a workflow artifact.

The token is never printed. It only lets you upload SBOMs to your own organization; revoke it in Craken if it leaks.
Vulnerability matching happens in Craken after upload, not in the Action.

Runs on Linux and macOS runners (x64 and ARM64).

## License

MIT
