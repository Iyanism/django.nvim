# django.nvim — Project Progress & Handoff State

## Active In-Flight
- **WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence** (3 commits)
  - Commit 1 (done): `scan_urls` namespaces/qualified names/params/kind/urlconf in
    `scripts/get_views.py`; new `scripts/get_urls.py` (`DjangoUrls` index); pytest contract.
  - Commit 2 (done): shared detector rules + `lua/django/urls/{data,context,completion,init}.lua`,
    blink dispatch, `urls` config, health item, `:DjangoUrlsRefresh`.
  - Commit 3 (in progress): `urls/navigate.lua`, `gd` URL fallback, `:DjangoUrl`, `<leader>Dju`,
    `<Plug>(django-goto-url)`.
  - Decisions: navigation defaults to the view (`urls.goto_target = "view"`, `"pattern"`
    jumps to the `path()` line); third-party URL names hidden unless
    `urls.include_third_party = true`; the 4A.1/4A.2 scanner is shared, not duplicated.

---

## Completed Phases & Work Packages

### Phase 1: Diagnostics Harness & Management
- [x] `:DjangoDoctor` health check
- [x] Headless Neovim 0.12+ test harness (`tests/run.lua`)
- [x] Interactive `manage.py` runner (`:DjangoMigrate`, `:DjangoCheck`, etc.)

### Phase 2: Treesitter Inference & LSP Presets
- [x] Treesitter-first ORM path inference (`ts_context.lua`)
- [x] Static ORM diagnostics
- [x] Opt-in LSP presets for `ty` and `pogo`

### Phase 3: Pogo-Aware ORM Intelligence & Native Parity
- [x] Diagnostic code alignment & arbitration (`django-orm.*` codes, `auto` deduplication) (WP-A)
- [x] Pogo status & doctor reporting (`pogo.log` parsing) (WP-B)
- [x] Reverse relation query name vs accessor name separation (WP-C.1)
- [x] Runtime lookup derivation from field registry (`field.get_lookups()`) (WP-C.2)
- [x] Custom managers & QuerySets support (WP-C.3 & WP-C.6)
- [x] Model.Meta options and field-list completions (Step 7)

### Phase 4A: Ecosystem Navigation
- [x] WP-4A.1 — Template Discovery & Path Completion
  - [x] Commit 1: handoff protocol (`PROGRESS.md`, `AGENTS.md`, `.gitignore`)
  - [x] Commit 2: `scripts/get_templates.py` (`schema_version`, sorted `names`), template fixtures, `TEMPLATES[0].DIRS`, pytest contract
  - [x] Commit 3: `lua/django/templates/{data,context,completion,init}.lua`, blink dispatch, `templates` config, health item, watcher, `:DjangoTemplatesRefresh`, specs
  - Project templates only by default; `templates.include_third_party = true` opts into installed-app templates.
  - Python call sites: `render`, `render_to_string`, `get_template`, `select_template`, `TemplateResponse`/`SimpleTemplateResponse`, `template_name=` / `template=` keywords, `template_name` / `self.template_name` assignments.
  - Items carry an explicit `textEdit` (string content start → closing quote or cursor), so `/` and `.` never collide with blink's keyword range.
  - Known limitation: multi-line Python calls (template string on its own line) are not detected yet; single-line calls and all template tags are.
- [x] WP-4A.2 — View ↔ Template Navigation (`gd` / `:DjangoTemplate`)
  - [x] Commit 1: `context.string_at()` (whole-buffer Python parse, multi-line calls, template tags) + `templates/navigate.lua` (`normalize` / `resolve` / `resolve_at` / `jump` / `goto_template`, cold-cache refresh)
  - [x] Commit 2: buffer-local `gd` via a `FileType` augroup (skipped when `gd` is already mapped; `html` only under `/templates/`), `templates.goto_definition`, `:DjangoTemplate [name]`, `<Plug>(django-goto-template)`, `<leader>Djt`
  - `gd` falls back to the built-in command when the cursor is not on a template literal; Python buffers keep the LSP `gd`.
  - Multi-line Python calls resolve here even though completion still requires a single line.
- [ ] WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence
  - [x] Commit 1: `scan_urls` namespace/`qualified_name`/`params`/`kind`/`urlconf`, `scripts/get_urls.py` (`schema_version`, sorted `names`, `by_name`, AST `url_file`/`url_line`), picker search text, pytest contract
  - [x] Commit 2: URL completions (shared scanner rules, `urls/{data,context,completion,init}.lua`, blink, config, health, `:DjangoUrlsRefresh`)
  - [ ] Commit 3: URL navigation (`urls/navigate.lua`, `gd` fallback, `:DjangoUrl`, `<leader>Dju`)
- [ ] WP-4A.4 — View Route Virtual Annotations

---

## Test Gate Status
- **Lua Unit Suite:** 306 passed, 0 failed, 0 skipped (`nvim --headless --noplugin -u NONE -l tests/run.lua`)
- **Python Contract Suite:** 11 passed (`uv run pytest -q`)

---

## Next Up
- **WP-4A.3:** URL pattern introspection + `reverse()` / `{% url %}` intelligence (see Active In-Flight).
- Then WP-4A.4 (view route virtual annotations).
