# empresasbr project guidance

Follow the user’s working agreements and applicable parent instructions.

## Storage and publication

The agreed storage policy is in
[docs/storage-and-retention.md](https://viniciusoike.github.io/empresasbr/dev/docs/storage-and-retention.md).
Read it before changing distribution, archival, retention or
remote-query behavior.

- Use Cloudflare R2 Standard with a custom domain for public
  distribution.
- Retain the latest three successfully published source months publicly.
- Archive completed Parquet builds, manifests and checksums privately in
  Vinicius’s personal OneDrive; OneDrive is not a public query backend.
- Preserve the existing HTTP(S) manifest layout and anonymous user
  access.
- Verify publication and archival before retiring an old public
  snapshot. Preserve build provenance and record which snapshots remain
  available.
- Keep correction builds identifiable; do not silently replace published
  data. Do not mirror raw source ZIPs as part of this distribution
  policy.
- Keep credentials out of repository files and package-user
  configuration.

This is an agreed design, not evidence of deployed infrastructure.
Endpoint tests, archive verification and automation are required before
claiming that distribution is operational. A change to this policy
requires discussion with the user.

## Agent workflow

Automated work on this package follows
[docs/agent-workflow.md](https://viniciusoike.github.io/empresasbr/dev/docs/agent-workflow.md):
roles and models, the stages of an issue, the definition of done, hard
limits and stop rules. Read it before starting any issue. The backlog is
in
[docs/agent-backlog.md](https://viniciusoike.github.io/empresasbr/dev/docs/agent-backlog.md).
