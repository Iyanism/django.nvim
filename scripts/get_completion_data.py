#!/usr/bin/env python3
"""Extract Django model fields, relations, and lookup data for completions."""

import inspect
import json
import os
import sys

script_dir = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, script_dir)

from django_utils import setup_django  # noqa: E402

# =============================================================================
# Lookup data
# =============================================================================

_BASE_LOOKUPS = ["exact", "isnull", "in"]

# Relation fields are traversal-only for completion purposes. Their lookups
# depend on the primary key of the target model, so the Lua side only offers
# the base lookups (exact, isnull, in) for them.
_TRAVERSAL_TYPES = {
    "ForeignKey",
    "OneToOneField",
    "ManyToManyField",
    "ManyToOneRel",
    "ManyToManyRel",
    "OneToOneRel",
}


def _get_lookup_map():
    """Derive the lookup names of every field class from the runtime registry.

    Django registers the valid lookups and transforms on each field instance,
    so the schema follows the installed Django version instead of a hardcoded
    table. Only field classes that actually appear in the project are emitted;
    the Lua side merges `_BASE_LOOKUPS` in front of them.
    """
    from django.apps import apps

    by_type = {}

    for model in apps.get_models():
        for field in model._meta.get_fields():
            field_type = field.__class__.__name__
            if field_type in by_type:
                continue

            if field_type in _TRAVERSAL_TYPES:
                by_type[field_type] = []
                continue

            try:
                by_type[field_type] = sorted(field.get_lookups().keys())
            except Exception:
                by_type[field_type] = []

    return dict(sorted(by_type.items()))

_LOOKUP_METADATA = {
    "exact": {"description": "Exact match", "sql": "WHERE {field} = {value}"},
    "iexact": {
        "description": "Case-insensitive exact match",
        "sql": "WHERE UPPER({field}) = UPPER({value})",
    },
    "contains": {
        "description": "Case-sensitive containment test",
        "sql": "WHERE {field} LIKE '%{value}%'",
    },
    "icontains": {
        "description": "Case-insensitive containment test",
        "sql": "WHERE UPPER({field}) LIKE UPPER('%{value}%')",
    },
    "startswith": {
        "description": "Case-sensitive starts-with",
        "sql": "WHERE {field} LIKE '{value}%'",
    },
    "istartswith": {
        "description": "Case-insensitive starts-with",
        "sql": "WHERE UPPER({field}) LIKE UPPER('{value}%')",
    },
    "endswith": {
        "description": "Case-sensitive ends-with",
        "sql": "WHERE {field} LIKE '%{value}'",
    },
    "iendswith": {
        "description": "Case-insensitive ends-with",
        "sql": "WHERE UPPER({field}) LIKE UPPER('%{value}')",
    },
    "gt": {"description": "Greater than", "sql": "WHERE {field} > {value}"},
    "gte": {
        "description": "Greater than or equal to",
        "sql": "WHERE {field} >= {value}",
    },
    "lt": {"description": "Less than", "sql": "WHERE {field} < {value}"},
    "lte": {
        "description": "Less than or equal to",
        "sql": "WHERE {field} <= {value}",
    },
    "isnull": {
        "description": "Check if field is NULL or not",
        "sql": "WHERE {field} IS NULL",
    },
    "range": {
        "description": "Range test (inclusive)",
        "sql": "WHERE {field} BETWEEN {start} AND {end}",
    },
    "in": {
        "description": "Check if value is in list",
        "sql": "WHERE {field} IN ({values})",
    },
    "regex": {
        "description": "Case-sensitive regular expression match",
        "sql": "WHERE {field} ~ '{pattern}'",
    },
    "iregex": {
        "description": "Case-insensitive regular expression match",
        "sql": "WHERE {field} ~* '{pattern}'",
    },
    # Date/Time transforms
    "year": {
        "description": "Extract year from date/datetime field",
        "sql": "WHERE EXTRACT(YEAR FROM {field}) = {value}",
    },
    "month": {
        "description": "Extract month from date/datetime field",
        "sql": "WHERE EXTRACT(MONTH FROM {field}) = {value}",
    },
    "day": {
        "description": "Extract day from date/datetime field",
        "sql": "WHERE EXTRACT(DAY FROM {field}) = {value}",
    },
    "week": {
        "description": "Extract ISO week number",
        "sql": "WHERE EXTRACT(WEEK FROM {field}) = {value}",
    },
    "week_day": {
        "description": "Day of week (1=Sunday, 7=Saturday)",
        "sql": "WHERE EXTRACT(DOW FROM {field}) = {value}",
    },
    "quarter": {
        "description": "Extract quarter (1-4)",
        "sql": "WHERE EXTRACT(QUARTER FROM {field}) = {value}",
    },
    "hour": {
        "description": "Extract hour from time/datetime field",
        "sql": "WHERE EXTRACT(HOUR FROM {field}) = {value}",
    },
    "minute": {
        "description": "Extract minute from time/datetime field",
        "sql": "WHERE EXTRACT(MINUTE FROM {field}) = {value}",
    },
    "second": {
        "description": "Extract second from time/datetime field",
        "sql": "WHERE EXTRACT(SECOND FROM {field}) = {value}",
    },
    "date": {
        "description": "Cast datetime to date",
        "sql": "WHERE DATE({field}) = {value}",
    },
    "time": {
        "description": "Extract time from datetime field",
        "sql": "WHERE TIME({field}) = {value}",
    },
    "iso_year": {
        "description": "Extract ISO year",
        "sql": "WHERE EXTRACT(ISOYEAR FROM {field}) = {value}",
    },
    "iso_week_day": {
        "description": "ISO day of week (1=Monday, 7=Sunday)",
        "sql": "WHERE EXTRACT(ISODOW FROM {field}) = {value}",
    },
    # JSON lookups
    "has_key": {
        "description": "Check if JSON has a specific key at top level",
        "sql": "WHERE {field} ? '{key}'",
    },
    "has_keys": {
        "description": "Check if JSON has all specified keys",
        "sql": "WHERE {field} ?& ARRAY['{keys}']",
    },
    "has_any_keys": {
        "description": "Check if JSON has any of the specified keys",
        "sql": "WHERE {field} ?| ARRAY['{keys}']",
    },
    "contained_by": {
        "description": "Check if JSON is contained by another JSON",
        "sql": "WHERE {field} <@ '{json}'",
    },
}

