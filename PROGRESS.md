# django.nvim — Project Progress & Handoff State

## Active In-Flight
- **Current Work Package:** WP-4A.2 — View ↔ Template Navigation (`gd` / `:DjangoTemplate`)
- **Immediate Sub-step:** Commit 2 of 2 — wire navigation into `gd`, `<leader>Djt` and `:DjangoTemplate`.
- **Files Being Touched:**
  - `PROGRESS.md`
  - `lua/django/templates/init.lua`
  - `lua/django/config.lua`
  - `plugin/django.lua`
  - `tests/unit/template_mappings_spec.lua`
  - `tests/unit/smoke_spec.lua`
- **Confirmed decisions:**
  - `gd` only in template buffers (`htmldjango` / `django` / `djangohtml`, plus `html` under `/templates/`) and only when `gd` is unmapped; Python keeps the LSP `gd` and uses `<leader>Djt` / `:DjangoTemplate`.
  - Navigation parses the whole buffer, so multi-line Python calls resolve (completion keeps its single-line limitation).
  - Jump opens the template in the current window via `:edit`.
  - `:DjangoTemplate [name]` accepts an optional template name.
- **Commit 1 (done):** `context.string_at()` + `templates/navigate.lua` + `template_context` / `template_navigate` specs.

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
- [ ] WP-4A.2 — View ↔ Template Navigation (`gd` / `:DjangoTemplate`)
  - [x] Commit 1: `context.string_at()` (whole-buffer Python parse, multi-line calls, template tags) + `templates/navigate.lua` (`normalize` / `resolve` / `resolve_at` / `jump` / `goto_template`, cold-cache refresh)
  - [ ] Commit 2: `FileType` buffer mapping, `templates.goto_definition`, `:DjangoTemplate`, `<Plug>`/`<leader>Djt`, specs
- [ ] WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence
- [ ] WP-4A.4 — View Route Virtual Annotations

---

## Test Gate Status
- **Lua Unit Suite:** 255 passed, 0 failed, 0 skipped (`nvim --headless --noplugin -u NONE -l tests/run.lua`)
- **Python Contract Suite:** 9 passed (`uv run pytest -q`)

---

## Next Up
- **WP-4A.2:** template string → file navigation (see Active In-Flight).
- Then WP-4A.3 (URL introspection) and WP-4A.4 (route annotations).
