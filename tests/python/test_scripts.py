"""Contract tests for the Django introspection scripts.

These tests run the real scripts against the bundled test project, so they
verify the JSON contract consumed by the Lua plugin.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = REPO_ROOT / "scripts"


def run_script(script_name: str, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    """Run a script with the current interpreter from the repository root."""
    script_path = SCRIPTS_DIR / script_name
    assert script_path.is_file(), f"missing script: {script_path}"

    full_env = os.environ.copy()
    # Let the script resolve the settings module from manage.py
    full_env.pop("DJANGO_SETTINGS_MODULE", None)
    if env:
        full_env.update(env)

    return subprocess.run(
        [sys.executable, str(script_path)],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        env=full_env,
        timeout=180,
    )


def decode_stdout(proc: subprocess.CompletedProcess[str]):
    assert proc.returncode == 0, f"script failed:\n{proc.stderr}"
    return json.loads(proc.stdout)


def test_get_models_returns_models() -> None:
    models = decode_stdout(run_script("get_models.py"))

    assert isinstance(models, list)
    assert models, "expected at least one model"

    for model in models:
        assert {
            "name",
            "app_label",
            "db_table",
            "field_count",
            "file",
            "line",
            "pos",
            "module",
        } <= model.keys()

    keys = {(model["app_label"], model["name"]) for model in models}
    assert ("blog", "Post") in keys
    assert ("blog", "Comment") in keys


def test_get_views_returns_endpoints() -> None:
    endpoints = decode_stdout(run_script("get_views.py"))

    assert isinstance(endpoints, list)
    assert endpoints, "expected at least one endpoint"

    for endpoint in endpoints:
        assert {"pattern", "name", "view", "view_name", "file", "line", "pos", "in_project"} <= endpoint.keys()
        assert isinstance(endpoint["pattern"], str)
        assert isinstance(endpoint["in_project"], bool)

    # Project views are flagged as such; installed-app routes (admin) are not,
    # so the Lua picker can hide them by default.
    by_qualified = {endpoint["qualified_name"]: endpoint for endpoint in endpoints}
    assert by_qualified["blog:post_detail"]["in_project"] is True
    assert by_qualified["admin:index"]["in_project"] is False

    class_based = [endpoint for endpoint in endpoints if "method" in endpoint]
    assert class_based, "expected at least one class-based view endpoint"
    for endpoint in class_based:
        assert endpoint["method"] in {"get", "post", "put", "patch", "delete", "head", "options"}


def test_get_completion_data_shape() -> None:
    data = decode_stdout(run_script("get_completion_data.py"))

    assert isinstance(data, dict)
    assert {"schema_version", "models", "lookups"} <= data.keys()
    assert data["schema_version"] == 2

    models = data["models"]
    assert isinstance(models, dict)
    assert models

    post = models.get("Post")
    assert post is not None, "expected the blog Post model"
    assert post["app_label"] == "blog"
    assert post["module"].endswith("blog.models")
    assert post["pk"] == "id"

    fields = post["fields"]
    assert fields
    assert fields["title"]["type"] == "CharField"
    assert fields["title"]["max_length"] == 200
    assert fields["author"]["type"] == "ForeignKey"
    assert fields["author"]["related_model"] == "User"

    lookups = data["lookups"]
    assert "exact" in lookups["base"]
    assert "isnull" in lookups["base"]
    assert isinstance(lookups["by_type"], dict)
    assert lookups["by_type"], "expected per-field-type lookups"
    assert "CharField" in lookups["by_type"]
    assert "icontains" in lookups["by_type"]["CharField"]

    metadata = lookups["metadata"]
    assert "exact" in metadata
    assert metadata["exact"]["description"]
    assert metadata["exact"]["sql"]


def test_get_completion_data_derives_lookups_from_django() -> None:
    data = decode_stdout(run_script("get_completion_data.py"))
    by_type = data["lookups"]["by_type"]

    # Lookups come from the runtime field registry, so transforms and
    # version specific lookups are included without a hardcoded table.
    assert "year" in by_type["DateTimeField"]
    assert "date" in by_type["DateTimeField"]
    assert "range" in by_type["IntegerField"]

    # Relations stay traversal-only: their lookups depend on the target pk.
    for relation_type in ("ForeignKey", "OneToOneField", "ManyToManyField"):
        if relation_type in by_type:
            assert by_type[relation_type] == []

    # Every emitted field class maps to a list of lookup names.
    for field_type, names in by_type.items():
        assert isinstance(names, list), field_type
        assert len(names) == len(set(names)), field_type


def test_get_completion_data_names_reverse_relations() -> None:
    data = decode_stdout(run_script("get_completion_data.py"))
    post_fields = data["models"]["Post"]["fields"]

    # Reverse relations are keyed by the ORM query name and also carry the
    # instance accessor name.
    reverse = {
        name: field
        for name, field in post_fields.items()
        if field["type"] in {"ManyToOneRel", "ManyToManyRel", "OneToOneRel"}
    }
    assert reverse, "expected reverse relations on Post"

    for name, field in reverse.items():
        assert field["query_name"] == name
        assert field["accessor_name"]
        assert field["related_model"]


def test_get_completion_data_describes_managers() -> None:
    data = decode_stdout(run_script("get_completion_data.py"))

    methods = data["queryset_methods"]
    assert "filter" in methods
    assert "signature" in methods["filter"]
    assert "doc" in methods["filter"]
    assert not any(name.startswith("a") and name[1:] in methods for name in methods), "async duplicates"

    managers = data["models"]["Post"]["managers"]
    assert managers["objects"]["default"] is True
    assert managers["objects"]["custom"] is True
    assert managers["objects"]["class"].endswith("PostManager")
    assert managers["objects"]["queryset_class"].endswith("PostQuerySet")
    assert "drafts" in managers["objects"]["methods"]
    assert "published" in managers["objects"]["queryset_methods"]

    assert managers["published"]["default"] is False
    assert "drafts" not in managers["published"]["methods"], "only queryset copies are shared"

    # Django's own custom managers are described too, without async copies
    user_methods = data["models"]["User"]["managers"]["objects"]["methods"]
    assert "create_user" in user_methods
    assert "acreate_user" not in user_methods

    for manager in managers.values():
        assert {
            "name",
            "class",
            "queryset_class",
            "default",
            "custom",
            "methods",
            "queryset_methods",
        } <= manager.keys()


def test_get_completion_data_extracts_meta() -> None:
    data = decode_stdout(run_script("get_completion_data.py"))

    models = data["models"]
    assert "Post" in models
    post_meta = models["Post"]["meta"]
    assert post_meta["ordering"] == ["-published_at", "-created_at"]
    assert isinstance(post_meta["indexes"], list)
    assert len(post_meta["indexes"]) == 2
    assert post_meta["indexes"][0]["fields"] == ["-published_at"]
    assert post_meta["indexes"][1]["fields"] == ["slug"]

    assert "PostView" in models
    pv_meta = models["PostView"]["meta"]
    assert pv_meta["ordering"] == ["-viewed_at"]
    assert pv_meta["get_latest_by"] == "viewed_at"
    assert pv_meta["unique_together"] == [["post", "ip_address"]]
    assert len(pv_meta["constraints"]) == 1
    assert pv_meta["constraints"][0]["name"] == "unique_post_user_view"
    assert pv_meta["constraints"][0]["fields"] == ["post", "user"]

    for model in models.values():
        assert "meta" in model
        meta = model["meta"]
        assert isinstance(meta["ordering"], list)
        assert isinstance(meta["unique_together"], list)
        assert isinstance(meta["indexes"], list)
        assert isinstance(meta["constraints"], list)



def test_get_templates_discovers_project_templates() -> None:
    data = decode_stdout(run_script("get_templates.py"))

    assert data["schema_version"] == 1
    assert isinstance(data["templates"], list)
    assert data["templates"]

    # `names` is a deterministic, sorted view of `by_name`
    assert data["names"] == sorted(data["names"])
    assert set(data["names"]) == set(data["by_name"])

    for template in data["templates"]:
        assert {"name", "file", "app", "source", "in_project"} <= template.keys()
        assert Path(template["file"]).is_file(), template["file"]
        assert template["source"] in {"filesystem", "app"}

    by_name = data["by_name"]
    project_names = {
        "base.html",
        "blog/post_list.html",
        "blog/post_detail.html",
        "blog/includes/pagination.html",
    }
    for name in project_names:
        assert name in by_name
        assert by_name[name]["in_project"] is True

    assert by_name["blog/post_list.html"]["app"] == "blog"
    assert by_name["blog/post_list.html"]["source"] == "app"
    assert by_name["base.html"]["app"] is None
    assert by_name["base.html"]["source"] == "filesystem"

    # Installed-app templates are discovered but flagged as third-party so the
    # Lua layer can hide them by default.
    admin = by_name.get("admin/404.html")
    assert admin is not None
    assert admin["in_project"] is False

    dirs = data["dirs"]
    assert any(d["source"] == "filesystem" and d["in_project"] for d in dirs)
    assert any(d["source"] == "app" and d["app"] == "blog" for d in dirs)


def test_get_views_reports_url_metadata() -> None:
    endpoints = decode_stdout(run_script("get_views.py"))

    for endpoint in endpoints:
        assert {"namespace", "qualified_name", "params", "kind", "urlconf"} <= endpoint.keys()
        assert isinstance(endpoint["params"], list)

    by_qualified = {endpoint["qualified_name"]: endpoint for endpoint in endpoints}

    detail = by_qualified["blog:post_detail"]
    assert detail["namespace"] == "blog"
    assert detail["name"] == "post_detail"
    assert detail["params"] == ["slug"]
    assert detail["kind"] == "function"
    assert detail["urlconf"] == "project.blog.urls"

    assert by_qualified["admin:index"]["namespace"] == "admin"
    assert by_qualified["blog:category-list"]["kind"] == "viewset"

    assert {endpoint["kind"] for endpoint in endpoints} == {
        "function",
        "class",
        "apiview",
        "viewset",
    }


def test_get_views_recovers_drf_api_view_functions() -> None:
    endpoints = decode_stdout(run_script("get_views.py"))

    rows = [endpoint for endpoint in endpoints if endpoint["qualified_name"] == "blog:api_post_list"]
    assert rows, "expected the DRF function view"
    assert {row["kind"] for row in rows} == {"apiview"}
    assert {row["method"] for row in rows} == {"get", "post"}

    for row in rows:
        assert row["file"].endswith("project/blog/views.py")
        # inspect reports the decorator line, the def is right below it
        assert row["line"] in {125, 126}

    detail = [endpoint for endpoint in endpoints if endpoint["qualified_name"] == "blog:api_post_detail"]
    assert {row["method"] for row in detail} == {"get", "put", "patch", "delete"}

    # Decorators without functools.wraps must not leak their inner wrapper
    assert all(endpoint["view_name"] != "wrapper" for endpoint in endpoints)


def test_get_urls_indexes_reverse_names() -> None:
    data = decode_stdout(run_script("get_urls.py"))

    assert data["schema_version"] == 1
    assert isinstance(data["urls"], list) and data["urls"]

    # `names` is a deterministic, sorted view of `by_name`
    assert data["names"] == sorted(data["names"])
    assert set(data["names"]) == set(data["by_name"])
    assert data["names"] == [url["name"] for url in data["urls"]]

    assert set(data["namespaces"]) == {"admin", "blog", "shop"}

    for url in data["urls"]:
        assert {
            "name",
            "short_name",
            "namespace",
            "pattern",
            "params",
            "view",
            "kind",
            "methods",
            "in_project",
        } <= url.keys()
        assert isinstance(url["methods"], list)

    detail = data["by_name"]["blog:post_detail"]
    assert detail["short_name"] == "post_detail"
    assert detail["namespace"] == "blog"
    assert detail["params"] == ["slug"]
    assert detail["view"] == "project.blog.views.post_detail"
    assert detail["in_project"] is True
    assert detail["pattern"] == "blog/post/<slug:slug>/"

    # Static path() declarations are located in their urlconf
    assert detail["url_file"].endswith("project/blog/urls.py")
    line = Path(detail["url_file"]).read_text(encoding="utf-8").splitlines()[detail["url_line"] - 1]
    assert 'name="post_detail"' in line

    # Third-party names are indexed but flagged so completions can hide them
    admin = data["by_name"]["admin:index"]
    assert admin["in_project"] is False
    assert "url_file" not in admin

    # Router-generated names merge the ViewSet actions and have no declaration
    category = data["by_name"]["blog:category-list"]
    assert category["kind"] == "viewset"
    assert category["methods"] == ["get", "post"]
    assert "url_file" not in category


def test_get_urls_includes_drf_function_views() -> None:
    data = decode_stdout(run_script("get_urls.py"))

    api = data["by_name"]["blog:api_post_list"]
    assert api["kind"] == "apiview"
    assert api["in_project"] is True
    assert api["methods"] == ["get", "post"]
    assert api["file"].endswith("project/blog/views.py")
    assert api["line"] in {125, 126}
    assert api["url_file"].endswith("project/blog/urls.py")

    detail = data["by_name"]["blog:api_post_detail"]
    assert detail["methods"] == ["get", "put", "patch", "delete"]


def test_scripts_report_errors_on_stderr() -> None:
    proc = run_script("get_models.py", env={"DJANGO_SETTINGS_MODULE": "does_not_exist.settings"})

    assert proc.returncode == 1
    assert proc.stdout == ""
    error = json.loads(proc.stderr)
    assert error["type"]
    assert error["error"]
