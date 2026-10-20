# Storage and retention decision

Agreed on 2026-10-18. This records the intended setup; hosting, archival
automation and production endpoint validation have not been implemented.

## Public distribution

Use Cloudflare R2 Standard behind a custom domain. Retain the latest three
successfully published monthly snapshots. Keep the existing HTTP(S)
`base_url` interface and the `<month>/parquet/manifest.csv` layout, with
table files at the relative paths listed in the manifest.

Publish the faithful Parquet layer and its manifest, not the source ZIPs.
Keep credentials in the publisher's secret store; package users should
query public files without credentials. Do not use the development-only
`r2.dev` endpoint as the production host.

## Private archive

Use Vinicius's existing personal OneDrive account as a private archive of
completed monthly Parquet builds, manifests and checksums. Keep older
snapshots there after they leave public retention, subject to available
capacity. This is not a promise of permanent preservation.

Upload only completed builds from a staging directory. Verify the archived
copy against recorded checksums before treating the archive as complete.
Keep month and build versions separate; do not silently overwrite a
previously published build. Record the source provenance and package commit
needed to identify each build.

OneDrive is not a public query backend. Older snapshots would require a
manual restore or a local copy before analysis. No Microsoft authentication
or sharing-link resolver is planned for the package.

## Publication and retirement gates

1. Build and validate the new month locally or in CI.
2. Upload its Parquet files to a versioned publication location and verify
   their sizes and checksums before publishing the manifest.
3. Check anonymous HTTP byte-range access and actual DuckDB queries against
   the public endpoint, including the largest shard.
4. Archive the completed build in OneDrive and verify the archived copy.
5. Update the availability catalog only after publication succeeds. Retire
   the oldest public month only when the new month passes all gates and the
   oldest month's archive is verified. A failure must preserve the existing
   public snapshots.

Retain a small permanent catalog of month/build identifiers, source
provenance, checksums and public availability. Removing public files must
not erase their provenance. The three-month window counts distinct source
months, not correction builds. Correction-version grace periods and the
catalog format remain implementation decisions.

Public retention limits remote reproducibility: an analysis using a retired
month requires a retained local copy or restoration from the private archive.
Document this limitation before release.

## Size, cost and alternatives

The full October 2026 build recorded in `ROADMAP.md` produced 5.48 GB of
Parquet. At roughly 5.5 GB per month, three public months occupy 16.5 GB;
one year occupies 66 GB. Ten years would occupy about 660 GB if sizes stayed
constant, excluding corrections and other account contents.

At the R2 rates checked on 2026-10-18, three snapshots cost approximately
$0.11/month in storage after the account's 10 GB-month free allowance.
Standard storage costs $0.015/GB-month, has no egress fee, and includes
10 million Class B read operations per month. Extra reads, billing-unit
rounding, shared account usage, taxes, domain registration and CI can affect
the total. Recheck pricing before deployment.

The largest measured shard is about 1.57 GB, above Cloudflare's ordinary
512 MB CDN cacheable-file limit. Serving from R2 remains possible, but do
not assume edge-cache acceleration. Measure query latency, transferred bytes
and request counts from Brazil before release.

Hugging Face remains an optional future discovery mirror. Its free public
storage is best-effort; a second publication target is deferred. Backblaze
B2, S3, GitHub Releases and Zenodo were considered, but none is needed for
the initial setup. Revisit retention and mirrors when user demand justifies
the maintenance.

## References

- [R2 pricing](https://developers.cloudflare.com/r2/pricing/)
- [R2 public buckets and custom domains](https://developers.cloudflare.com/r2/buckets/public-buckets/)
- [Cloudflare cache limits](https://developers.cloudflare.com/cache/concepts/default-cache-behavior/)
- [Hugging Face storage policy](https://huggingface.co/docs/hub/storage-limits)
- [Microsoft Graph downloads and byte ranges](https://learn.microsoft.com/en-us/graph/api/driveitem-get-content?view=graph-rest-1.0)

Microsoft's documented download flow uses temporary resolved URLs. This
adds integration work for remote queries and is one reason OneDrive is
reserved for private archival. No personal OneDrive endpoint was benchmarked.
