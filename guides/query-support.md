# Query Support

Lazarus applies soft-delete behavior automatically only when it can interpret a
query source safely. This guide explains which query source shapes are
supported, which ones are not, and what happens for reads, updates, soft
deletes, and hard deletes.

## Terminology

`schema-aware source`

- A schema-backed source like `Author` or `from(author in Author)`.
- A schema-attached tuple source like `from(author in {"authors", Author})`.

`derived raw source`

- A raw-looking source name that is defined inside the same query, currently through a CTE.
- Example:

```elixir
cte =
  from(author in Author,
    select: %{id: author.id}
  )

query =
  from(row in "visible_authors",
    select: field(row, :id)
  )
  |> with_cte("visible_authors", as: ^cte)
```

`schema-less source`

- A bare raw table string with no schema attached, such as `from(row in "authors")` or `join: row in "authors"`.

## Reads

### Schema-aware sources

Schema-aware roots and joins are filtered by default.

```elixir
Repo.all(Author)

from(author in Author, select: author.id)
|> Repo.all()

from(author in {"authors", Author}, select: author.id)
|> Repo.all()

# Soft-deleted posts AND comments are filtered out
from(post in Post,
  join: comment in Comment,
  on: comment.post_id == post.id,
  select: {post.id, comment.id}
)
|> Repo.all()
```

To include soft-deleted rows, pass `with_deleted: true`.

```elixir
Repo.all(Author, with_deleted: true)

from(author in {"authors", Author}, select: author.id)
|> Repo.all(with_deleted: true)

# Soft-deleted posts AND comments are included
from(post in Post,
  join: comment in {"comments", Comment},
  on: comment.post_id == post.id,
  select: {post.id, comment.id}
)
|> Repo.all(with_deleted: true)
```

That same `with_deleted: true` opt applies to schema-backed joined sources, not just query roots.

For outer joins, Lazarus keeps the soft-delete predicate on the join itself, so outer-join semantics are preserved while soft-deleted joined rows stay hidden.

`with_deleted: true` only controls row visibility. It does not allow query
shapes Lazarus cannot inspect. Use `allow_raw_sql: true` for intentional raw
SQL, or `allow_schema_less_sources: true` for intentional schema-less Ecto
sources.

### What gets filtered recursively

When Lazarus is active, it does not stop at the query root. It also recurses
into schema-aware subqueries and derived queries used inside the rest of the
query.

That includes:

- joined subqueries
- `where` clauses such as `exists(...)` and `not exists(...)`
- `update` expressions in `Repo.update_all/3`
- `select` expressions
- `order_by` expressions
- `group_by` expressions
- `having` expressions
- `distinct` expressions
- window definitions
- CTE definitions
- combination queries such as `union_all`

The same `with_deleted: true` opt disables all of that recursive filtering for
the whole reads and updates, which means soft-deleted records will be included.

#### \`where\` / \`exists(...)\`

Schema-aware subqueries inside `where` are filtered too:

```elixir
from(location in Location,
  as: :location,
  where:
    exists(
      from(author in Author,
        where: author.location_id == parent_as(:location).id,
        select: 1
      )
    ),
  select: location.id
)
|> Repo.all()
```

In that example, soft-deleted `Author` rows do not satisfy the `exists(...)`
check unless you pass `with_deleted: true`.

#### \`select\`, \`order_by\`, \`group_by\`, and \`having\`

The same recursive filtering applies inside expression containers such as
`select`, `order_by`, `group_by`, and `having`.

```elixir
has_authors_query =
  from(author in Author,
    where: author.location_id == parent_as(:location).id,
    select: 1
  )

from(location in Location,
  as: :location,
  select: %{
    id: location.id,
    has_authors: exists(has_authors_query)
  },
  order_by: [desc: exists(has_authors_query)]
)
|> Repo.all()
```

```elixir
has_authors_query =
  from(author in Author,
    where: author.location_id == parent_as(:location).id,
    select: 1
  )

from(location in Location,
  as: :location,
  group_by: exists(has_authors_query),
  having: exists(has_authors_query),
  select: {exists(has_authors_query), count(location.id)}
)
|> Repo.all()
```

That means soft-deleted rows do not silently leak back in just because the
subquery appears in grouping or aggregate-related clauses instead of `where`.

#### \`distinct\` and windows

`distinct` expressions and window definitions are filtered the same way:

```elixir
has_authors_query =
  from(author in Author,
    where: author.location_id == parent_as(:location).id,
    select: 1
  )

from(location in Location,
  as: :location,
  distinct: exists(has_authors_query),
  windows: [
    authors: [
      partition_by: exists(has_authors_query),
      order_by: [desc: location.id]
    ]
  ],
  select: {location.id, over(row_number(), :authors)}
)
|> Repo.all()
```

#### Joined subqueries

If you join a subquery, Lazarus recurses into the subquery and filters it:

```elixir
author_subquery =
  from(author in Author,
    select: author
  )

from(location in Location,
  join: author in subquery(author_subquery),
  on: author.location_id == location.id,
  select: author.id
)
|> Repo.all()
```

#### CTEs

