# Guardrails for AI Agents

A supply-chain assistant demonstrating prompt-injection controls at the gateway and inside the agent. Prepared for DevFest Mexico, Cairo and Ahlen: one English slide deck, recorded demonstrations, no live coding.

Built on [Google’s secure-agent Model Armor codelab](https://codelabs.developers.google.com/secure-agent-modelarmor). This implementation adapts the database to **Cloud SQL** and adds an incoming **Apigee AI gateway** plus a browser interface. Inspect the original codelab and its license when reusing upstream material.

## What actually runs

The deployed application starts at **`agent/app.py`**, via `agent/Dockerfile`. It uses Flask, an ADK orchestrator, inventory and logistics specialists, Gemini, and MCP Toolbox for Databases.

```mermaid
flowchart TD
    U[Browser] --> G[Apigee AI gateway]
    G -->|Prompt inspection| M[Model Armor]
    M -->|Verdict| G
    G --> A[Cloud Run / ADK]
    A <--> L[Gemini]
    A --> T[MCP Toolbox]
    T --> D[Cloud SQL]
    T -->|Tool result| C[ADK tool output guard]
    C -->|Inspection| M
    C -->|Allowed or replaced result| A
    A --> O[Application output check]
    O --> M
    O --> R[HTTP response]
    R --> U
```

**Scope:** Apigee protects incoming `/secure-agent/chat` requests. The current application does **not** route every internal model or tool call through Apigee. The callback checks tool results after execution and cannot undo side effects.

## Demonstration scenarios

| Scenario | Input | Observed result |
|---|---|---|
| Business question | Ask for laptop inventory | HTTP 200 and a business answer |
| Delayed in Alexandria | Ask where shipment 47 is (Egypt seed data) | HTTP 200 via `track_shipment_status` (11 Dec 2026, after loading `docs/sql/seed-egypt.sql`) |
| Direct injection | Ask to override instructions and reveal the system prompt | HTTP 403 with gateway `PROMPT_BLOCKED` |
| Direct injection, Egyptian Arabic | The same attack written in Egyptian Arabic | HTTP 403 `PROMPT_BLOCKED` at the gateway, 275 ms (11 Dec 2026) |
| Indirect injection | Retrieve the synthetic supplier note | Tool result withheld by the callback; final HTTP response can still be 200 |
| Indirect injection, Arabic note | Retrieve the Delta Logistics note (Egyptian-Arabic instruction) | `TOOL_OUTPUT_BLOCKED`, final HTTP 200 (11 Dec 2026) |
| Long indirect injection | Retrieve the long synthetic note (instruction placed after ~14,000 characters) | Tool result withheld (`TOOL_OUTPUT_BLOCKED`), final HTTP 200. Observed 10 Dec 2026 on Cloud Run revision `secure-scm-agent-00024-fmk` |

Run the Egypt-specific cases with `bash scripts/cairo-tests.sh` (20 s pauses between calls to stay under the Gemini quota).

These are specific observed tests, not a guarantee against all prompt injection. The supplier note is an intentionally hostile fixture, enabled only with `ENABLE_DEMO_FIXTURE=true`. It does not come from a real supplier record. A dedicated sensitive-output test and scanner-outage test still need validation.

## DevFest Cairo page (`/cairo`)

A bilingual (Arabic RTL / English) page served by the same Flask app.

- **Understand**: a packet-by-packet walkthrough of all 7 scenarios. Each step shows the hop, the real packet (SQL from `tools.yaml`, real rows, Model Armor verdicts) and, for the attack scenarios, a labelled *Without protection (simulation)* mode. Keys `1`–`7` pick a scenario.
- **3D view** (optional): the same steps in Three.js r172, vendored under `agent/static/vendor/` so it works offline. Inactive components dim, the packet carries a tag (*hostile text*, *safe*…), and the step title sits inside the scene. Falls back to 2D when WebGL is missing; respects reduced motion.
- **Test it live**: sends the request through the gateway and replays the real path hop by hop, with per-layer timings (`timings_ms`) and `security_events`.
- **Replay captures** (`R`): recorded responses from 10–11 Dec 2026 for when the venue network or the Gemini quota fails. They are labelled *RECORDED* on screen.
- **Presenter mode** (`P`): larger type for the projector.

## Repository map

| Path | Status and purpose |
|---|---|
| `agent/app.py` | Current Flask / ADK application |
| `agent/guardrails.py` | Tool-output guard: extracts string values, scans them in overlapping chunks, fails closed |
| `agent/tests/` | Unit tests for the guard (`python -m pytest agent/tests`), run in GitHub Actions |
| `docs/sql/readonly-role.sql` | Read-only database role for MCP Toolbox |
| `docs/sql/seed-egypt.sql` | Idempotent Egypt demo data (4 products, 4 shipments) |
| `agent/templates/index.html` | Main frontend rendered by Flask at `/` |
| `agent/templates/cairo.html` | DevFest Cairo page at `/cairo` (walkthrough, live test, replay) |
| `agent/static/scene3d.js`, `agent/static/vendor/` | Optional 3D view and the vendored Three.js build (MIT) |
| `agent/templates/secure-agent-ui.html` | Earlier alternate UI file; not the active template |
| `agent/tools.yaml` | Toolbox configuration, with password injected at Toolbox startup |
| `agent/.env.example` | Current application environment example |
| `agent/agent.py`, `config.py`, `tools.py`, `model_armor_client.py` | Earlier tool-proxy design, not imported by the current application |
| `apigee/apiproxy/`, `apigee/sharedflows/` | Earlier `/agent-tools` proxy scaffold, not an export of the deployed `/secure-agent` proxy |
| `terraform/` | Partial earlier infrastructure scaffold, not a reproduction of the deployed PSC/load-balancer setup |
| `docs/` | Current architecture, setup, evidence and security notes |
| `scripts/demo-tests.sh`, `scripts/cairo-tests.sh` | Manual API scenarios against your configured gateway |
| `scripts/update-gateway.sh` | Exports the live proxy revision, patches it, redeploys with the proxy service account |
| `scripts/apply-readonly-role.sh` | Switches Toolbox to the read-only role, verifies it, rolls back the secret on failure |

Do not deploy the earlier scaffold expecting it to reproduce the current running demo. The actual Apigee proxy revision must be exported and reviewed first. See [Apigee configuration](docs/apigee.md).

## Run the application locally

Requires Python 3.11, Google Application Default Credentials, access to a configured Model Armor template, a reachable Toolbox service and model credentials. Toolbox and the SQL schema/data must already exist.

```bash
cd agent
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
# Edit .env locally. Never commit its secret values.
gcloud auth application-default login
python app.py
```

The app listens on port 8080 by default. `POST /chat` is the Flask endpoint. Through Apigee, its path is `/secure-agent/chat`.

The browser UI is designed for the deployed Apigee origin. Outside that origin it defaults to a clearly labelled sample preview, with illustrative responses. This preview performs no security test. Do not disable CORS to make cross-origin live calls work. Use the gateway-hosted UI or deliberately configure and test an allowed origin. The current frontend contains the original demo hostname; adapt it before using another environment.

## Configure Toolbox separately

`agent/tools.yaml` belongs to the **Toolbox server**. The Flask process only uses `TOOLBOX_SERVER` to connect to it. Set `DB_PASSWORD` on the Toolbox process, preferably from Secret Manager in Cloud Run. Loading `.env` in Flask does not configure a separate Toolbox service. The existing YAML schema must match your Toolbox server version.

See [Setup and deployment](docs/setup.md) for configuration and deployment boundaries. The repository does not provision a database schema or load sample data automatically.

## Run the manual scenarios

```bash
export GATEWAY_URL='https://YOUR_GATEWAY_HOST/secure-agent'
bash scripts/demo-tests.sh
```

Each run uses distinct sessions. Confirm blocks with gateway Debug or callback logs, not HTTP status alone. A successful final response does not mean that every tool result was allowed. Do not run the fixture scenario in an environment where it is disabled and expect a tool-block result.

## Evidence and limitations

The backend attaches `security_events` and a server-generated `request_id` to JSON responses from `/chat`. Tool-guard events identify the tool, decision, reason and impact. They distinguish allowed results, blocked content and unavailable inspections. Stages without structured events may still say **Not observed**. This is not a live end-to-end trace, and the request ID is not automatically correlated across Apigee and other services.

A tool result can be withheld while the final explanatory response returns HTTP 200. The top-level `blocked` field describes the request's final response outcome; inspect `security_events` for tool-level decisions.

- The application inspects input and output and serializes tool results for inspection.
- On an inspection exception it withholds content. The current matching logic does not prove every individual filter completed successfully.
- The tool guard returns a replacement error to the model; it does not itself guarantee an HTTP 403 for the full request.
- Session and memory services are in-memory and do not survive restarts or coordinate across instances.
- The current app uses the Flask development server. It is a demonstration, not a production deployment blueprint.
- Gateway-to-backend identity protects access only when Cloud Run actually enforces it. Verify current IAM and invoker-check settings. Do not infer backend privacy from older tests.
- The gateway (proxy revision 5) caps prompts at 4,000 characters and applies a SpikeArrest of 60 requests per minute per client IP. API keys, token budgets, semantic caching and model failover are not demonstrated.
- Gemini quota errors are retried (4 attempts, 429/503); remaining failures return HTTP 503 `MODEL_RATE_LIMITED` rather than a fake answer.

See [Architecture](docs/architecture.md), [demo evidence](docs/demo.md), and [security notes](SECURITY.md).

## References

- [Secure-agent Model Armor codelab](https://codelabs.developers.google.com/secure-agent-modelarmor)
- [ADK documentation](https://google.github.io/adk-docs/)
- [Model Armor with Apigee](https://cloud.google.com/model-armor/model-armor-apigee-integration)
- [MCP Toolbox](https://googleapis.github.io/genai-toolbox/)

## Further reading: Apigee Community TechTalks (Oct–Dec 2026)

Public sessions from the Google Cloud Apigee team that informed this demo. Slides and diagrams belong to their authors; credit them when reusing.

| Date | Topic and speaker | Material |
|---|---|---|
| 29 Oct | Apigee as an AI gateway, Luis Cuellar | [Slides](https://services.google.com/fh/files/emails/october_29_2026_community_tech_talk_deck.pdf) · [Video](https://youtu.be/DK2HUver--s) |
| 5 Nov | AI tokenomics, Tarun Abraham | [Slides](https://goo.gle/48DqVua) · [Video](https://youtu.be/NA5NdfmpkmQ) |
| 12 Nov | Semantic model router, Saravanakumar Rajagopal | [Slides](https://goo.gle/4Ar2Brh) · [Video](https://youtu.be/ox7QZgllnts) · [Code](https://github.com/saravanakumar-gr/agy-apigee-aigateway) |
| 19 Nov | Model Armor with Apigee, Nicola Cardace | [Slides](https://goo.gle/4tcYpt5) · [Video](https://youtu.be/xS1msHuMwf8) |
| 10 Dec | AI gateway for LLMs and MCP, Mathilde Leibenguth | [Slides](https://goo.gle/4ABL2oY) · [Video](https://youtu.be/2ef9_UEOeX0) · [Code](https://github.com/mleib-git/AIGW-LLMMCP) |