# =============================================================================
# Manager and QuerySet methods
# =============================================================================


def _describe_callable(func):
    """Return the signature and the first docstring line of a callable."""
    try:
        signature = inspect.signature(func)
        parameters = list(signature.parameters.values())
        if parameters and parameters[0].name in ("self", "cls"):
            signature = signature.replace(parameters=parameters[1:])
        signature = str(signature)
    except (TypeError, ValueError):
        signature = "(...)"

    doc = inspect.getdoc(func) or ""
    lines = [line.strip() for line in doc.splitlines() if line.strip()]

    return {"signature": signature, "doc": lines[0] if lines else ""}


def _custom_methods(cls, base):
    """Collect the public methods declared below a Django base class.

    Walking the MRO keeps inherited helpers from other Django classes out of
    the result, so only user (or third party) additions are reported.
    """
    methods = {}

    for klass in cls.__mro__:
        if klass is base:
            break

        for name, value in vars(klass).items():
            if name.startswith("_") or name in methods:
                continue

            if isinstance(value, (staticmethod, classmethod)):
                func = value.__func__
            elif inspect.isfunction(value):
                func = value
            else:
                continue

            methods[name] = _describe_callable(func)

    # Drop the async duplicates (`acreate_user` mirrors `create_user`)
    for name in list(methods):
        if name.startswith("a") and name[1:] in methods:
            del methods[name]

    return dict(sorted(methods.items()))


def _get_queryset_methods():
    """Public QuerySet methods available on every model.

    Async variants (`acount`, `acreate`, ...) are omitted: they mirror a
    synchronous method and would only duplicate completion items.
    """
    from django.db.models.query import QuerySet

    methods = {}

    for name in dir(QuerySet):
        if name.startswith("_"):
            continue

        value = inspect.getattr_static(QuerySet, name)
        if not callable(value):
            continue

        if (
            name.startswith("a")
            and hasattr(QuerySet, name[1:])
            and callable(getattr(QuerySet, name[1:], None))
        ):
            continue

        methods[name] = _describe_callable(getattr(QuerySet, name))

    return dict(sorted(methods.items()))


def _get_model_managers(model):
    """Describe the managers of a model and their custom methods.

    `methods` are declared on the manager class, `queryset_methods` on the
    queryset class the manager uses.
    """
    from django.db.models.manager import Manager
    from django.db.models.query import QuerySet

    default_name = model._meta.default_manager.name if model._meta.default_manager else None
    managers = {}

    for manager in model._meta.managers:
        manager_class = type(manager)
        queryset_class = manager._queryset_class

        methods = _custom_methods(manager_class, Manager)
        queryset_methods = _custom_methods(queryset_class, QuerySet)

        # Manager.from_queryset() copies the queryset methods onto the
        # generated manager class; they are reported once, under the queryset.
        for name in list(methods):
            if name in queryset_methods:
                del methods[name]

        managers[manager.name] = {
            "name": manager.name,
            "class": f"{manager_class.__module__}.{manager_class.__qualname__}",
            "queryset_class": f"{queryset_class.__module__}.{queryset_class.__qualname__}",
            "default": manager.name == default_name,
            "custom": manager_class.__module__ != "django.db.models.manager",
            "methods": methods,
            "queryset_methods": queryset_methods,
        }

    return managers


