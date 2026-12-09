local helpers = require("helpers")
local ModelData = require("django.completions.core.model_data")
local builder = require("django.completions.core.completion_builder")
local config = require("django.config")

--- Runtime schema fixture mirroring scripts/get_completion_data.py output
--- @return table
local function fixture()
	return {
		models = {
			Post = {
				app_label = "blog",
				module = "blog.models",
				pk = "id",
				fields = {
					id = { type = "AutoField", definition = "id = models.AutoField()" },
					title = {
						type = "CharField",
						definition = "title = models.CharField(max_length=200)",
					},
					status = { type = "CharField", definition = "status = models.CharField(max_length=20)" },
					author = {
						type = "ForeignKey",
						definition = "author = models.ForeignKey(User)",
						related_model = "User",
					},
					tags = {
						type = "ManyToManyField",
						definition = "tags = models.ManyToManyField(Tag)",
						related_model = "Tag",
					},
				},
				managers = {
					objects = {
						name = "objects",
						class = "blog.models.PostManager",
						queryset_class = "blog.models.PostQuerySet",
						default = true,
						custom = true,
						methods = {
							drafts = { signature = "()", doc = "Return the drafts." },
						},
						queryset_methods = {
							published = { signature = "()", doc = "Return the published posts." },
						},
					},
					published = {
						name = "published",
						class = "blog.models.PublishedManager",
						queryset_class = "blog.models.PostQuerySet",
						default = false,
						custom = true,
						methods = {},
						queryset_methods = {
							published = { signature = "()", doc = "Return the published posts." },
						},
					},
				},
			},
			User = {
				app_label = "auth",
				module = "auth.models",
				pk = "id",
				fields = {
					id = { type = "AutoField", definition = "id = models.AutoField()" },
					username = { type = "CharField", definition = "username = models.CharField()" },
					email = { type = "EmailField", definition = "email = models.EmailField()" },
				},
			},
			Tag = {
				app_label = "blog",
				module = "blog.models",
				pk = "id",
				fields = {
					id = { type = "AutoField", definition = "id = models.AutoField()" },
					name = { type = "CharField", definition = "name = models.CharField()" },
				},
			},
		},
		lookups = {
			base = { "exact", "isnull", "in" },
			by_type = {
				CharField = { "iexact", "contains", "icontains" },
				AutoField = { "gt", "gte", "lt", "lte" },
			},
			metadata = {
				exact = { description = "Exact match", sql = "WHERE column = %s" },
				icontains = { description = "Case-insensitive containment", sql = "WHERE UPPER(column) LIKE UPPER('%s%')" },
			},
		},
		queryset_methods = {
			filter = { signature = "(*args, **kwargs)", doc = "Filter the queryset." },
			all = { signature = "()", doc = "Return a copy of the queryset." },
			values = { signature = "(*fields, **expressions)", doc = "Project columns." },
		},
	}
end

--- Collect the labels of a completion list
--- @param items table[]
--- @return table<string, boolean>
local function labels(items)
	local set = {}
	for _, item in ipairs(items) do
		set[item.label] = true
	end
	return set
end

--- Find a completion item by label
--- @param items table[]
--- @param label string
--- @return table|nil
local function find(items, label)
	for _, item in ipairs(items) do
		if item.label == label then
			return item
		end
	end
	return nil
end

