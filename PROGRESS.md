# django.nvim — Project Progress & Handoff State

## Active In-Flight
- Post-Phase-1 fixes from user reports: (1) after-clear `:DjangoViews` race,
  (2) hide third-party routes in the views picker by default,
  (3) `:DjangoUrl` navigation from `urls.py` `path()` declarations (and back
  from view definitions), (4) configurable `<leader>D` keymaps + manage maps.
- One commit per item, Lua + pytest gates after each commit.
- Items 1–4 committed. All post-Phase-1 fixes are done; no next target queued.

### Post-Phase-1 — item 4 delivered (configurable `<leader>D` keymaps)
- New `lua/django/keymaps.lua`: default prefix is now `<leader>D` (which-key
  group at `<leader>D`, manage subgroup at `<leader>Dg`), registered from
  `setup()`; old `<leader>Dj…` layout = `keymaps.prefix = "<leader>Dj"`.
- `keymaps = { enabled = true, prefix = "<leader>D" }`; `enabled = false`
  installs no defaults. New maps: `Dw` why, `Dh` doctor, `Da` status,
  `Dx` diagnostics, `Di` hints toggle, `Dgmi/Dgma/Dgc/Dgt/Dgr/Dgs` manage.
- `<Plug>` mappings for all main actions + manage commands in
  `plugin/django.lua`; defaults no longer register without `setup()`.
- Gates after the commit: Lua 403 passed, pytest 13 passed.

### Post-Phase-1 — item 3 delivered (`:DjangoUrl` from declarations and views)
- `urls/context.lua`: `declaration_at()` finds the enclosing
  `path()`/`re_path()` call (string-aware paren scan, `name=` extraction).
- `urls/navigate.lua`: `resolve_at` falls back literal → declaration → view
  definition; declaration matches by short name + urlconf file (line fallback
  for unnamed routes); view definitions jump back to the declaration.
  Cold-cache refresh re-resolves at the captured cursor position.
- `<Plug>`/command handlers now warn with guidance instead of silently doing
  nothing when no context matches.
- Gates after the commit: Lua 399 passed, pytest 13 passed.

### Post-Phase-1 — item 2 delivered (hide third-party routes in `:DjangoViews`)
- `get_views.py` stamps `in_project` per endpoint; new
  `views.include_third_party = false` filters them out of the picker (cache
  keeps everything, annotations unaffected; unflagged legacy entries shown).
- `status.count("DjangoViews")` respects the flag so `:DjangoStatus` and the
  first-index notification match the picker.
- README documents the flag and that routes require `include()` in the root
  urlconf.
- Gates after the commit: Lua 390 passed, pytest 13 passed.

### Post-Phase-1 — item 1 delivered (fetcher queue + picker cold path)
- `fetcher/state.lua`: per-cache pending-callback queue + `reset()`.
  `refresh_with_callback` queues instead of returning the empty cache while a
  fetch is in flight; the owning fetch flushes queued callbacks with its result.
- Picker cold path always opens after the fetch settles (warns when empty) and
  skips the redundant `on_picker_open` fetch right after a fresh fetch.
- `:DjangoClearAllCache` resets fetcher state and the Model/Template/Url data
  singletons. New `tests/unit/fetcher_spec.lua` + `views_picker_spec.lua`.
- Gates after the commit: Lua 387 passed, pytest 13 passed.

### Phase 1 — F4 `:DjangoWhy` delivered
- `lua/django/why.lua`: `:DjangoWhy [method]` opens prerequisites, resolver
  trace, resolved context, real-builder item count, template/URL detection and
  diagnostics prerequisites in a scratch buffer. Schema checks use
  `ModelData.peek()`; the count calls the real completion builder.
- Trace sinks are optional arguments on `context_parser.parse()` and
  `hover_context.resolve()` (default nil = no behavior change), so `:DjangoWhy`
  reuses the exact completion path instead of duplicating it.
- Gates after the commit: Lua 381 passed, pytest 13 passed.

### Phase 1 — F2 completion provenance delivered
- Every completion `detail` now starts with its provenance, e.g.
  `ƒ django · CharField` (field), `→` (relation), `≈` (lookup), `⚙` (manager),
  `◇` (meta), plus `template` and `url` categories.
- `completions.provenance = { enabled = true, label = "django", icons = {...} }`;
  disabling restores the plain detail strings.
- Blink has no menu label, so the source is folded into `detail`; `kind_hl`
  stays `BlinkCmpKindDjango`.
- Gates after the commit: Lua 375 passed, pytest 13 passed.

### Phase 1 — F3 `:DjangoStatus` report delivered
- `:DjangoStatus` opens a scratch report with the state line, environment rows,
  per-index counts/ages (stale/error annotations) and readiness rows.
- Rows are built from `health.inspect()`, so they agree with `:DjangoDoctor` by
  construction; the tracker only decorates them.
- `health.probe()` now records the probed Django version for the report; before
  the first probe the row renders `— (run :DjangoDoctor)`.
