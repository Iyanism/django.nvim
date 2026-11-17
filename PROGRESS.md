# django.nvim — Project Progress & Handoff State

## Active In-Flight
- None. WP-4A.1 is complete and committed.
- **Next target:** WP-4A.2 — View ↔ Template Navigation (`gd` / `:DjangoTemplate`)
  - Reuse `lua/django/templates/context.lua` to find the template string under the cursor (Python call sites and `{% extends %}` / `{% include %}`).
  - Resolve the name to `TemplateData.by_name[name].file` and jump to it.
  - Add a buffer-local `gd` mapping (or definition handler) plus `:DjangoTemplate`.
  - Cover both the cached path (`TemplateData.peek`) and a refresh on miss.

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
- [ ] WP-4A.3 — URL Pattern Introspection & `reverse()` / `{% url %}` Intelligence
- [ ] WP-4A.4 — View Route Virtual Annotations

---

## Test Gate Status
- **Lua Unit Suite:** 232 passed, 0 failed, 0 skipped (`nvim --headless --noplugin -u NONE -l tests/run.lua`)
- **Python Contract Suite:** 9 passed (`uv run pytest -q`)

---

## Next Up
- **WP-4A.2:** template string → file navigation (see Active In-Flight).
- Then WP-4A.3 (URL introspection) and WP-4A.4 (route annotations).