CTE-backed raw-looking sources are allowed because Lazarus filters the schema-aware query that defines the CTE:

```elixir
cte =
  from(author in Author,
    select: %{id: author.id}
  )

from(row in "visible_authors",
  select: field(row, :id)
)
|> with_cte("visible_authors", as: ^cte)
|> Repo.all()
```

This is why derived raw sources are allowed on the read path while schema-less
tables are not.

#### Combination queries

Combination queries are filtered recursively too:

```elixir
query_a =
  from(author in Author,
    where: author.name == "A",
    select: %{id: author.id}
  )

query_b =
  from(author in Author,
    where: author.name == "B",
    select: %{id: author.id}
  )

from(result in subquery(query_a))
|> union_all(^subquery(query_b))
|> select([result], result.id)
|> Repo.all()
```

Both branches are filtered unless you opt out with `with_deleted: true`.

### Derived raw sources

Derived raw sources are allowed on the read path. Lazarus relies on the query that defines them.

```elixir
cte =
  from(author in Author,
    select: %{id: author.id}
  )

from(row in "visible_authors",
  select: field(row, :id)
)
|> with_cte("visible_authors", as: ^cte)
|> Repo.all()
```

### Schema-less Sources

Schema-less roots and joins raise by default.

```elixir
from(row in "authors",
  select: field(row, :id)
)
|> Repo.all()

from(post in Post,
  join: row in "comments",
  on: field(row, :post_id) == post.id,
  select: {post.id, field(row, :id)}
)
|> Repo.all()
```

The same rule applies to nested schema-less sources inside subqueries. If
Lazarus is recursing through a query and encounters a schema-less source
anywhere in that nested structure, the read raises unless you pass
`allow_schema_less_sources: true` or the source is configured as a repo-level
bypass.

Use one of these instead:

