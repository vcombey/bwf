---
name: bwf-guide-writing
description: Write and edit BWF developer guide chapters in the clear, scannable, feature-by-feature style of the IHP Guide — zero AI slop, full technical accuracy, strict EN/FR parity.
---

# BWF Guide Writing Style & Architecture

Use this skill whenever adding, rewriting, or editing chapters in `guide/`.

## 1. Guide Architecture (IHP Learning Path)

The BWF Guide follows the exact 6-stage Learning Path of the IHP Guide:

1. **Getting Started** (`getting-started`)
   - `installation` — Installing BWF
   - `journal` — Your First Project *(the single step-by-step tutorial building the Journal app)*
   - `architecture` — Architecture
2. **Core Concepts** (`core-concepts`)
   - `migrations` — Database & Migrations
   - `routage` — Routing
   - `controleurs` — Controller & Actions
   - `vues-html` — Views & inline HTML
   - `formulaires` — Forms
   - `validation` — Validation
3. **Common Features** (`common-features`)
   - `authentification` — Authentication
   - `autorisation` — Authorization
   - `json` — JSON API & MCP
   - `sessions` — Session
4. **Frontend** (`frontend`)
   - `auto-refresh` — Auto Refresh
   - `htmx` — htmx
   - `assets` — Static Assets & Tailwind CSS
5. **Going Further** (`going-further`)
   - `sql-type` — Typed SQL
   - `relations-sql` — Relationships
   - `transactions-sql` — Transactions
   - `pagination` — Pagination
   - `traductions` — Internationalization
   - `tests` — Testing
6. **Production** (`production`)
   - `deploiement` — Deployment
   - `depannage` — Troubleshooting

**Rule (Diátaxis separation):**
- Only `journal` (*Your First Project*) is a step-by-step tutorial.
- Every other chapter is a **standalone, feature-by-feature guide**. Never tell the reader to open `examples/canonical/...` instead of showing the code inline. Examples must be self-contained and understandable without leaving the page.

## 2. Chapter Anatomy

Every feature chapter follows this rhythm:

1. **Intro (`intro` field)**: 1–2 direct sentences stating what the feature does and the concrete problem it solves. This also appears on the Guide Home page under the chapter title.
2. **Introduction & Design (`introduction`)**: Explain the philosophy behind how BWF designed this feature and the real engineering trade-offs (what happens at compile time vs runtime, why BWF chose this boundary). Be concrete and honest about limits — no marketing fluff.
3. **Minimal Working Example**: Show the smallest complete snippet near the top (usually 5–15 lines).
4. **Focused Feature Sections (`h2` + optional `h3`)**: One section per concrete task, concept, or API surface. Code first, followed by 2–4 lines of direct explanation or a tight bullet list.
5. **Reference Tables**: Use HTML `<table>` whenever enumerating options, HTTP status codes, `x-bwf-*` extensions, type mappings, or access levels.
6. **Troubleshooting (`troubleshooting`)**: End every core feature chapter with 2–4 real failure modes or compiler/runtime errors and their exact fixes.

## 3. Anti-Slop Blacklist (Strictly Forbidden)

Never write any of the following:

- **Storytelling / classroom openings**: *"Imagine a reader clicks Save..."*, *"You have ten articles on screen. Should you show Next?"*, *"Camille opens a private window..."* (save characters for `Your First Project` only).
- **Rhetorical or literary headings**: Never write *"One address in, at most one account out"* or *"What if the label contains angle brackets?"*. Write literal, searchable headings: *"Parameterized queries"*, *"HTML escaping"*, *"Cardinality"*, *"Static paths vs captures"*.
- **Meta-philosophical filler openers**: Never start every section with an abstract aphorism (*"A query's result is part of the application's type contract."*). State the concrete rule or show the code directly.
- **Forced boilerplate framework comparisons**: Do not put a mandatory *"Django does X, BWF does Y"* section at the top of every chapter. Mention another framework only when it genuinely illuminates a non-obvious design trade-off in 1 sentence.
- **Empty transition sentences**: Cut *"This distinction tells you..."*, *"In the rest of this journey..."*, *"You have just moved from author to reader..."*.
- **Walls of text**: Never write more than 3–4 lines of prose in a row without breaking into a code block, a bullet list, or a table.
- **Unverified syntax**: Always verify every Bend signature, module import, OpenAPI extension, and CLI command against `src/Bwf/`, `libs/`, and `examples/canonical/` before writing it.

## 4. EN / FR Parity & Technical Constraints

- Every chapter has both an English (`en`) and a French (`fr`) definition with **identical slugs and identical section IDs** (`id` attributes), because `static/guide.mjs` preserves `#section-id` when switching language.
- Use `Html.Trusted{"..."}` for chapter section bodies so Bend typechecking stays fast and code examples do not require inline HTML brace escaping.
- Escape `<`, `>`, and `&` as `&lt;`, `&gt;`, `&amp;` inside `<pre><code>` blocks.
- Use `data-language="bend"`, `"yaml"`, `"sql"`, `"typedsql"`, `"shell"`, `"json"`, `"css"`, `"html"` on `<code>` tags so `static/guide-syntax.mjs` highlights them.
- Always run `scripts/bwf check --entry guide/Main.bend` after editing chapters to verify Bend syntax and types.

## 5. Golden Example (Section Style)

```html
<p>In BWF, every HTTP route is declared in <code>openapi.yaml</code>. At build time, BWF generates the router, parameter decoders, typed URL builders for inline HTML views, and the exact function signature each route file must implement.</p>
<h3>Minimal route declaration</h3>
<pre><code data-language="yaml">paths:
  /healthz:
    get:
      operationId: health
      x-bwf-access: public
      x-bwf-response-type: Health
      responses:
        '200':
          description: Server ready
          content: {text/plain: {schema: {type: string}}}</code></pre>
<ul>
  <li><code>operationId: health</code> generates <code>Api.OnHealth{}</code>, <code>Api.url_health()</code>, and <code>Api.HealthResponse</code>.</li>
  <li><code>x-bwf-access: public</code> passes <code>Controller.Config</code> to the action without requiring a session or database.</li>
</ul>
```