def _get_model_meta(model):
    """Extract Meta attributes for a model."""
    meta = model._meta

    ordering = list(meta.ordering) if meta.ordering else []

    unique_together = []
    if meta.unique_together:
        for ut in meta.unique_together:
            if isinstance(ut, (list, tuple)):
                unique_together.append(list(ut))
            else:
                unique_together.append([str(ut)])

    get_latest_by = meta.get_latest_by
    if isinstance(get_latest_by, (list, tuple)):
        get_latest_by = list(get_latest_by)

    indexes = []
    for idx in getattr(meta, "indexes", []):
        fields = list(getattr(idx, "fields", []))
        expressions = [str(expr) for expr in getattr(idx, "expressions", [])]
        indexes.append({
            "name": getattr(idx, "name", "") or "",
            "fields": fields,
            "expressions": expressions,
        })

    constraints = []
    for c in getattr(meta, "constraints", []):
        fields = list(getattr(c, "fields", []))
        expressions = [str(expr) for expr in getattr(c, "expressions", [])]
        constraints.append({
            "name": getattr(c, "name", "") or "",
            "type": c.__class__.__name__,
            "fields": fields,
            "expressions": expressions,
        })

    return {
        "ordering": ordering,
        "unique_together": unique_together,
        "get_latest_by": get_latest_by,
        "indexes": indexes,
        "constraints": constraints,
    }


# =============================================================================
# Model metadata extraction
# =============================================================================


class DjangoJSONEncoder(json.JSONEncoder):
    """JSON encoder that handles Django lazy objects."""

    def default(self, obj):
        try:
            from django.utils.functional import Promise

            if isinstance(obj, Promise):
                return str(obj)
        except ImportError:
            pass

        try:
            return str(obj)
        except Exception:
            return super().default(obj)


def _get_field_definition(field):
    """Return field definition as string. e.g. title = models.CharField(max_length=200)"""
    field_name = field.name
    field_class = field.__class__.__name__
    params = []

    name, path, args, kwargs = field.deconstruct()

    for arg in args:
        if hasattr(arg, "_meta"):
            params.append(arg.__name__)
        else:
            params.append(repr(arg))

    important_kwargs = [
        "max_length",
        "null",
        "blank",
        "default",
        "unique",
        "choices",
        "related_name",
        "on_delete",
        "db_index",
        "help_text",
        "verbose_name",
        "upload_to",
        "max_digits",
        "decimal_places",
        "auto_now",
        "auto_now_add",
        "primary_key",
    ]

    for key in important_kwargs:
        if key not in kwargs:
            continue

        value = kwargs[key]

        if key == "on_delete":
            params.append(f"on_delete=models.{value.__name__}")
        elif key == "default":
            if callable(value):
                params.append(f"default={value.__name__}")
            else:
                params.append(f"default={repr(value)}")
        elif key == "help_text":
            help_str = str(value)
            if len(help_str) > 60:
                help_str = help_str[:57] + "..."
            params.append(f"help_text={repr(help_str)}")
        elif key == "choices" and hasattr(field, "choices"):
            choices_class = _find_choices_class(field)
            if choices_class:
                params.append(f"choices={choices_class.__name__}.choices")
            else:
                params.append("choices=...")
        else:
            params.append(f"{key}={repr(value)}")

    return f"{field_name} = models.{field_class}({', '.join(params)})"


def _find_choices_class(field):
    """Find the Choices class used by a field."""
    if not hasattr(field, "choices") or not field.choices:
        return None

    model_class = field.model

    search_spaces = [
        model_class,
        sys.modules.get(model_class.__module__),
    ]

    for space in search_spaces:
        if space is None:
            continue

        for attr_name in dir(space):
            try:
                attr = getattr(space, attr_name, None)
                if attr is None:
                    continue

                from django.db import models

                if isinstance(attr, type) and issubclass(attr, models.Choices):
                    if hasattr(attr, "choices") and field.choices == attr.choices:
                        return attr
            except (TypeError, AttributeError):
                continue

    return None


def _get_choices_info(field):
    """Extract choices information from a field."""
    if not hasattr(field, "choices") or not field.choices:
        return None

    choices_info: dict = {"values": []}

    choices_class = _find_choices_class(field)
    if choices_class:
        choices_info["class"] = choices_class.__name__

        from django.db import models

        if issubclass(choices_class, models.TextChoices):
            choices_info["type"] = "TextChoices"
        elif issubclass(choices_class, models.IntegerChoices):
            choices_info["type"] = "IntegerChoices"

    for choice_value, choice_label in field.choices:
        choices_info["values"].append(
            {"value": choice_value, "label": str(choice_label)}
        )

    return choices_info


