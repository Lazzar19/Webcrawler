# Webcrawler

> An educational, production-style concurrent crawler built to explore HTTP, backpressure and politeness — not a replacement for Scrapy.

A polite, deterministic command-line web crawler for one origin, written in Node.js.
It keeps a record for every URL it finds, including why it was skipped or why it failed,
and returns the same results in the same order at any concurrency.

[![CI](https://github.com/Lazzar19/Webcrawler/actions/workflows/ci.yml/badge.svg)](https://github.com/Lazzar19/Webcrawler/actions/workflows/ci.yml)
![Node.js](https://img.shields.io/badge/Node.js-24-green?style=flat&logo=node.js)
![Jest](https://img.shields.io/badge/tested%20with-jest-orange?style=flat&logo=jest)
[![License](https://img.shields.io/badge/license-ISC-blue?style=flat)](LICENSE)

**Highlights:** fixed worker pool over one queue · stable results in queue order ·
per-origin rate limiting with robots.txt `Crawl-delay` · hop-by-hop redirect checks ·
timeouts, retries with backoff, size limits · URL-trap guards · duplicate-page detection ·
console / JSON / CSV output · tests against a local HTTP server.

![Demo: crawling the local demo site](docs/demo.gif)

<sub>Recorded with [vhs](https://github.com/charmbracelet/vhs): `vhs docs/demo.tape`.</sub>

## Quick start

Requires Node 24 (`backend/.nvmrc`).

```bash
npm install --prefix backend
npm run verify                      # lint, then tests
node backend/tests/fixtures/demo.js # crawl a local demo site
```

## What a crawl looks like

The demo site has a home page, `/docs`, a `robots.txt` that disallows `/secret`,
a 404, a text file, and a link to `https://example.com/outside`. The demo sets
`--depth 1` and `--min-interval 0`. The demo server listens on a random local port, so the
port below (`43127`) is only an example and the timing will differ on your machine.

```text
completed http://127.0.0.1:43127/ 104ms

crawl
  reserved  5
  fetched   4
  ok        2
  skipped   3
  failed    1
  queued    0

skipped
  non-html      1
  other-origin  1
  robots        1

failed
  http-status  1

robots
  http://127.0.0.1:43127  parsed 200
```

`node backend/tests/fixtures/demo.js --details` adds one row per URL, in creation order:

```text
pages
  STATE     STATUS  DEPTH  URL                           REASON
  ok        200     0      http://127.0.0.1:43127/           -
  ok        200     1      http://127.0.0.1:43127/docs       -
  failed    404     1      http://127.0.0.1:43127/missing    http-status
  skipped   -       1      http://127.0.0.1:43127/notes.txt  non-html
  skipped   -       1      http://127.0.0.1:43127/secret     robots
  skipped   -       1      https://example.com/outside   other-origin
```

`/secret` and the outside link were never requested. A failed page is a record,
not a crash: the crawl finishes and exits `0`.

## Crawl a real site

```bash
node backend/src/main.js https://example.com/ --depth 1 --max-pages 20
npm start -- https://example.com/ --format json --output result.json
```

| Flag | Default | Meaning |
|---|---|---|
| `--depth` | `2` | Inclusive; `0` fetches only the start URL |
| `--max-pages` | `50` | URLs reserved for fetch, including the start URL |
| `--concurrency` | `5` | Worker loops, and the cap on in-flight work |
| `--per-origin` / `--min-interval` | `2` / `200` ms | Politeness per origin |
| `--format` | `console` | `console`, `json`, or `csv` |

`--help` lists every flag and its default. `--details` adds the page table, `--trace`
prints events to stderr. With `json` or `csv`, stdout carries only that format.
Exit codes: `0` finished · `2` bad flag or URL · `1` fatal error · `130` second Ctrl+C.

## Sample JSON (excerpt)

`node backend/tests/fixtures/demo.js --format json` prints the full `CrawlResult`.
One page record, trimmed:

```json
{
  "schemaVersion": 1,
  "stopReason": "completed",
  "pages": [
    {
      "canonicalUrl": "http://127.0.0.1:43127/secret",
      "discoveredFrom": "http://127.0.0.1:43127/",
      "depth": 1,
      "state": "skipped",
      "skipReason": "robots",
      "attempts": 0
    }
  ],
  "counts": { "reserved": 5, "queued": 0, "fetched": 4, "ok": 2, "skipped": 3, "failed": 1 }
}
```

## Design highlights

- **One queue, fixed workers.** No recursion, no module-level state; `concurrency` caps in-flight work.
- **Reserve before fetch.** The `seen` check and the insert are one synchronous step; `maxPages` counts reservations.
- **Commit in dequeue order.** Links are reserved in the order pages were taken, not the order they finished, so the same responses give the same `pages` for any `concurrency`.
- **Every redirect hop is checked** for scope, loops, duplicates, trap guards, and robots before it is requested.
- **Politeness is a second limit.** Per-origin FIFO leases and a gap between request starts; a larger `Crawl-delay` replaces it, capped at 10 seconds.
- **An unreadable robots.txt closes the origin.** `429`, 5xx, or a network failure skips its pages as `robots-unavailable`.
- **Failures are data.** Classified errors become records; retries back off; only unexpected exceptions stop the crawl.
- **Traps and copies don't eat the budget.** Long URLs, deep paths, repeated segments, and identical HTML are skipped.

The full contract is in [docs/PLAN.md](docs/PLAN.md); component boundaries are in [docs/Architecture.md](docs/Architecture.md).

## Architecture

A crawl is one call to `crawl()` in `backend/src/crawler/crawl.js`. It wires the components below together.
None of them keeps module-level state.

```mermaid
flowchart LR
    CLI["CLI<br/>cli/parse-args.js · cli/cli-config.js · cli/run.js"] --> CFG["Config validation<br/>crawler/crawl-config.js"]
    CFG --> CRAWL["Orchestrator + worker loops<br/>crawler/crawl.js"]
    CRAWL <--> FR["Frontier: queue, seen map, page records,<br/>trap guards, content-hash dedup<br/>crawler/frontier.js"]
    CRAWL --> POL["Politeness gate: per-origin leases + start gap<br/>crawler/politeness.js"]
    POL --> ROB["robots.txt fetch, rules, Crawl-delay<br/>crawler/robots-manager.js"]
    CRAWL --> HTTP["HTTP client: timeouts, size limit,<br/>retries + backoff, manual redirects<br/>crawler/http-client.js"]
    ROB --> HTTP
    CRAWL --> URL["URL policy: canonical keys,<br/>link + rel=canonical extraction (jsdom)<br/>crawler/url-policy.js"]
    CRAWL --> TR["Trace events / logger<br/>crawler/trace.js · crawler/logger.js"]
    CRAWL --> RES["CrawlResult"]
    RES --> REP["Report renderer<br/>report/render.js"]
    REP --> C["report/console.js"]
    REP --> J["report/json.js"]
    REP --> V["report/csv.js"]
```

Flow of one URL: a worker takes the next item from the frontier, gets a per-origin lease from the politeness gate
(which asks the robots manager for the origin's rules and gap), and fetches through the HTTP client. Each redirect
hop is checked before it is followed. HTML bodies are hashed (SHA-256) for duplicate detection, then parsed for
links, which go back into the frontier in dequeue order.

### Key design decisions

Each item below matches the code.

- **Per-origin rate limiting** (`politeness.js`): at most `--per-origin` workers hold an origin at once (default 2),
  and waiting workers are served FIFO. Request starts on one origin are spaced by at least `--min-interval` (default 200 ms).
- **Crawl-delay** (`robots-manager.js`): a robots.txt `Crawl-delay` larger than `--min-interval` replaces it,
  capped at 10 s (`CRAWL_DELAY_CAP_MS = 10000`). If robots.txt is unreadable (429, 5xx, network error), the origin
  is closed and its pages are skipped as `robots-unavailable`.
- **URL trap guards** (`frontier.js`, `trapReason`): skip keys longer than `--max-url-length` (2048), paths deeper
  than `--max-path-depth` (16), and paths repeating one segment more than `--max-segment-repeats` (2).
  Reasons: `url-length`, `path-depth`, `repeated-segment`.
- **Retries with backoff** (`http-client.js`): retries on 429/500/502/503/504 and on timeout/connect/reset errors.
  The default is 2 retries. The wait is `min(5000, 500 ms · 2^(n-1))`; a larger `Retry-After` raises it.
- **Redirect handling** (`crawl.js`, `http-client.js`): `fetch` runs with `redirect: "manual"`. Each hop is checked
  for a hop limit (`redirect-limit`), a missing or bad `Location` or userinfo (`bad-redirect`), leaving the
  origin (`redirect-off-origin`), loops (`redirect-loop`), trap guards and robots.
- **Duplicate content** (`crawl.js` + `frontier.js`): a SHA-256 hash of each HTML body. A later copy is skipped and
  its links are not reserved (turn off with `--no-dedupe-content`).

## Performance

Measured on 2026-10-30 in a shared Linux sandbox VM with Node v20.19.2. That is older than the Node 24 in `.nvmrc`,
so treat these as indicative only. The target was a local synthetic site (`bench-site.js` below) of 500 HTML pages,
where each page links to the next 5. Settings: `--depth 1000 --max-pages 500 --per-origin <c> --min-interval 0`,
JSON output. Time is the crawl duration from the summary line, median of 3 runs. All runs fetched 500/500 pages, all `ok`.

| Workers (`--concurrency`) | Server latency 0 ms | Server latency 50 ms |
|---|---|---|
| 1  | 2.997 s → **~167 pages/s** | 28.05 s → **~18 pages/s** |
| 4  | 2.582 s → **~194 pages/s** | 7.02 s → **~71 pages/s** |
| 16 | 2.611 s → **~191 pages/s** | 5.69 s → **~88 pages/s** |

What the numbers show: with no server latency the crawler is CPU-bound, mostly in jsdom parsing on one Node
thread, so extra workers barely help. With 50 ms latency, concurrency hides I/O wait: 4 workers give ~3.9×.
Going from 4 to 16 workers gains less. That fits the documented trade-off that links are reserved in dequeue
order, so a slow page delays reservation of later links. Real sites with the default politeness
(`--per-origin 2`, `--min-interval 200`) are limited by politeness, not by the crawler.

Reproduce:

```bash
# bench-site.js: 500 pages, each linking to the next 5; LAT = per-response delay in ms
cat > bench-site.js <<'JS'
const http=require("http");const N=+process.env.N||500,LAT=+process.env.LAT||0;
http.createServer((q,r)=>{const u=q.url;if(u==="/robots.txt"){r.writeHead(200,{"Content-Type":"text/plain"});return r.end("User-agent: *\nAllow: /\n");}
const m=u.match(/^\/p\/(\d+)$/);const i=u==="/"?0:m?+m[1]:-1;if(i<0){r.writeHead(404);return r.end();}
let b=`<html><body><h1>Page ${i}</h1>`;for(let k=1;k<=5;k++)if(i+k<N)b+=`<a href="/p/${i+k}">p${i+k}</a>`;b+="</body></html>";
setTimeout(()=>{r.writeHead(200,{"Content-Type":"text/html; charset=utf-8"});r.end(b);},LAT);}).listen(+process.env.PORT||8081);
JS
LAT=50 node bench-site.js &
for c in 1 4 16; do
  node backend/src/main.js http://127.0.0.1:8081/ --depth 1000 --max-pages 500 \
    --concurrency $c --per-origin $c --min-interval 0 --format json > /dev/null
done   # the summary line on stderr shows the crawl time
```

## Known limitations

- No JavaScript rendering; links come from `<a href>` in the HTML.
- No subdomain crawl; scope is the start origin (scheme, host, port).
- No sitemap crawl and no resume; one process, the queue lives in memory.
- UTF-8 decoding only; a `charset` parameter does not select another decoder.
- `rel="nofollow"`, `<meta name="robots">`, and `X-Robots-Tag` are not honored.
- A slow page delays reservation of links from pages that finished after it.
- A retry backoff holds its worker and the origin's lease.

## Docker

```bash
docker build -t webcrawler .
docker run --rm webcrawler                # the fixture demo, as a non-root user
docker run --rm --entrypoint node webcrawler backend/src/main.js https://example.com/ --depth 1 --max-pages 20
```

## Project layout

```
webcrawler/
├── backend/
│   ├── src/
│   │   ├── cli/       # argument parsing, help, exit codes
│   │   ├── crawler/   # frontier, URL policy, HTTP client, politeness, robots
│   │   └── report/    # console, JSON, CSV
│   └── tests/         # Jest suites; fixtures/ holds the local server and demo
├── docs/
│   ├── Architecture.md
│   └── PLAN.md        # roadmap and behavior contract
├── Dockerfile
├── LICENSE
└── package.json       # root commands that delegate to backend/
```

Built with `jsdom` (link extraction) and `robots-parser`; tested with Jest, linted with ESLint, CI in `.github/workflows/ci.yml`.

## Author

**Lazar Nikolic** — [GitHub](https://github.com/Lazzar19) · [LinkedIn](https://www.linkedin.com/in/lazar-nikolic-41aab6344/)