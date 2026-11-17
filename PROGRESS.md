# django.nvim — Project Progress & Handoff State

## Active In-Flight
- **Current Work Package:** WP-4A.1 — Template Discovery & Path Completion
- **Immediate Sub-step:** Commit 1 of 3 — adopt the handoff protocol (`PROGRESS.md`, `.gitignore`, `AGENTS.md`), then commit 2 (template introspection script + fixtures + pytest contract).
- **Files Being Touched:**
  - `PROGRESS.md`
  - `.gitignore`
  - `AGENTS.md`
- **Remaining for WP-4A.1:**
  - `scripts/get_templates.py`: add `schema_version` and a sorted `names` array
  - `tests/python/test_scripts.py`: contract test for `get_templates.py`
  - `lua/django/templates/{data,context,completion,init}.lua`
  - `lua/django/completions/blink.lua`: template dispatch, template filetypes, `/` trigger
  - `lua/django/config.lua`: `templates` section (`include_third_party = false` by default)
  - `lua/django/health.lua`: `cache:DjangoTemplates` + `templates` item
  - `lua/django/init.lua`, `plugin/django.lua`: `:DjangoTemplatesRefresh`
  - `tests/unit/template_{data,context,completion}_spec.lua`, `health_spec.lua`, `smoke_spec.lua`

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
- [ ] WP-4A.2 — View ↔ Template Navigation (`gd` / `:DjangoTemplate`)
- [ ] WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence
- [ ] WP-4A.4 — View Route Virtual Annotations

---

## Test Gate Status
- **Lua Unit Suite:** 194 passed, 0 failed, 0 skipped (`nvim --headless --noplugin -u NONE -l tests/run.lua`)
- **Python Contract Suite:** 8 passed (`uv run pytest -q`)

---

## Next Up
- **WP-4A.1, commit 2:** template introspection script (`schema_version`, `names`) + fixtures + pytest contract.
- **WP-4A.1, commit 3:** Lua template data/context/completion modules, blink dispatch, config, health, watcher, command, specs.
