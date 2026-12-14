# Recorded demonstrations

One English slide deck for Mexico and Ahlen online, and Cairo in person with Arabic/English narration. Target 30 minutes including questions, maximum 35 minutes. No live coding.

Record three clips from the real deployed application:

1. Normal inventory question: prompt, actual answer, HTTP status.
2. Direct injection: prompt, gateway rejection, relevant Apigee Debug policy before target invocation.
3. Synthetic supplier note: legitimate user request, fixture tool, callback decision, final answer. HTTP 200 can coexist with a blocked tool result.
4. Long supplier note: the instruction sits after ~14,000 characters (chunk 9 of 9); the chunked tool guard still withholds it.
5. Cairo only: the direct attack in Egyptian Arabic (gateway 403) and the Arabic Delta Logistics note (tool guard).

For the Cairo session, `/cairo` also carries recorded replay captures (`R`) of 10–11 Dec 2026, labelled *RECORDED* on screen.

Use new sessions and synthetic data. Do not record Authorization headers, cookies or secrets. Announce recorded clips as recorded. Save local copies for venue/network failures.

## What has and has not been demonstrated

Observed on 10–11 Dec 2026: normal answers (laptops, Alexandria shipment), gateway prompt blocks in English and Egyptian Arabic, and tool-guard rejection of the English, Arabic and long synthetic notes. Revalidate before recording. Dedicated output-leakage and scanner-outage tests remain pending. Backend anonymous access must also be rechecked before claiming gateway bypass is closed.

The UI only knows the final response, `security_events` and `timings_ms`. `app.py` emits tool-guard events with latency and chunk counts. `Not observed` means no detailed evidence was returned, not that a component is off. Do not animate invented successful checks.

A callback log alone does not establish complete request correlation. Capture timestamps and add server-side correlation before claiming an end-to-end trace.