- Gates after the commit: Lua 373 passed, pytest 13 passed.

### Phase 1 — F5 first-index notification delivered
- `lua/django/notify.lua`: listens for `DjangoDataRefreshed`, announces the
  on-disk index sizes once per project root per session after the first
  `completions_v2` build; absent indexes are omitted and headless sessions stay
  quiet.
- `notify = { on_first_index = true, level = vim.log.levels.INFO }`;
  `:DjangoClearAllCache` resets the per-session state.
- Gates after the commit: Lua 370 passed, pytest 13 passed.

### Phase 1 — F1 statusline & state delivered
- `lua/django/status.lua`: root-keyed tracker (`ready`, `refreshing…`, `stale`,
  `error`, `empty`, `idle`), `statusline()`, `state()`, cache-event watermark
  invalidation, on-disk hydration and entry counts.
- Fetcher now reports start/result to the tracker and emits
  `DjangoDataRefreshFailed` alongside a `root`-bearing `DjangoDataRefreshed`.
- `status = { enabled = true, stale_after = 300, detail = false }`;
  `:DjangoClearAllCache` resets the tracker; `tests/unit/status_spec.lua`.
- Gates after the commit: Lua 363 passed, pytest 13 passed.

### WP-4A.4 delivered
- Commit 1: one definition map for classes and functions; decorated definitions resolve
  to their `def`; hints sit below the signature; shared routes collapse to
  `root pattern (N routes)`; `tests/unit/annotations_spec.lua`.
- Commit 2: DRF `@api_view` endpoints recovered from
  `inspect.getclosurevars(handler).nonlocals["func"]` (one row per declared method,
  implicit OPTIONS dropped); decorator-local wrappers are skipped so `stats_bad` no
  longer maps to the helper; method hints sort in canonical HTTP order.
- Commit 3: `annotations.views.{enabled,show_names}`, reverse names in hints
  (`· blog:post_detail`, `· 8 names`), `:DjangoViewHints [enable|disable]`, and the
  `annotations_views` health item.
- `DjangoViews` remains the only data source (`qualified_name` from WP-4A.3), so the
  annotations never trigger a second resolver walk.

### WP-4A.3 delivered
- Commit 1: `scan_urls` tracks resolver namespaces and the owning urlconf module; endpoints
  carry `namespace`, `qualified_name`, `params`, `kind`, `urlconf`; `scripts/get_urls.py`
  emits `schema_version`, sorted `names`, `by_name`, `namespaces`, and static `path()`
  declaration lines (`url_file`/`url_line`).
- Commit 2: shared string/tag scanner parameterized by rules; `lua/django/urls/`
  (`data`, `context`, `completion`, `init`); blink dispatch for `reverse()`,
  `reverse_lazy()`, `redirect()`, `viewname=` and `{% url %}`; `urls` config;
  `cache:DjangoUrls` + `urls` health item; `:DjangoUrlsRefresh`.
- Commit 3: `urls/navigate.lua` (view target by default, `goto_target = "pattern"` for
  `path()` lines with view fallback), `gd` URL fallback in template buffers,
  `:DjangoUrl`, `<leader>Dju`, `<Plug>(django-goto-url)`.
- Third-party URL names are hidden from completion unless `urls.include_third_party = true`;
  navigation still resolves them.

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
- [x] WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence
  - [x] Commit 1: `scan_urls` namespace/`qualified_name`/`params`/`kind`/`urlconf`, `scripts/get_urls.py` (`schema_version`, sorted `names`, `by_name`, AST `url_file`/`url_line`), picker search text, pytest contract
  - [x] Commit 2: URL completions (shared scanner rules, `urls/{data,context,completion,init}.lua`, blink, config, health, `:DjangoUrlsRefresh`)
  - [x] Commit 3: URL navigation (`urls/navigate.lua`, `gd` fallback, `:DjangoUrl`, `<leader>Dju`, `<Plug>(django-goto-url)`)
- [x] WP-4A.4 — View Route Virtual Annotations
  - [x] Commit 1: function-view hints (shared definition map, decorator/def resolution, root pattern + route count, `tests/unit/annotations_spec.lua`)
  - [x] Commit 2: DRF `@api_view` recovery + `<locals>` wrapper filter
  - [x] Commit 3: `annotations.views.{enabled,show_names}`, reverse names, `:DjangoViewHints`, health item
- [x] README overhaul
  - Current feature set (views/models, ORM completion, template + URL completion/navigation, route hints, diagnostics, shell, manage.py, health, LSP presets)
  - Full configuration reference, command and keymap tables, architecture and troubleshooting

---

## Test Gate Status
- **Lua Unit Suite:** 345 passed, 0 failed, 0 skipped (`nvim --headless --noplugin -u NONE -l tests/run.lua`)
- **Python Contract Suite:** 13 passed (`uv run pytest -q`)

---

## Next Up
- No queued work package.
- Candidates: extend completion beyond single-line Python template calls, or add more
  navigation surfaces on top of the URL/template indexes.
