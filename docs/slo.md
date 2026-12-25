# QuickOrder SLOs

- **Status:** Draft. These targets are not what the live alerts use yet; see [Gaps](#gaps-to-close).
- **Date:** 2026-12-25

## Objectives

| | What counts as good | Target | Window |
|---|---|---|---|
| Availability | The response is not a 5xx | 99.5% of requests | Rolling 28 days |
| Latency | The response takes less than 300 ms | 95% of requests | Rolling 28 days |

**Which requests count:** all API requests, measured inside the API by the `http_request_duration_seconds` metric. Probes (`/healthz`, `/readyz`) are excluded, because they would make the numbers look better than what customers see.

**4xx responses count as good.** They mean the API correctly rejected a bad request, such as a missing `Idempotency-Key`.

**Why 28 days:** it is exactly four weeks, so every window contains the same number of weekends.

## Error budget

The availability budget is the 0.5% of requests that may fail.

- Out of 100,000 requests in 28 days, 500 may fail.
- As a total outage with even traffic, that is about 3 hours 22 minutes.

| Budget left | What we do |
|---|---|
| More than 50% | Release normally |
| Less than 50% | Look for the cause; avoid risky changes |
| None | Only reliability and security fixes until the budget recovers |

## Measuring it

Availability over the last hour:

```promql
1 - (
  (sum(rate(http_request_duration_seconds_count{job="quickorder-metrics",status_code=~"5.."}[1h])) or vector(0))
  / sum(rate(http_request_duration_seconds_count{job="quickorder-metrics"}[1h]))
)
```

Share of requests under 300 ms (works only once gap 2 is closed):

```promql
sum(rate(http_request_duration_seconds_bucket{job="quickorder-metrics",le="0.3"}[1h]))
/ sum(rate(http_request_duration_seconds_count{job="quickorder-metrics"}[1h]))
```

## Alerting

Alert on **burn rate**: how fast the budget is being spent. A burn rate of 1 uses up exactly the whole budget in 28 days. Each alert needs both windows above the threshold, so it is significant and still happening.

| Alert | Burn rate | Windows | Error ratio at 99.5% | Action |
|---|---|---|---|---|
| Fast | 14.4 | 1 h and 5 min | 7.2% | Page |
| Medium | 6 | 6 h and 30 min | 3% | Page |
| Slow | 1 | 3 d and 6 h | 0.5% | Ticket |

A separate alert pages when no API pod is ready. In a total outage no request reaches the API, so the error ratio alone would not show it.

## Gaps to close

1. **The live target is different.** The alerts and dashboard in `quickorder-config` use 99.9% over 30 days. Either they or this document must change.
2. **300 ms cannot be measured exactly.** The histogram has buckets at 250 ms and 500 ms, but none at 300 ms. `src/metrics.js` needs a `0.3` bucket.
3. **28 days cannot be measured.** Prometheus keeps 7 days of data, so it needs longer retention or a stored long-term ratio.
4. **There is no latency alert.** The dashboard shows latency percentiles, but nothing alerts on the 300 ms target.
5. **Some failures are invisible.** The API measures itself, so requests that never reach it, or whose connection drops before the response is sent, are not counted.
