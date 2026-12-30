# Volume, activity and cost

| One log, per day | Records | Pull time per hour of logs, at least | Busiest hour | Partitions | Log storage a month | Streaming a month | Method |
|---|---|---|---|---|---|---|---|
| 1 GB | 0.7 million | 0.3 min | 0.03 MB/s | 1 | $1.00 | $1.64 | Pull |
| 5 GB | 3.3 million | 1.6 min | 0.17 MB/s | 1 | $7.00 | $8.22 | Pull |
| 10 GB | 6.7 million | 3.2 min | 0.35 MB/s | 1 | $14.50 | $16.44 | Pull |
| 25 GB | 16.7 million | 8.1 min | 0.87 MB/s | 1 | $37.00 | $41.10 | Stream, or filter first |
| 50 GB | 33.3 million | 16.2 min | 1.74 MB/s | 2 | $74.50 | $82.20 | Stream, or filter first |
| 100 GB | 66.7 million | 32.4 min | 3.47 MB/s | 4 | $149.50 | $164.40 | Stream |
| 250 GB | 166.7 million | 81.0 min | 8.68 MB/s | 9 | $374.50 | $411.00 | Stream |
| 500 GB | 333.3 million | 162.0 min | 17.36 MB/s | 18 | $749.50 | $822.00 | Stream |

**Calculated, not measured.** Assumptions: 1,500 bytes per flow record, 1,000 records a page, 0.7 s between pages, no time
counted for OCI to answer; a busiest hour of three times the average; 1 MB/s per partition; 30-day month, 30-day log
retention, 24-hour stream retention, one reader. The record size is rounded from a measured day in the test tenancy
(about 1,470 bytes; Audit about 3,650, rounded to 3,700).

## Measure before you choose

1. **Events:** Logging, Search, Advanced: `search "<compartment-ocid>/<log-group-ocid>" | count` over a normal day.
2. **Bytes:** Monitoring, Metrics Explorer, namespace `oci_logging`: `BytesIngested[1h].groupBy(logObjectName).sum()`, in
   the compartment of the log group.
3. **Partitions:** bytes in the busiest hour / 3,600 / 1,000,000, rounded up. Leave room: partitions cannot be added.

## Signs that a log is too busy to pull

- The integration's searches fall further behind on each run.
- OCI answers 429. The limit, 100 searches a minute and 5 at once, is shared with everyone in the region.
- More than 500,000 records in one minute of one search: the integration stops at 500 pages, and the rest of that
  minute is **lost**.

## Oracle list prices

USD, pay as you go, from [Oracle's price list](https://www.oracle.com/cloud/price-list/) on 2026-12-26. A contract can differ.

| Item | Price |
|---|---|
| Audit, Cloud Guard, Vulnerability Scanning, Connector Hub, IAM | No charge |
| Logging storage | 10 GB free, then $0.05 per GB a month |
| Streaming, in and out | $0.025 per GB each way |
| Streaming, storage | $0.0002 per GB an hour |
| Object Storage, standard | 10 GB free, then $0.0255 per GB a month |
| Functions | 2 million calls and 400,000 GB-seconds free, then $0.20 per million calls |
| Notifications | 1 million HTTPS and 1,000 email a month free, then $0.60 per million HTTPS |
| Streaming with Apache Kafka | $0.10 per OCPU an hour |
| Data Safe | 1 million audit records per target a month included, then $0.10 per 10,000; on-premises targets from $200 a month. The Console says these, and databases on compute or Amazon RDS, cost nothing extra through February 2027 |
| Outbound data | 10 TB a month free, then $0.0085 per GB (North America, Europe, UK), $0.025 (Asia Pacific, Japan, South America), $0.05 (Middle East, Africa) |

## Lower the cost

| Do | Lowers |
|---|---|
| Capture filter for known traffic | Everything, in proportion. The records are gone |
| Log retention at 30 days, archive the rest | Log storage |
| Stream only what cannot be pulled | Streaming |
| Filter at the connector | Streaming only |
| Stream retention at 24 hours | Stream storage; 7 days costs seven times as much and survives a longer outage |
