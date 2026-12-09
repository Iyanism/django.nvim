#!/usr/bin/env python3
import inspect
import json
import os
import sys
from pathlib import Path

script_dir = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, script_dir)

from django_utils import (  # pyright: ignore[reportMissingImports]  # noqa: E402
    get_source_location,
    setup_django,
)

HTTP_METHODS = ["get", "post", "put", "patch", "delete", "head", "options"]


def is_in_project(path: str) -> bool:
    """Check whether a path belongs to the project rather than site-packages."""
    parts = set(Path(path).resolve().parts)
    return ".venv" not in parts and "site-packages" not in parts and "dist-packages" not in parts


def get_method_line_numbers(view_class):
    method_lines = {}
    try:
        source_lines, source_start_line = inspect.getsourcelines(view_class)

        for line_idx, line in enumerate(source_lines):
            stripped = line.strip()
            if stripped.startswith("def ") and "(" in stripped:
                method_name = stripped.split("(")[0].replace("def ", "")

                if method_name in HTTP_METHODS:
                    method_lines[method_name] = source_start_line + line_idx

    except Exception:
        pass

    return method_lines


def get_action_line_numbers(view_class):
    action_lines = {}
    try:
        source_lines, source_start_line = inspect.getsourcelines(view_class)

        standard_actions = [
            "list",
            "create",
            "retrieve",
            "update",
            "partial_update",
            "destroy",
        ]

        prev_def_idx = 0

        for line_idx, line in enumerate(source_lines):
            stripped = line.strip()
            if stripped.startswith("def ") and "(" in stripped:
                method_name = stripped.split("(")[0].replace("def ", "")

                is_standard_action = method_name in standard_actions
                has_action_decorator = any(
                    "@action" in source_lines[i] for i in range(prev_def_idx, line_idx)
                )

                if is_standard_action or has_action_decorator:
                    action_lines[method_name] = source_start_line + line_idx

                prev_def_idx = line_idx + 1

    except Exception:
        pass

    return action_lines


def build_qualified_name(namespace, name):
    """Reverse name including its namespace, e.g. ``blog:post_detail``."""
    if not name:
        return ""
    return f"{namespace}:{name}" if namespace else name


def build_endpoint_base(url_pattern, full_pattern, namespace, urlconf, kind):
    """Fields shared by every endpoint of a URL pattern."""
    name = url_pattern.name or ""
    return {
        "pattern": full_pattern,
        "name": name,
        "namespace": namespace,
        "qualified_name": build_qualified_name(namespace, name),
        "params": list(url_pattern.pattern.converters.keys()),
        "kind": kind,
        "urlconf": urlconf or "",
    }


def handle_viewset(base, view_class, callback):
    endpoints = []

    file_path, class_line = get_source_location(view_class)
    if not file_path:
        return endpoints

    actions = getattr(callback, "actions", {})
    action_line_numbers = get_action_line_numbers(view_class)

    for http_method, action_name in actions.items():
        line_number = action_line_numbers.get(action_name, class_line)

        endpoints.append(
            {
                **base,
                "view": f"{view_class.__module__}.{view_class.__name__}",
                "view_name": view_class.__name__,
                "view_display": f"{view_class.__name__}.{action_name}",
                "file": file_path,
                "line": line_number,
                "pos": [line_number, 0],
                "method": http_method,
                "action": action_name,
            }
        )

    return endpoints


def get_apiview_function(view_class):
    """Recover the function behind DRF's ``@api_view`` wrapper.

    ``api_view`` builds a dynamic ``WrappedAPIView`` whose handler closes over
    the original function. The class has no source of its own, so the handler's
    closure is the only way back to the ``def`` that the user wrote.
    """
    for method_name in HTTP_METHODS:
        handler = view_class.__dict__.get(method_name)
        if handler is None:
            continue

        try:
            closure = inspect.getclosurevars(handler)
        except (TypeError, ValueError):
            continue

        func = closure.nonlocals.get("func")
        if func is not None:
            return func

    return None


def handle_api_view_function(base, view_class):
    """Emit one endpoint per allowed method for a DRF ``@api_view`` function."""
    func = get_apiview_function(view_class)
    if func is None:
        return []

    file_path, line_number = get_source_location(func)
    if not file_path:
        return []

    allowed = sorted(
        (method for method in getattr(view_class, "http_method_names", []) if method in HTTP_METHODS),
        key=HTTP_METHODS.index,
    )
    # DRF always appends OPTIONS to the allowed methods; only report it when it
    # is the sole method the decorator declares.
    methods = [method for method in allowed if method != "options"] or allowed or ["get"]

    return [
        {
            **base,
            "view": f"{func.__module__}.{func.__name__}",
            "view_name": func.__name__,
            "view_display": f"{func.__name__}.{method.upper()}",
            "file": file_path,
            "line": line_number,
            "pos": [line_number, 0],
            "method": method,
        }
        for method in methods
    ]


def handle_apiview(base, view_class):
    endpoints = []

    file_path, class_line = get_source_location(view_class)
    if not file_path:
        return handle_api_view_function(base, view_class)

    method_line_numbers = get_method_line_numbers(view_class)

    if method_line_numbers:
        for method_name, line_number in method_line_numbers.items():
            endpoints.append(
                {
                    **base,
                    "view": f"{view_class.__module__}.{view_class.__name__}",
                    "view_name": view_class.__name__,
                    "view_display": f"{view_class.__name__}.{method_name.upper()}",
                    "file": file_path,
                    "line": line_number,
                    "pos": [line_number, 0],
                    "method": method_name,
                }
            )
    else:
        endpoints.append(
            {
                **base,
                "view": f"{view_class.__module__}.{view_class.__name__}",
                "view_name": view_class.__name__,
                "view_display": view_class.__name__,
                "file": file_path,
                "line": class_line,
                "pos": [class_line, 0],
            }
        )

    return endpoints