- switch to the schema: `from(author in Author)`
- attach the schema explicitly: `from(author in {"authors", Author})`
- acknowledge the schema-less source: `Repo.all(query, allow_schema_less_sources: true)`
- configure a third-party source with
  [`bypass_schemas` or `bypass_tables`](repo-module-setup.md#bypassing-schemas-and-tables)

`allow_schema_less_sources: true` is the explicit per-query opt-in for
schema-less sources. It does not allow fragments or direct SQL calls.
Repo-level bypasses are for third-party sources Lazarus should always leave
alone. When a bypassed source is the query root, Lazarus leaves the whole Ecto
query alone, including fragments. Bypassed schema-less joins are allowed, but a
bypassed join does not make unrelated fragments in the rest of the query safe.

Read more about repo-level bypasses in
[Bypassing schemas and tables](repo-module-setup.md#bypassing-schemas-and-tables).

```elixir
from(row in "authors",
  select: field(row, :id)
)
|> Repo.all(allow_schema_less_sources: true)

from(post in Post,
  join: row in "comments",
  on: field(row, :post_id) == post.id,
  select: {post.id, field(row, :id)}
)
|> Repo.all(allow_schema_less_sources: true)
```

### Fragments and direct SQL

Lazarus rejects Ecto fragments by default because it cannot safely inspect
arbitrary SQL or attach soft-delete predicates inside SQL it does not
understand.

That includes fragments in query expressions, fragment-backed roots and joins,
and fragment-backed CTE definitions.

```elixir
# Raise
from(author in Author,
  where: fragment("lower(?) = ?", author.name, ^name)
)
|> Repo.all()
```

Use schema-aware Ecto expressions when possible. If the raw SQL is intentional
and you have no other options, pass `allow_raw_sql: true`.

```elixir
# Success
from(author in Author,
  where: fragment("lower(?) = ?", author.name, ^name)
)
|> Repo.all(allow_raw_sql: true)
```

Direct SQL calls through the Repo also require `allow_raw_sql: true`.

```elixir
Repo.query!("select * from authors", [], allow_raw_sql: true)
Repo.stream("select * from authors", [], allow_raw_sql: true)
```

Repo-level `allow_raw_sql: true` is generally not recommended. It compromises
safety by removing Lazarus' ability to nudge developers toward schema-aware
Ecto patterns it can inspect, so it should only be used as a last resort when
raw SQL restrictions are too disruptive and narrower per-call opts or a separate
repo will not work. See [Overcoming Limitations](overcoming-limitations.md#raw-sql).

Direct calls to `Ecto.Adapters.SQL.query/4` or
`Ecto.Adapters.SQL.stream/4` bypass Lazarus entirely.

## Updates

For schemas that use `soft_deletes()`, Lazarus changes update behavior in one
specific way: soft-deleted rows are not modified by default. Active rows still
go through Ecto's normal update flow.

### Single-row updates

`Repo.update/2`, `Repo.update!/2`, loaded `Repo.insert_or_update/2`, and loaded
`Repo.insert_or_update!/2` treat changed soft-deleted changesets as stale unless
you pass `with_deleted: true`.

```elixir
# Suppose this post has already been soft-deleted.
post =
  Repo.get!(Post, id, with_deleted: true)
  |> Ecto.Changeset.change(title: "Updated title")

# Raises Ecto.StaleEntryError by default, or returns a stale changeset
# when stale_error_field is configured.
Repo.update(post)
```

To intentionally update that soft-deleted post:

```elixir
Repo.update(post, with_deleted: true)
```

Invalid changesets, unchanged non-forced changesets, schemas without Lazarus
soft-delete fields, and bypassed schemas keep default Ecto behavior.

### Multi-row (bulk) updates

Schema-aware `Repo.update_all/3` roots and joins skip soft-deleted rows by
default. Suppose an author has two active posts and one soft-deleted post:

```elixir
{2, nil} =
  from(post in Post, where: post.author_id == ^author_id)
  |> Repo.update_all(set: [status: "archived"])

{2, nil} =
  from(post in {"posts", Post}, where: post.author_id == ^author_id)
  |> Repo.update_all(set: [status: "archived"])
```

Only the two active posts are updated. To update all three matching posts,
including the soft-deleted one, pass `with_deleted: true`:

```elixir
{3, nil} =
  from(post in Post, where: post.author_id == ^author_id)
  |> Repo.update_all([set: [status: "archived"]], with_deleted: true)
```

### Single-row and bulk inserts

Built `Repo.insert_or_update/2` changesets still insert normally because there
is no existing row to protect:

```elixir
%Post{}
|> Ecto.Changeset.change(title: "New post")
|> Repo.insert_or_update()
```

### Bulk update recursion

Bulk updates use the
[same recursive filtering model as reads](#what-gets-filtered-recursively).
Lazarus filters schema-aware joins, subqueries, CTE definitions, `where`
expressions, selected return values, and Ecto `update` expressions.

Suppose one post has an active comment and another post has only soft-deleted
comments:

```elixir
active_comment_exists =
  from(comment in Comment,
    where: comment.post_id == parent_as(:post).id,
    select: 1
  )

from(post in Post,
  as: :post,
  where: exists(active_comment_exists)
)
|> Repo.update_all(set: [status: "has_comments"])
```

Only the post with an active comment is updated. Passing `with_deleted: true`
also lets the post with only soft-deleted comments match.

### Schema-less update targets

Schema-less update targets raise by default because Lazarus cannot identify
which deleted-at field it would need to check. Use one of these instead:

- switch to the schema: `from(post in Post)`
- attach the schema explicitly: `from(post in {"posts", Post})`
- configure a third-party source with
  [`bypass_schemas` or `bypass_tables`](repo-module-setup.md#bypassing-schemas-and-tables)

Only acknowledge a schema-less update target when the query is intentional and
it is acceptable for matching soft-deleted rows to be updated too:

```elixir
from(row in "posts", where: field(row, :author_id) == ^author_id)
|> Repo.update_all([set: [status: "archived"]], allow_schema_less_sources: true)
```

`allow_schema_less_sources: true` preserves default Ecto behavior for the
update target, allowing schema-less query shape but cannot add
`deleted_at IS NULL`, so matching soft-deleted rows are updated too,
essentially removing soft-deleted row filtering that Lazarus provides.

### Raw SQL in bulk updates

Fragments in `Repo.update_all/3` queries raise by default, including fragments
inside Ecto `update` expressions. Lazarus raises because raw SQL can hide table
references or predicates it cannot inspect, so it cannot guarantee that
soft-deleted rows are skipped.

```elixir
# Raises by default
from(post in Post,
  where: fragment("lower(?) = ?", post.title, ^title)
)
|> Repo.update_all(set: [status: "archived"])
```

Use schema-aware Ecto expressions when possible. If the raw SQL is intentional
and you have no other option, pass `allow_raw_sql: true`.

```elixir
from(post in Post,
  where: fragment("lower(?) = ?", post.title, ^title)
)
|> Repo.update_all([set: [status: "archived"]], allow_raw_sql: true)
```

The raw SQL opt-in acknowledges the fragment, but Lazarus still skips
soft-deleted rows in schema-aware sources unless `with_deleted: true` is also
passed.

## Soft Deletes

`Repo.soft_delete_all/2` needs a schema-aware root because Lazarus must know
which deleted-at and deletion-reason fields to update.

### Supported

```elixir
Repo.soft_delete_all(Author)

from(author in Author, where: author.id == ^id)
|> Repo.soft_delete_all()

from(author in {"authors", Author}, where: author.id == ^id)
|> Repo.soft_delete_all()
```

### Unsupported

These raise immediately:

```elixir
from(row in "authors", where: field(row, :id) == ^id)
|> Repo.soft_delete_all()
```

```elixir
inner =
  from(author in Author,
    where: author.id == ^id,
    select: author
  )

from(author in subquery(inner))
|> Repo.soft_delete_all()
```

That rule also applies when `cascade: true` is present. Cascade soft-delete needs a schema-aware root source.

## Hard-delete Writes

Hard delete is the explicit escape hatch and remains broad.

These are all allowed as long as Ecto and the database support them:

```elixir
Repo.hard_delete(author)

from(author in Author, where: author.id == ^id)
|> Repo.hard_delete_all()

from(row in "authors", where: field(row, :id) == ^id)
|> Repo.hard_delete_all()
```