def _get_field_metadata(field):
    """Extract metadata for a regular field."""
    from django.db.models.fields.related import RelatedField

    field_type = field.__class__.__name__
    metadata = {
        "type": field_type,
        "definition": _get_field_definition(field),
    }

    if hasattr(field, "max_length") and field.max_length:
        metadata["max_length"] = field.max_length

    if hasattr(field, "null"):
        metadata["null"] = field.null

    if hasattr(field, "blank"):
        metadata["blank"] = field.blank

    choices_info = _get_choices_info(field)
    if choices_info:
        metadata["choices"] = choices_info

    if isinstance(field, RelatedField):
        related_model = field.related_model
        metadata["related_model"] = related_model.__name__
        metadata["related_app"] = related_model._meta.app_label
        metadata["traversable"] = True

        if hasattr(field, "related_query_name"):
            metadata["related_query_name"] = field.related_query_name()

    return metadata


def _get_reverse_relation_metadata(field):
    """Extract metadata for a reverse relation field.

    Django uses two different names for a reverse relation:
    - the query name (`filter(child=...)`, `field.name`) used in ORM paths
    - the accessor name (`instance.child_set`) used on model instances

    They only differ when the forward field has no `related_name`, so both
    are emitted and the schema is keyed by the query name.
    """
    related_model = field.related_model
    related_field = field.field

    query_name = field.name
    try:
        accessor_name = field.get_accessor_name()
    except Exception:
        accessor_name = query_name

    metadata = {
        "type": field.__class__.__name__,
        "related_model": related_model.__name__,
        "related_app": related_model._meta.app_label,
        "related_field": related_field.name,
        "query_name": query_name,
        "accessor_name": accessor_name,
        # Kept for older consumers of the schema
        "reverse_name": accessor_name,
        "traversable": True,
    }

    try:
        metadata["definition"] = _get_field_definition(related_field)
    except Exception:
        metadata["definition"] = None

    return metadata


def get_completion_data():
    """Return all Django model fields and relations with lookup data."""
    from django.apps import apps
    from django.db.models.fields.related import (
        ForeignKey,
        ManyToManyField,
        OneToOneField,
    )
    from django.db.models.fields.reverse_related import (
        ManyToManyRel,
        ManyToOneRel,
        OneToOneRel,
    )

    models_data = {}

    for model in apps.get_models():
        app_label = model._meta.app_label
        model_name = model.__name__

        fields = {}

        for field in model._meta.get_fields():
            field_name = field.name

            is_concrete = getattr(field, "concrete", False)
            is_m2m = getattr(field, "many_to_many", False)
            is_relation_field = isinstance(
                field, (ForeignKey, OneToOneField, ManyToManyField)
            )

            if (is_concrete and not is_m2m) or is_relation_field:
                fields[field_name] = _get_field_metadata(field)

                # Add _id field for ForeignKey and OneToOneField
                if isinstance(field, (ForeignKey, OneToOneField)):
                    id_field_name = field_name + "_id"
                    # Get the actual column type from the target field's pk
                    related_pk = field.related_model._meta.pk
                    pk_type = (
                        related_pk.__class__.__name__ if related_pk else "IntegerField"
                    )
                    fields[id_field_name] = {
                        "type": pk_type,
                        "definition": f"{id_field_name} = models.{pk_type}()  # → {field.related_model.__name__}.pk",
                        "null": field.null,
                        "blank": field.blank,
                    }
            elif isinstance(field, (ManyToOneRel, ManyToManyRel, OneToOneRel)):
                fields[field_name] = _get_reverse_relation_metadata(field)

        models_data[model_name] = {
            "app_label": app_label,
            "module": model.__module__,
            "pk": model._meta.pk.name if model._meta.pk else None,
            "fields": fields,
            "managers": _get_model_managers(model),
            "meta": _get_model_meta(model),
        }

    return {
        "schema_version": 2,
        "models": models_data,
        "lookups": {
            "base": _BASE_LOOKUPS,
            "by_type": _get_lookup_map(),
            "metadata": _LOOKUP_METADATA,
        },
        # Built-in QuerySet methods, shared by every manager
        "queryset_methods": _get_queryset_methods(),
    }


def main():
    try:
        setup_django()
        result = get_completion_data()
        print(json.dumps(result, indent=2, cls=DjangoJSONEncoder))

    except Exception as e:
        import traceback

        error_result = {
            "error": str(e),
            "type": type(e).__name__,
            "traceback": traceback.format_exc(),
        }
        print(json.dumps(error_result, cls=DjangoJSONEncoder), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
