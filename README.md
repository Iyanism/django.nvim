# django.nvim

Django utilities for Neovim: browse your project's views and models, complete ORM
paths, template names and URL names, jump between views, urlconfs and templates, and
see the routes each view serves — all without leaving the editor.

- **Project-aware**: everything is derived from your real Django project (resolver,
  app registry, settings, templates), not from static guesses.
- **Typed completions**: field, relation, lookup, manager and `Meta` completion driven
  by the Python syntax tree, with an LSP hover fallback.
- **Navigation**: `gd` for templates and URL names, plus `:DjangoTemplate` and
  `:DjangoUrl` for explicit jumps.
- **Inline route hints**: virtual text below every view definition and HTTP handler.
- **Static ORM diagnostics**: invalid field paths, lookups and `select_related`
  targets reported on write.
- **Runs offline**: completion and annotations read a JSON cache; Django is only
  booted by the introspection scripts.

## Contents

- [Requirements](#requirements)
- [Installation](#installation)
- [Features](#features)
- [Configuration](#configuration)
- [Commands](#commands)
- [Keymaps](#keymaps)
- [How It Works](#how-it-works)
- [Troubleshooting](#troubleshooting)

## Highlights

| Area | What you get |
|---|---|
| Views | Searchable view/URL picker, concrete-path filtering, inline route hints |
| Models | Model browser with app labels and field counts |
| ORM completion | Fields, `__` relation traversal, type-aware lookups, manager/queryset methods, `Meta` options and field lists |
| Templates | Path completion in Python and Django tags, `gd` navigation to files |
| URLs | `reverse()` / `redirect()` / `{% url %}` completion, navigation to the view or `path()` line |
| Diagnostics | Static ORM path checks with Pogo-aware arbitration |
| Tooling | `manage.py` runner, interactive shell, `:DjangoDoctor` / `:checkhealth` |

## Requirements

- **Neovim 0.11 or newer** (developed and tested on 0.12).
- **Python 3.10 or newer** for the introspection scripts.
- A Django project with `manage.py` at its root.
- [snacks.nvim](https://github.com/folke/snacks.nvim) for the pickers and the shell.
- [blink.cmp](https://github.com/saghen/blink.cmp) for completions.
- Optional but recommended:
  - **A Python type-checker LSP** — see [LSP presets](#optional-lsp-presets) below.
  - **A Python tree-sitter parser** (`:TSInstall python`). It is the primary ORM
    inference engine; without it, completions fall back to LSP hover.
  - **which-key** for the `<leader>D` group.

The plugin recognises two LSP stacks; either works, and you only need one:

| Stack | Type checker | Stub package | Install |
|---|---|---|---|
| ty | [ty](https://github.com/astral-sh/ty) | `django-types` | `uv tool install ty` + `uv add --dev django-types` |
| Pyrefly | [Pyrefly](https://pyrefly.org) | `django-stubs` | `uv add --dev pyrefly django-stubs` |

`django-types` and `django-stubs` are what teach the type checkers about the Django
ORM, so the plugin can read `QuerySet[Post]` from hover and fall back to type-aware
completion even without a tree-sitter parser.

## Installation

Using [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "mizisu/django.nvim",
  dependencies = {
    { "folke/snacks.nvim" },
    {
      "saghen/blink.cmp",
      optional = true,
      opts = {
        sources = {
          default = { "django" },
          providers = {
            django = {
              name = "Django",
              module = "django.completions.blink",
              async = true,
            },
          },
        },
      },
    },
  },
  config = function()
    require("django").setup()
  end,
}
```

Call `setup()` to initialize watchers, diagnostics, view hints and the LSP presets. It
also accepts overrides, and the defaults need no arguments:

```lua
require("django").setup({
  python = "/path/to/.venv/bin/python",
  annotations = { views = { show_names = true } },
})
```

The plugin resolves the Python interpreter automatically. In order:

1. `python` from `setup()`
2. `uv run python` when a `uv.lock` is found
3. a [venv-selector](https://github.com/linux-chenabene/venv-selector.nvim) selection
4. the activated `VIRTUAL_ENV`
5. the activated `CONDA_PREFIX`
6. `.venv` or `venv` in the project root
7. `vim.g.python3_host_prog`
8. `python3`

Set `python` explicitly when your environment cannot be discovered, especially if a
tool such as Pogo needs a real interpreter path.

## Features

### Django Views Explorer

Browse every URL pattern in the project with its view, method and source location.

- Search by URL pattern, concrete URL path, reverse name, qualified name, view name
  or DRF action. Pasting `/blog/post/1/` surfaces the routes that match that path.
- Supports function views, class-based views, DRF `APIView`s, ViewSets (including
  router actions) and `@api_view` function views.
- Only this project's views are listed by default. Installed-app routes (admin,
  debug toolbar, browser reload, `static()` media serving) are hidden unless
  `views.include_third_party = true`.
- Selecting an entry opens the file at the view or handler line.
- `<C-r>` refreshes the data from inside the picker.

![Views picker](./docs/views.gif)

```vim
:DjangoViews
```

### Django Models Browser

Search every model in the project, with its app label, field count and definition
file. Models are sorted by app label for a quick overview of the project structure.

![Models picker](./docs/models.gif)

```vim
:DjangoModels
```

### Inline View Route Hints

Virtual text shows which routes resolve to a definition:

- **Function views**: the route below the `def`, after decorators and multi-line
  signatures.
- **Class-based views**: the root route below the `class`, and the HTTP method plus
  pattern below each handler.
- **DRF `APIView`s and ViewSets**: one row per HTTP method, including router actions.
- **DRF `@api_view` functions**: one hint row with every declared method.
- **Shared routes**: collapse to `# /blog/ (8 routes)` instead of eight lines.
- **Reverse names**: opt in with `annotations.views.show_names` to append
  `· blog:post_detail`, or `· 8 names` when a view serves several routes.

```python
def post_list(request):
    # /blog/ (8 routes)                      ← virtual hint

class FeaturedPostsView(View):
    # /blog/featured/
    def get(self, request):
        # GET /blog/featured/
    def post(self, request):
        # POST /blog/featured/

@api_view(["GET", "POST"])
def api_post_list(request):
    # GET /blog/api/posts/ · POST /blog/api/posts/
```

Hints are rendered from the cached `DjangoViews` data, so they cost no extra resolver
walk and refresh together with the views cache.

![View URL hints](./docs/view_url.png)

Toggle them for the session:

```vim
:DjangoViewHints          " flip
:DjangoViewHints disable
:DjangoViewHints enable
```

```lua
annotations = {
  views = {
    enabled = true,      -- render route hints
    show_names = false,  -- append reverse URL names
  },
}
```

### Django ORM Autocompletion (Blink.cmp)

Completion is resolved from the syntax tree at the cursor, so partially typed code
works too.

- **Fields**: complete model fields inside QuerySet calls.
- **Relation traversal**: `author__`, `author__profile__`, and reverse relations use
  their query names.
- **Lookups**: type-aware operators such as `title__icontains`, `created_at__gte` or
  `published__isnull`, with SQL/documentation in the item.
- **Manager and QuerySet methods**: `Post.objects.` offers built-in and custom
  manager/queryset methods.
- **`Meta` options**: `class Meta:` completes options such as `ordering`, `indexes`,
  `constraints` and `db_table`, plus field lists for options that take fields.
- **Method-aware arguments**: `filter` and `exclude` accept fields and lookups,
  `create`/`update` accept fields only, `select_related` accepts FK/O2O relations,
  `prefetch_related` accepts every relation, and string-style methods such as
  `order_by("...")`, `values("...")` and `only("...")` complete paths without lookups.
- **Provenance**: every item's detail names its source and category, for example
  `ƒ django · CharField`, `→ django · ForeignKey → User`, `≈ django · CharField`,
  `⚙ django · Manager method`, `◇ django · Meta option (list[str])`,
  `󰈙 django · template · project` and `󰌷 django · url · blog`. Icons and the
  label are configurable, and `completions.provenance.enabled = false` restores
  the plain details.

Supported methods include `filter`, `exclude`, `get`, `get_or_create`,
`update_or_create`, `create`, `update`, `bulk_create`, `values`, `values_list`,
`only`, `defer`, `select_related`, `prefetch_related`, `order_by`, `latest`,
`earliest`, `in_bulk`, `annotate` and `aggregate`.

![ORM completions](./docs/completion.gif)

Completion triggers on `.`, `"`, `'`, `/` and `:`, and the Django source is registered
as `django` for blink.cmp.

### Template Path Completion

Complete template names in Python and in Django template tags.

- Python call sites: `render()`, `render_to_string()`, `get_template()`,
  `select_template()`, `TemplateResponse()`, `SimpleTemplateResponse()`.
- Keywords: `template=`, `template_name=`, `template_name_list=`.
- Assignments: `template_name = "..."` and `self.template_name = "..."`.
- Template tags: `{% extends "..." %}` and `{% include "..." %}`.
- Template filetypes: `html`, `htmldjango`, `django`, `djangohtml`, `jinja`,
  `jinja2`.
- A partial path matches any segment, so `post` finds `blog/post_list.html`.

Only project templates are offered by default. Set
`templates.include_third_party = true` to include installed apps.

### Template Navigation

Jump from a template literal to the file it names.

- `gd` in Django template buffers: tries a template literal first, then a URL name,
  then falls back to the built-in `gd`.
- Python buffers keep their LSP `gd`; use `<leader>Dt` or `:DjangoTemplate`.
- `:DjangoTemplate name` opens a template by name from anywhere.
- A cold cache schedules a fetch and jumps when the result arrives.

```vim
:DjangoTemplate
:DjangoTemplate blog/post_detail.html
```

The buffer-local `gd` is only installed when `gd` is free, and `html` buffers only
qualify when they live under a `/templates/` directory. Disable it with
`templates.goto_definition = false`.

### URL Name Completion

Complete reverse names in Python and templates.

- Python: `reverse()`, `reverse_lazy()`, `redirect()`, and `viewname=`.
- Templates: `{% url "..." %}`.
- Namespaced names complete as `blog:post_detail`, and a bare prefix such as `post`
  matches the short name or its `-`/`_` segments.
- Items include the pattern, view, file location, path parameters, HTTP methods and
  ready-to-paste `{% url %}` / `reverse()` examples.

Third-party names (admin, auth, DRF) are hidden by default. Set
`urls.include_third_party = true` to offer them; navigation resolves them either way.

### URL Navigation

Jump from a URL name to the code that serves it.

- `gd` in Django template buffers falls back to URL navigation when the cursor is not
  on a template literal.
- `:DjangoUrl` opens the view under the cursor.
- Inside a `urls.py`, `:DjangoUrl` (or `<leader>Du`) on a `path()`/`re_path()`
  declaration jumps to the view it wires; on a view definition in `views.py` it
  jumps back to the declaration. It also warns instead of doing nothing when the
  cursor is not on any of those.
- `:DjangoUrl blog:post_detail` opens a named URL from anywhere.
- By default the target is the view; `urls.goto_target = "pattern"` jumps to the
  `path()` declaration in the urlconf instead, falling back to the view for router
  names that have no static declaration.

```vim
:DjangoUrl
:DjangoUrl blog:post_detail
```

### Static ORM Diagnostics

Invalid ORM paths are reported on write, using the same resolver as completion.

- Unknown path segments, traversal through non-relations, invalid lookups/transforms,
  invalid projection paths and invalid `select_related` targets.
- Codes use the `django-orm.*` vocabulary shared with Pogo:
  - `django-orm.unknown-path-segment`
  - `django-orm.nonrelation-traversal`
  - `django-orm.invalid-lookup-or-transform`
  - `django-orm.invalid-projection-path`
  - `django-orm.invalid-select-related-target`
- Checks run on `BufWritePost` after a configurable debounce; `:DjangoDiagnostics`
  checks the current buffer immediately.

When Pogo is attached, `diagnostics.pogo` controls arbitration:

| Value | Behavior |
|---|---|
| `"auto"` (default) | Our checks always run; duplicate Pogo diagnostics are suppressed |
| `"prefer"` | Pogo owns ORM diagnostics whenever it is attached |
| `"ignore"` | Always publish our own diagnostics |

### Django Shell

Open the Django shell in a Snacks terminal.

- `<leader>Ds` toggles the shell in normal mode.
- `<leader>Ds` sends the visual selection in visual mode.
- `:DjangoShell` / `:DjangoShellClose` work from the command line.
- `shell.command` can be `shell`, `shell_plus`, `shell_plus --ipython`, etc.
- `shell.env` injects environment variables such as `DJANGO_SETTINGS_MODULE`.

```lua
shell = {
  command = "shell_plus",
  position = "right", -- "bottom", "top", "left", "right", "float"
  env = { DJANGO_SETTINGS_MODULE = "myproject.settings" },
}
```

### manage.py Runner

The common commands run in a Snacks terminal with the resolved interpreter:

```vim
:DjangoMigrate
:DjangoMakeMigrations
:DjangoCheck
:DjangoTest
:DjangoRunserver
:DjangoShowmigrations
:DjangoManage <any manage.py arguments>
```

`DjangoManage` is the escape hatch for everything else:

```vim
:DjangoManage collectstatic --noinput
```

### Health & Doctor

`:DjangoDoctor` probes the environment and opens a scratch report.
`:checkhealth django` reports the same items through Neovim's health system.

#### Statusline

`require("django.status").statusline()` renders a compact cache state such as
`dj: ready` or `dj: refreshing…`. It is cheap: state is fed by the fetcher and only
re-read from disk on cache events, never on every redraw.

```lua
require("lualine").setup({
  sections = {
    lualine_x = { function() return require("django.status").statusline() end },
  },
})
```

The tracker distinguishes `ready`, `refreshing…`, `stale`, `error`, `empty` (no
cache built yet) and `—` (outside a Django project). An index becomes `stale`
when a watched source file is newer than its cache, or when the cache is older
than `status.stale_after`.

`:DjangoStatus` opens the same information as a scratch report: the state line,
environment rows (root, interpreter, settings, last-known Django version),
per-index counts and ages with stale/error annotations, and readiness rows.
It reuses `:DjangoDoctor`'s synchronous checks, so the two views never disagree.
Run `:DjangoDoctor` to refresh the version and tool probes.

`:DjangoWhy [method]` explains the completion context at the cursor in a scratch
report: schema/parser/LSP prerequisites, the resolver trace (tree-sitter, then
the hover fallback when it is consulted), the resolved kind/model/method/prefix,
and the number of items the real completion builder produces. Pass a method to
count items for a different QuerySet method than the one under the cursor. The
report also shows template/URL detection at the cursor and the diagnostics
policy. It reuses the same resolver the completion source uses, so what it
reports is what completion saw.

The report covers:

- project root, interpreter, executable and settings module
- Django, `django-types` and `django-stubs` versions (the stub packages are optional,
  so a missing one is reported as information)
- `ty`, Pyrefly and Pogo availability, Pogo schema readiness and Pogo diagnostic
  ownership
- the diagnostics policy, attached Python LSPs and the Python tree-sitter parser
- cache state for `DjangoViews`, `DjangoModels`, `completions_v2`,
  `DjangoTemplates` and `DjangoUrls`
- template and URL index sizes, view-hint state and overall completion readiness

Each warning includes a hint such as the command to run or the package to install.

### Optional LSP Presets

The plugin's own completion and diagnostics work without a language server. Three
opt-in presets are available:

```lua
lsp = {
  ty = { enabled = false },      -- ty (https://github.com/astral-sh/ty)
  pyrefly = { enabled = false }, -- Pyrefly (https://pyrefly.org)
  pogo = { enabled = false },    -- Pogo (Django ORM aware server)
},
```

When enabled, the server is registered with `vim.lsp.config` and started for Python
buffers. Missing executables produce a notification with an install hint instead of
an error. Pogo's schema and diagnostics status also appear in `:DjangoDoctor`.

- **ty** runs `ty server`. Pair it with `uv add --dev django-types`.
- **Pyrefly** runs `pyrefly lsp`. Pair it with `uv add --dev django-stubs`
  (Pyrefly 0.42.0 or newer). The preset prefers a `pyrefly` installed in the same
  virtualenv as the resolved interpreter, so `uv add --dev pyrefly` works without
  putting it on `PATH`, and passes the interpreter through
  `init_options.pythonPath`. Pyrefly reads `pyrefly.toml` / `[tool.pyrefly]` from
  your project, so the plugin does not generate a config file.
- **Pogo** runs `pogo` with a log file in the cache directory so the doctor can
  report its schema readiness.

### Refresh & Caching

Data is cached under `stdpath("cache")/django.nvim` and shared by pickers,
completion, navigation and annotations.

- Views and models refresh when their picker opens (`on_picker_open`).
- File watchers refresh views, models, completions, templates and URLs when the
  relevant files are saved.
- `:DjangoRefreshAll` refreshes every cache.
- `:DjangoClearAllCache` deletes the cache directory.
- After the first successful completion index build, the plugin announces the
  index sizes once per project (`notify.on_first_index`). Indexes that do not
  exist yet are omitted, and headless sessions stay quiet.
- Concurrent refreshes of one index are coalesced: callers that arrive while a
  fetch is running receive its result instead of an empty cache. Right after
  `:DjangoClearAllCache`, `:DjangoViews` therefore waits for the in-flight
  build (started by view hints or watchers) instead of doing nothing.
- Individual refreshes: `:DjangoViewsRefresh`, `:DjangoModelsRefresh`,
  `:DjangoCompletionsRefresh`, `:DjangoTemplatesRefresh`, `:DjangoUrlsRefresh`.

## Configuration

Configuration is deep-merged with the defaults, so you only need to set what you
change. The full default table:

```lua
require("django").setup({
  -- Explicit interpreter. String or argv table.
  -- Example: "/path/.venv/bin/python" or { "uv", "run", "python" }
  python = nil,

  views = {
    include_third_party = false, -- also list installed-app routes (admin, …)
    auto_refresh = {
      on_picker_open = true,
      file_watch_patterns = {
        "**/urls.py",
        "**/views.py",
        "**/view.py",
        "**/*views.py",
        "**/*view.py",
        "**/*viewset.py",
        "**/*view_set.py",
        "**/*api.py",
      },
    },
  },

  models = {
    auto_refresh = {
      on_picker_open = true,
      file_watch_patterns = { "**/models.py", "**/models/*.py" },
    },
  },

  completions = {
    auto_refresh = {
      file_watch_patterns = { "**/models.py", "**/models/*.py" },
    },
    provenance = {
      enabled = true,       -- prefix completion details with their source
      label = "django",     -- provenance label before the category
      icons = {
        field = "ƒ",
        relation = "→",
        lookup = "≈",
        manager = "⚙",
        meta = "◇",
        template = "󰈙",
        url = "󰌷",
      },
    },
  },

  templates = {
    enabled = true,             -- complete template paths
    include_third_party = false, -- include installed apps (site-packages)
    goto_definition = true,      -- map gd in template buffers when free
    auto_refresh = {
      file_watch_patterns = { "**/templates/**", "**/settings.py" },
    },
  },

  urls = {
    enabled = true,             -- complete URL names
    include_third_party = false, -- include admin/auth/DRF names
    goto_definition = true,      -- map gd in template buffers when free
    goto_target = "view",        -- "view" or "pattern"
    auto_refresh = {
      file_watch_patterns = { "**/urls.py" },
    },
  },

  annotations = {
    views = {
      enabled = true,     -- show route hints below view definitions
      show_names = false, -- append reverse URL names to the hints
    },
  },

  shell = {
    command = "shell",  -- "shell", "shell_plus", "shell_plus --ipython", ...
    position = "right", -- "bottom", "top", "left", "right", "float"
    env = {},           -- { DJANGO_SETTINGS_MODULE = "myproject.settings" }
  },

  manage = {
    position = "right",
    auto_close = false,
  },

  diagnostics = {
    enabled = true,
    debounce_ms = 300,
    -- "auto": our checks run, Pogo duplicates are suppressed
    -- "prefer": Pogo owns ORM diagnostics when attached
    -- "ignore": always publish our own diagnostics
    pogo = "auto",
  },

  lsp = {
    ty = { enabled = false },
    pyrefly = { enabled = false },
    pogo = { enabled = false },
  },

  status = {
    enabled = true,     -- expose require("django.status").statusline()
    stale_after = 300,  -- seconds before an index is considered stale
    detail = false,     -- append the cache age, e.g. "dj: ready (5m)"
  },

  notify = {
    on_first_index = true,        -- announce index sizes after the first build
    level = vim.log.levels.INFO,  -- notification level
  },

  keymaps = {
    enabled = true,       -- install the default <leader>D… maps
    prefix = "<leader>D", -- map prefix (e.g. "<leader>Dj" for the old layout)
  },
})
```

## Commands

| Command | Description |
|---|---|
| `:DjangoViews` | Browse views and URL patterns |
| `:DjangoViewsRefresh` | Refresh the views cache |
| `:DjangoModels` | Browse models |
| `:DjangoModelsRefresh` | Refresh the models cache |
| `:DjangoCompletionsRefresh` | Refresh ORM completion data |
| `:DjangoTemplatesRefresh` | Refresh the template index |
| `:DjangoUrlsRefresh` | Refresh the URL name index |
| `:DjangoViewHints [enable\|disable]` | Toggle inline route hints |
| `:DjangoTemplate [name]` | Open the template under the cursor or by name |
| `:DjangoUrl [name]` | Open the view for the URL under the cursor or by name |
| `:DjangoRefreshAll` | Refresh every cache |
| `:DjangoClearAllCache` | Delete all cached data |
| `:DjangoShell` | Toggle the Django shell |
| `:DjangoShellClose` | Close the Django shell |
| `:DjangoDiagnostics` | Check the ORM paths in the current buffer |
| `:DjangoDoctor` | Probe the environment and open a report |
| `:DjangoStatus` | Open the cache status report |
| `:DjangoWhy [method]` | Explain the completion context at the cursor |
| `:DjangoMigrate` | Run `manage.py migrate` |
| `:DjangoMakeMigrations [args]` | Run `manage.py makemigrations` |
| `:DjangoCheck` | Run `manage.py check` |
| `:DjangoTest [args]` | Run `manage.py test` |
| `:DjangoRunserver [args]` | Run `manage.py runserver` |
| `:DjangoShowmigrations` | Run `manage.py showmigrations` |
| `:DjangoManage <args>` | Run any `manage.py` command |

## Keymaps

| Keymap | Mode | Description |
|---|---|---|
| `<leader>Dv` | n | Browse Django views |
| `<leader>Dm` | n | Browse Django models |
| `<leader>Dr` | n | Refresh all data |
| `<leader>Dc` | n | Clear all cached data |
| `<leader>Ds` | n | Toggle the Django shell |
| `<leader>Ds` | v | Send the selection to the shell |
| `<leader>Dt` | n | Open the template under the cursor |
| `<leader>Du` | n | Go to the URL view (from a name literal, a `path()` in urls.py, or a view definition) |
| `<leader>Dw` | n | Explain the completion context (`:DjangoWhy`) |
| `<leader>Dh` | n | Environment doctor (`:DjangoDoctor`) |
| `<leader>Da` | n | Cache status (`:DjangoStatus`) |
| `<leader>Dx` | n | Check ORM paths in this buffer (`:DjangoDiagnostics`) |
| `<leader>Di` | n | Toggle view route hints |
| `<leader>Dgmi` | n | `manage.py migrate` |
| `<leader>Dgma` | n | `manage.py makemigrations` |
| `<leader>Dgc` | n | `manage.py check` |
| `<leader>Dgt` | n | `manage.py test` |
| `<leader>Dgr` | n | `manage.py runserver` |
| `<leader>Dgs` | n | `manage.py showmigrations` |
| `<C-r>` | picker | Refresh data inside the picker |
| `gd` | template buffers | Template, then URL, then built-in `gd` |

The prefix is configurable: set `keymaps.prefix` in `setup()` (e.g.
`"<leader>Dj"` restores the old layout, or any other lhs), or
`keymaps.enabled = false` to install none of the defaults.

Plug mappings for your own keymaps (all main actions have one, e.g.
`django-views`, `django-models`, `django-why`, `django-doctor`,
`django-migrate`):

| Mapping | Description |
|---|---|
| `<Plug>(django-goto-template)` | Open the template under the cursor |
| `<Plug>(django-goto-url)` | Go to the URL view |

```lua
vim.keymap.set("n", "<leader>gt", "<Plug>(django-goto-template)")
vim.keymap.set("n", "<leader>gu", "<Plug>(django-goto-url)")
```

## How It Works

Five introspection scripts boot Django inside your project and emit JSON:

| Script | Cache | Used by |
|---|---|---|
| `scripts/get_views.py` | `DjangoViews` | Views picker, route hints |
| `scripts/get_models.py` | `DjangoModels` | Models picker |
| `scripts/get_completion_data.py` | `completions_v2` | ORM completion, diagnostics |
| `scripts/get_templates.py` | `DjangoTemplates` | Template completion, navigation |
| `scripts/get_urls.py` | `DjangoUrls` | URL completion, navigation |

The Lua side reads the cache only; a missing cache triggers a background refresh.
Completion and navigation never block on Django. Because the scripts use the real
resolver and app registry, namespaces, custom managers, reverse relations and
runtime lookup tables follow your installed Django version.

## Troubleshooting

**Completions do not appear**

1. Confirm `manage.py` is at the project root and the file is inside the project.
2. Run `:DjangoWhy` at the cursor to see how the resolver interpreted the call,
   then `:DjangoCompletionsRefresh`, then `:checkhealth django`.
3. Install a Python tree-sitter parser (`:TSInstall python`). Without it, the plugin
   needs a Python LSP for the hover fallback.
4. Install the stub package for your type checker: `django-types` with ty, or
   `django-stubs` with Pyrefly.

**Pyrefly is not detected**

The preset looks for `pyrefly` next to the resolved interpreter first, then on
`PATH`. Run `:DjangoDoctor` to see which one it found; install it with
`uv add --dev pyrefly django-stubs` or `uv tool install pyrefly`.

**Route hints are missing**

1. Run `:DjangoViewsRefresh` so the views cache is populated.
2. Check that the definition is detected as a class/function view in
   `:DjangoViews`.
3. Run `:DjangoViewHints enable` in case hints were toggled off.

**An app's views or URL names are missing**

Both indexes are built from Django's live URL resolver, so routes only appear
once the app's `urls.py` is `include()`d from the root urlconf
(`ROOT_URLCONF`). An unwired app has no routes — check the root `urls.py`
before blaming the cache.

**`gd` does nothing in a template**

The mapping is only installed when `gd` is free. Use `<leader>Dt` or
`:DjangoTemplate`; check `templates.goto_definition` and `urls.goto_definition`.

**Template or URL completion is empty**

Run `:DjangoTemplatesRefresh` or `:DjangoUrlsRefresh`. Third-party entries are hidden
unless `templates.include_third_party` / `urls.include_third_party` is enabled.

**Scripts use the wrong interpreter**

Set `python` explicitly in `setup()`, for example
`python = "/path/to/.venv/bin/python"`. `:DjangoDoctor` shows the resolved command.

**Data looks stale**

`:DjangoRefreshAll`, or `:DjangoClearAllCache` followed by a refresh. Caches live in
`stdpath("cache")/django.nvim`.

## License

MIT
