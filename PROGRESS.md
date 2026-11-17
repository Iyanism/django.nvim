# django.nvim — Project Progress & Handoff State

## Active In-Flight
- **Current Work Package:** WP-4A.1 — Template Discovery & Path Completion
- **Immediate Sub-step:** Commit 3 of 3 — Lua template data/context/completion modules, blink dispatch, config, health, watcher, command, specs.
- **Files Being Touched:**
  - `PROGRESS.md`
  - `lua/django/templates/{data,context,completion,init}.lua`
  - `lua/django/completions/blink.lua`
  - `lua/django/config.lua`
  - `lua/django/health.lua`
  - `lua/django/init.lua`
  - `plugin/django.lua`
  - `tests/unit/template_{data,context,completion}_spec.lua`
  - `tests/unit/health_spec.lua`
  - `tests/unit/smoke_spec.lua`
- **Design decisions (confirmed with the user):**
  - Project templates only by default; `templates.include_third_party = true` opts into installed-app templates.
  - Python call sites: `render`, `render_to_string`, `get_template`, `select_template`, `TemplateResponse`/`SimpleTemplateResponse`, `template_name=` / `template=` keywords, and `template_name` / `self.template_name` assignments.
  - File completions only (no synthetic `dir/` entries).
  - README stays untouched in this work package.
  - Items carry an explicit `textEdit` (string content start → cursor) so `/` and `.` in the typed path never collide with blink's keyword range.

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
- [ ] WP-4A.1 — Template Discovery & Path Completion (active)
  - [x] Commit 1: handoff protocol (`PROGRESS.md`, `AGENTS.md`, `.gitignore`)
  - [x] Commit 2: `scripts/get_templates.py` (`schema_version`, sorted `names`), template fixtures, `TEMPLATES[0].DIRS`, pytest contract
  - [ ] Commit 3: Lua template modules, blink dispatch, config, health, watcher, command, specs
- [ ] WP-4A.2 — View ↔ Template Navigation (`gd` / `:DjangoTemplate`)
- [ ] WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence
- [ ] WP-4A.4 — View Route Virtual Annotations

---

## Test Gate Status
- **Lua Unit Suite:** 194 passed, 0 failed, 0 skipped (`nvim --headless --noplugin -u NONE -l tests/run.lua`)
- **Python Contract Suite:** 9 passed (`uv run pytest -q`)

---

## Next Up
- **WP-4A.1, commit 3:** template completion implementation (see Active In-Flight).
- **WP-4A.2:** resolve template strings under the cursor and jump to the file (`gd` / `:DjangoTemplate`).