helpers.describe("completion_builder", function()
	ModelData.set_instance(fixture())

	helpers.it("completes keyword fields with lookups", function()
		local items = builder.build("Post", "filter", "tit", "keyword")
		local set = labels(items)
		helpers.ok(set["title"], "expected the title field")
		helpers.ok(set["title__icontains"], "expected the icontains lookup")
		helpers.ok(set["title__exact"], "expected the exact lookup")
		helpers.ok(not set["author__username"], "lookups must not be pre-expanded")
	end)

	helpers.it("completes the pk alias", function()
		local items = builder.build("Post", "filter", "", "keyword")
		local item = find(items, "pk")
		helpers.ok(item ~= nil, "expected a pk item")
		helpers.contains(item.detail, "AutoField")
		helpers.contains(item.documentation.value, "id")
	end)

	helpers.it("traverses relations", function()
		local items = builder.build("Post", "filter", "author__", "keyword")
		local set = labels(items)
		helpers.ok(set["author__username"], "expected the related username field")
		helpers.ok(set["author__username__icontains"], "expected lookups on related fields")
		helpers.ok(not set["author__title"], "must not mix in fields of the source model")
	end)

	helpers.it("completes lookups on a terminal field", function()
		local items = builder.build("Post", "filter", "title__", "keyword")
		local set = labels(items)
		helpers.ok(set["title__icontains"], "expected a lookup")
		helpers.ok(not set["title__title"], "expected no field completion after a terminal field")
	end)

	helpers.it("returns nothing after a lookup", function()
		helpers.eq({}, builder.build("Post", "filter", "title__icontains__", "keyword"))
		helpers.eq({}, builder.build("Post", "filter", "author__username__iexact__", "keyword"))
	end)

	helpers.it("returns nothing for an unknown path", function()
		helpers.eq({}, builder.build("Post", "filter", "adress__", "keyword"))
	end)

	helpers.it("completes string arguments without lookups", function()
		local items = builder.build("Post", "values", "", "string")
		local set = labels(items)
		helpers.ok(set["title"], "expected the title field")
		helpers.ok(set["author"], "expected the forward relation")
		helpers.ok(not set["title__icontains"], "values() takes field names, not lookups")
	end)

	helpers.it("keeps keyword arguments keyword even for string methods", function()
		local items = builder.build("Post", "values", "tit", "keyword")
		helpers.ok(labels(items)["title"], "expected the title field")
	end)

	helpers.it("ignores value strings", function()
		helpers.eq({}, builder.build("Post", "filter", "", "string"))
	end)

	helpers.it("ignores positional arguments of keyword methods", function()
		helpers.eq({}, builder.build("Post", "filter", "", "positional"))
	end)

	helpers.it("completes select_related with relations only", function()
		local items = builder.build("Post", "select_related", "", "string")
		local set = labels(items)
		helpers.ok(set["author"], "expected the forward relation")
		helpers.ok(not set["title"], "select_related must not offer plain fields")
		helpers.ok(not set["tags"], "select_related cannot follow many to many relations")
	end)

	helpers.it("completes prefetch_related with every relation", function()
		local set = labels(builder.build("Post", "prefetch_related", "", "string"))
		helpers.ok(set["author"], "expected the forward relation")
		helpers.ok(set["tags"], "expected the many to many relation")
	end)

	helpers.it("falls back to the method style without an argument kind", function()
		local set = labels(builder.build("Post", "order_by", "", nil))
		helpers.ok(set["title"], "expected the title field")
		helpers.ok(not set["title__icontains"], "order_by takes field names only")
	end)

	helpers.it("completes the newest and oldest shortcuts", function()
		helpers.ok(labels(builder.build("Post", "latest", "", "string"))["title"], "expected latest fields")
		helpers.ok(labels(builder.build("Post", "earliest", "", "string"))["title"], "expected earliest fields")
	end)

	helpers.it("returns nothing for an unknown method", function()
		helpers.eq({}, builder.build("Post", "exists", "", "keyword"))
	end)

	helpers.it("returns nothing for an unknown model", function()
		helpers.eq({}, builder.build("Ghost", "filter", "", "keyword"))
	end)

	helpers.it("sorts items deterministically", function()
		local first = builder.build("Post", "values", "", "string")
		local second = builder.build("Post", "values", "", "string")
		helpers.eq(labels(first), labels(second))
		helpers.eq(first[1].label, second[1].label)
	end)

	helpers.it("completes manager and queryset methods", function()
		local set = labels(builder.build_attribute("Post", { "Post", "objects" }))
		local items = builder.build_attribute("Post", { "Post", "objects" })

		helpers.ok(set["drafts"], "expected the custom manager method")
		helpers.ok(set["published"], "expected the custom queryset method")
		helpers.ok(set["filter"], "expected the built-in queryset methods")
		helpers.ok(not set["values__icontains"], "methods are not paths")

		local drafts = find(items, "drafts")
		helpers.contains(drafts.detail, "Manager method")
		helpers.contains(drafts.documentation.value, "Post.objects.drafts()")
		helpers.contains(drafts.documentation.value, "Return the drafts.")

		local filter = find(items, "filter")
		helpers.contains(filter.detail, "QuerySet method")
		helpers.contains(filter.documentation.value, "Post.objects.filter(*args, **kwargs)")
	end)

	helpers.it("uses the manager the receiver goes through", function()
		local items = builder.build_attribute("Post", { "Post", "published" })
		local drafts = find(items, "drafts")
		local published = find(items, "published")

		helpers.eq(nil, drafts, "PublishedManager has no drafts method")
		helpers.ok(published ~= nil, "expected the queryset method")
		helpers.contains(published.documentation.value, "Post.published.published()")
	end)

	helpers.it("does not duplicate methods", function()
		local names = {}
		for _, item in ipairs(builder.build_attribute("Post", { "Post", "objects" })) do
			helpers.ok(names[item.label] == nil, "duplicate item: " .. item.label)
			names[item.label] = true
		end
	end)

	helpers.it("falls back to the default manager", function()
		local set = labels(builder.build_attribute("Post", { "Post", "objects", "filter", "()" }))
		helpers.ok(set["published"], "expected the queryset methods after a call")
	end)

	helpers.it("completes top level Meta options", function()
		local items = builder.build_meta_options("Post", "ord")
		local set = labels(items)

		helpers.ok(set["ordering"], "expected ordering")
		helpers.ok(set["indexes"], "expected indexes")
		helpers.ok(set["constraints"], "expected constraints")
		helpers.ok(set["unique_together"], "expected unique_together")
		helpers.ok(set["get_latest_by"], "expected get_latest_by")

		local ordering = find(items, "ordering")
		helpers.contains(ordering.detail, "list[str]")
		helpers.contains(ordering.documentation.value, "class Post:")
		helpers.contains(ordering.documentation.value, "class Meta:")
	end)

	helpers.it("completes Meta fields for ordering including descending", function()
		local items = builder.build_meta_fields("Post", "ordering", "", false)
		local set = labels(items)

		helpers.ok(set["title"], "expected title")
		helpers.ok(set["-title"], "expected -title descending")
		helpers.ok(set["status"], "expected status")
		helpers.ok(set["id"], "expected id")
		helpers.ok(not set["title__icontains"], "no lookups in Meta")
	end)

	helpers.it("completes Meta fields with active descending prefix", function()
		local items = builder.build_meta_fields("Post", "ordering", "tit", true)
		local set = labels(items)

		helpers.ok(set["-title"], "expected -title")
		helpers.ok(not set["title"], "must only offer descending variant when descending prefix is active")
	end)

	helpers.it("completes Meta fields for unique_together and constraints without descending", function()
		local items = builder.build_meta_fields("Post", "unique_together", "", false)
		local set = labels(items)

		helpers.ok(set["title"], "expected title")
		helpers.ok(not set["-title"], "unique_together does not accept descending prefix")
	end)

	helpers.it("delegates through build_meta", function()
		local opt_items = builder.build_meta({ kind = "meta_option", model_name = "Post", prefix = "" })
		helpers.ok(labels(opt_items)["ordering"])

		local field_items = builder.build_meta({ kind = "meta_field", model_name = "Post", option = "ordering", prefix = "" })
		helpers.ok(labels(field_items)["title"])
	end)

	helpers.it("labels every completion category with its provenance", function()
		config.setup({})

		local fields = builder.build("Post", "values", "", "string")
		helpers.eq("ƒ django · CharField", find(fields, "title").detail)
		helpers.eq("→ django · ForeignKey → User", find(fields, "author").detail)

		local lookups = builder.build("Post", "filter", "tit", "keyword")
		helpers.eq("≈ django · CharField", find(lookups, "title__icontains").detail)

		local methods = builder.build_attribute("Post", { "Post", "objects" })
		helpers.eq("⚙ django · QuerySet method", find(methods, "filter").detail)

		local meta = builder.build_meta_options("Post", "")
		helpers.eq("◇ django · Meta option (list[str])", find(meta, "ordering").detail)

		helpers.eq("ƒ django · AutoField (pk alias)", find(builder.build("Post", "filter", "", "keyword"), "pk").detail)
	end)

	helpers.it("can disable or restyle the provenance prefix", function()
		config.setup({ completions = { provenance = { enabled = false } } })
		local plain = find(builder.build("Post", "values", "", "string"), "title")
		helpers.eq("CharField", plain.detail)

		config.setup({ completions = { provenance = { label = "ORM", icons = { field = "" } } } })
		local restyled = find(builder.build("Post", "values", "", "string"), "title")
		helpers.eq("ORM · CharField", restyled.detail)

		config.setup({})
	end)

	ModelData.clear()
end)