def handle_django_view(base, view_class):
    """Handle Django's built-in Class-Based Views (View, ListView, DetailView, etc.)"""
    endpoints = []

    file_path, class_line = get_source_location(view_class)
    if not file_path:
        return endpoints

    method_line_numbers = get_method_line_numbers(view_class)

    if method_line_numbers:
        for method_name, line_number in method_line_numbers.items():
            endpoints.append(
                {
                    **base,
                    "view": f"{view_class.__module__}.{view_class.__name__}",
                    "view_name": view_class.__name__,
                    "view_display": f"{view_class.__name__}.{method_name.upper()}",
                    "file": file_path,
                    "line": line_number,
                    "pos": [line_number, 0],
                    "method": method_name,
                }
            )
    else:
        endpoints.append(
            {
                **base,
                "view": f"{view_class.__module__}.{view_class.__name__}",
                "view_name": view_class.__name__,
                "view_display": view_class.__name__,
                "file": file_path,
                "line": class_line,
                "pos": [class_line, 0],
            }
        )

    return endpoints


def handle_function_view(base, callback):
    # A decorator without functools.wraps leaves only its inner wrapper, which
    # has no view of its own. Skip it instead of annotating the helper.
    if "<locals>" in getattr(callback, "__qualname__", ""):
        return []

    file_path, line_number = get_source_location(callback)
    if not file_path:
        return []

    return [
        {
            **base,
            "view": f"{callback.__module__}.{callback.__name__}",
            "view_name": callback.__name__,
            "view_display": callback.__name__,
            "file": file_path,
            "line": line_number,
            "pos": [line_number, 0],
        }
    ]


def extract_api_info(url_pattern, prefix, namespace, urlconf):
    try:
        from rest_framework.viewsets import (  # pyright: ignore[reportMissingImports]
            ViewSetMixin,  # pyright: ignore[reportUnknownVariableType]
        )
    except ImportError:
        ViewSetMixin = None

    callback = url_pattern.callback
    if not callback:
        return []

    full_pattern = prefix + str(url_pattern.pattern)

    if hasattr(callback, "cls"):
        # DRF APIView, ViewSet
        view_class = callback.cls

        if ViewSetMixin and issubclass(view_class, ViewSetMixin):
            base = build_endpoint_base(url_pattern, full_pattern, namespace, urlconf, "viewset")
            return handle_viewset(base, view_class, callback)
        else:
            base = build_endpoint_base(url_pattern, full_pattern, namespace, urlconf, "apiview")
            return handle_apiview(base, view_class)
    elif hasattr(callback, "view_class"):
        # Django built-in CBV (View, ListView, DetailView, etc.)
        view_class = callback.view_class
        base = build_endpoint_base(url_pattern, full_pattern, namespace, urlconf, "class")
        return handle_django_view(base, view_class)
    else:
        unwrapped_callback = inspect.unwrap(callback)
        base = build_endpoint_base(url_pattern, full_pattern, namespace, urlconf, "function")
        return handle_function_view(base, unwrapped_callback)


def scan_urls(url_patterns, prefix="", namespace="", urlconf=""):
    """Walk the URL resolver, tracking namespaces and the owning urlconf module."""
    endpoints = []

    from django.urls.resolvers import (  # pyright: ignore[reportMissingImports, reportUnknownVariableType]
        URLPattern,  # pyright: ignore[reportUnknownVariableType]
        URLResolver,  # pyright: ignore[reportUnknownVariableType]
    )

    for pattern in url_patterns:
        if isinstance(pattern, URLResolver):
            new_prefix = prefix + str(pattern.pattern)
            resolver_namespace = pattern.namespace or pattern.app_name
            new_namespace = ":".join(
                part for part in (namespace, resolver_namespace) if part
            )

            # A resolver included from a list (admin.site.urls) has no module
            # of its own, so it keeps the urlconf of its parent. include()
            # stores the imported module object rather than its dotted name.
            nested_urlconf = pattern.urlconf_name
            if isinstance(nested_urlconf, str):
                new_urlconf = nested_urlconf
            elif hasattr(nested_urlconf, "__name__"):
                new_urlconf = nested_urlconf.__name__
            else:
                new_urlconf = urlconf

            endpoints.extend(
                scan_urls(pattern.url_patterns, new_prefix, new_namespace, new_urlconf)
            )
        elif isinstance(pattern, URLPattern):
            try:
                api_endpoints = extract_api_info(pattern, prefix, namespace, urlconf)
                endpoints.extend(api_endpoints)
            except Exception:
                pass

    return endpoints


def main():
    try:
        setup_django()

        from django.urls import (  # pyright: ignore[reportMissingImports]
            get_resolver,  # pyright: ignore[reportMissingImports, reportUnknownVariableType]
        )

        resolver = get_resolver()
        root_urlconf = resolver.urlconf_name if isinstance(resolver.urlconf_name, str) else ""
        endpoints = scan_urls(resolver.url_patterns, urlconf=root_urlconf)

        # Flag endpoints by origin so the Lua layer can hide installed-app
        # routes (admin, debug toolbar, static file serving) by default.
        for endpoint in endpoints:
            file_path = endpoint.get("file")
            endpoint["in_project"] = bool(file_path) and is_in_project(file_path)

        print(json.dumps(endpoints, indent=2))

    except Exception as e:
        error_data = {"error": str(e), "type": type(e).__name__}
        print(json.dumps(error_data), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
