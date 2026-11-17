#!/usr/bin/env python3
"""Discover configured Django template directories and templates."""

import json
import os
import sys
from pathlib import Path

script_dir = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, script_dir)

from django_utils import setup_django  # noqa: E402


def _is_in_project(path: Path) -> bool:
    """Check whether a path belongs to the project rather than virtualenv/site-packages."""
    parts = set(path.resolve().parts)
    return ".venv" not in parts and "site-packages" not in parts and "dist-packages" not in parts


def get_template_data() -> dict:
    """Collect template search directories and all discoverable templates."""
    from django.apps import apps
    from django.template import engines

    dirs = []
    seen_dirs = set()

    for engine in engines.all():
        for d in getattr(engine.engine, "dirs", []):
            p = Path(d).resolve()
            if p.is_dir() and str(p) not in seen_dirs:
                seen_dirs.add(str(p))
                dirs.append({
                    "path": str(p),
                    "app": None,
                    "source": "filesystem",
                    "in_project": _is_in_project(p),
                })

        if getattr(engine.engine, "app_dirs", False):
            for app in apps.get_app_configs():
                td = (Path(app.path) / "templates").resolve()
                if td.is_dir() and str(td) not in seen_dirs:
                    seen_dirs.add(str(td))
                    dirs.append({
                        "path": str(td),
                        "app": app.label,
                        "source": "app",
                        "in_project": _is_in_project(td),
                    })

    templates = []
    by_name = {}

    # Dirs are emitted DIRS-first and then in `apps.get_app_configs()` order,
    # so first-wins here mirrors Django's own loader precedence.
    for entry in dirs:
        root = Path(entry["path"])
        for f in sorted(root.rglob("*")):
            if not f.is_file() or f.name.startswith("."):
                continue

            rel = f.relative_to(root).as_posix()
            item = {
                "name": rel,
                "file": str(f.resolve()),
                "app": entry["app"],
                "source": entry["source"],
                "in_project": entry["in_project"],
            }
            templates.append(item)
            if rel not in by_name:
                by_name[rel] = item

    return {
        "schema_version": 1,
        "templates": templates,
        "by_name": by_name,
        "names": sorted(by_name),
        "dirs": dirs,
    }


def main():
    try:
        setup_django()
        result = get_template_data()
        print(json.dumps(result, indent=2))
    except Exception as e:
        import traceback

        error_result = {
            "error": str(e),
            "type": type(e).__name__,
            "traceback": traceback.format_exc(),
        }
        print(json.dumps(error_result), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
