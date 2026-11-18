#!/usr/bin/env python3
"""Index Django URL names (reverse names) and their view targets."""

import ast
import importlib
import json
import os
import sys
from pathlib import Path

script_dir = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, script_dir)

from django_utils import setup_django  # noqa: E402
from get_views import scan_urls  # noqa: E402

SCHEMA_VERSION = 1

HTTP_METHOD_ORDER = ["get", "post", "put", "patch", "delete", "head", "options"]

URL_CALLS = {"path", "re_path", "url"}


def is_in_project(path: str) -> bool:
    """Check whether a path belongs to the project rather than site-packages."""
    parts = set(Path(path).resolve().parts)
    return ".venv" not in parts and "site-packages" not in parts and "dist-packages" not in parts


def module_file(module_name: str) -> str | None:
    """Resolve a dotted urlconf module to its source file."""
    if not module_name:
        return None

    try:
        module = importlib.import_module(module_name)
    except Exception:
        return None

    file_path = getattr(module, "__file__", None)
    return str(Path(file_path).resolve()) if file_path else None


def declaration_lines(file_path: str, cache: dict[str, dict[str, int]]) -> dict[str, int]:
    """Map static ``path(..., name="...")`` names to their line in a urlconf."""
    if file_path in cache:
        return cache[file_path]

    lines: dict[str, int] = {}

    try:
        source = Path(file_path).read_text(encoding="utf-8")
        tree = ast.parse(source, file_path)

        for node in ast.walk(tree):
            if not isinstance(node, ast.Call):
                continue

            function = node.func
            function_name = (
                function.id
                if isinstance(function, ast.Name)
                else getattr(function, "attr", None)
            )
            if function_name not in URL_CALLS:
                continue

            for keyword in node.keywords:
                value = keyword.value
                if (
                    keyword.arg == "name"
                    and isinstance(value, ast.Constant)
                    and isinstance(value.value, str)
                ):
                    lines.setdefault(value.value, node.lineno)
    except (OSError, SyntaxError):
        pass

    cache[file_path] = lines
    return lines


def sort_methods(methods: list[str]) -> list[str]:
    return sorted(
        methods,
        key=lambda method: (
            HTTP_METHOD_ORDER.index(method) if method in HTTP_METHOD_ORDER else len(HTTP_METHOD_ORDER)
        ),
    )


def build_url_index(endpoints: list[dict]) -> dict:
    groups: dict[str, dict] = {}

    for endpoint in endpoints:
        qualified = endpoint.get("qualified_name") or ""
        if not qualified:
            continue

        group = groups.get(qualified)
        if group is None:
            group = {
                "name": qualified,
                "short_name": endpoint.get("name", ""),
                "namespace": endpoint.get("namespace", ""),
                "pattern": endpoint.get("pattern", ""),
                "params": endpoint.get("params", []),
                "view": endpoint.get("view", ""),
                "file": endpoint.get("file"),
                "line": endpoint.get("line"),
                "pos": endpoint.get("pos"),
                "kind": endpoint.get("kind", "function"),
                "urlconf": endpoint.get("urlconf", ""),
                "methods": [],
            }
            groups[qualified] = group

        method = endpoint.get("method")
        if method and method not in group["methods"]:
            group["methods"].append(method)

    cache: dict[str, dict[str, int]] = {}

    for url in groups.values():
        file_path = url.get("file")
        url["in_project"] = bool(file_path) and is_in_project(file_path)
        url["methods"] = sort_methods(url["methods"])

        urlconf_file = module_file(url.get("urlconf", ""))
        if urlconf_file:
            line = declaration_lines(urlconf_file, cache).get(url["short_name"])
            if line:
                url["url_file"] = urlconf_file
                url["url_line"] = line

    urls = sorted(groups.values(), key=lambda url: url["name"])

    return {
        "schema_version": SCHEMA_VERSION,
        "urls": urls,
        "by_name": {url["name"]: url for url in urls},
        "names": [url["name"] for url in urls],
        "namespaces": sorted({url["namespace"] for url in urls if url["namespace"]}),
    }


def main():
    try:
        setup_django()

        from django.urls import (  # pyright: ignore[reportMissingImports]
            get_resolver,  # pyright: ignore[reportMissingImports, reportUnknownVariableType]
        )

        resolver = get_resolver()
        root_urlconf = resolver.urlconf_name if isinstance(resolver.urlconf_name, str) else ""
        endpoints = scan_urls(resolver.url_patterns, urlconf=root_urlconf)

        print(json.dumps(build_url_index(endpoints), indent=2))

    except Exception as e:
        error_data = {"error": str(e), "type": type(e).__name__}
        print(json.dumps(error_data), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
