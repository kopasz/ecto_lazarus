# Fetch and Delete APIs

This guide is the high-level map of Lazarus's read and delete surface.

Use it to answer questions like:

- which API should I call for this kind of delete?
- when should I use `Repo.*` versus `Lazarus.*` helpers?
- where do I look for the exact return values and option lists?

For exact per-function reference details, read:

- `Lazarus` for the repo-explicit soft-delete helpers
- `Lazarus.Repo` for the functions injected into your Repo by `use Lazarus`

## Read APIs

Lazarus does not add separate read helpers. Instead, it changes the behavior of
ordinary Repo reads by filtering out soft-deleted rows unless you opt in with
`with_deleted: true`.

### Default behavior

Schema-backed reads hide soft-deleted rows:

```elixir
Repo.get(Post, id)
Repo.all(Post)

from(post in Post, select: post.id)
|> Repo.all()
```

### Opting into deleted rows

Pass `with_deleted: true` when you intentionally want deleted rows included:

```elixir
Repo.get(Post, id, with_deleted: true)
Repo.all(Post, with_deleted: true)

from(post in Post, where: post.author_id == ^author_id)
|> Repo.all(with_deleted: true)
```

The same opt works for preloads:

```elixir
post =
  Repo.get!(Post, id, with_deleted: true)
  |> Repo.preload(:comments, with_deleted: true)

account =
  Repo.get!(Account, id)
  |> Repo.preload([posts: [:comments]], with_deleted: true)
```

Joined schema-backed sources follow the same `with_deleted` behavior as query roots. This means, with `with_deleted: false`, Lazarus will recurse into supported deeper queries to exclude soft-deleted records. Otherwise, if `with_deleted: true`, results of the root and joined queries will include soft-delete records, essentially disabling any Lazarus filters.

Schema-less roots and joins raise by default unless you pass `allow_schema_less_sources: true`. Raw fragments and direct SQL calls raise by default unless you pass `allow_raw_sql: true`.

Use [repo-level `bypass_schemas` / `bypass_tables`](repo-module-setup.md#bypassing-schemas-and-tables) for third-party sources Lazarus should always leave alone. Repo-level bypasses apply to configured schema and table sources; when a bypassed source is the query root, Lazarus leaves that Ecto query alone, including fragments. They do not allow direct SQL calls.

See [Query Support](query-support.md) for the full query-shape rules.

## Choosing a Delete API

### Soft-delete one row

Use `Repo.soft_delete/2` when you want to keep the row and mark it deleted.

```elixir
{:ok, deleted_post} = Repo.soft_delete(post, reason: "Deleted by user")
{:ok, deleted_post} = Repo.soft_delete(post, reload_after_delete: true)
```

By default Lazarus returns an updated struct assembled in memory, with associations reset to `Ecto.Association.NotLoaded`. This avoids an additional database call and is faster, but may be less accurate than a fresh load. If you want a fresh read from the database instead, pass `reload_after_delete: true` or set it once in repo config:

```elixir
config :my_app, MyApp.Repo,
  reload_after_delete: true
```

Use `Repo.soft_delete!/2` when you want the same behavior but prefer a raising API.

```elixir
deleted_post = Repo.soft_delete!(post)
deleted_post = Repo.soft_delete!(post, reason: "Moderator action")
deleted_post = Repo.soft_delete!(post, reason: "Moderator action", reload_after_delete: true)
```

For the exact return values and option list, see `Lazarus.soft_delete/3`,
`Lazarus.soft_delete!/3`, and the injected Repo docs described in
`Lazarus.Repo`.

### Soft-delete many rows

Use `Repo.soft_delete_all/2` when you want to mark every row in a schema-aware
query as deleted.

```elixir
{2, nil} =
  Repo.soft_delete_all(
    from(post in Post, where: post.author_id == ^author_id),
    reason: "Bulk cleanup"
  )

{2, titles} =
  Repo.soft_delete_all(
    from(post in Post,
      where: post.author_id == ^author_id,
      select: post.title
    )
  )
```

Lazarus follows Ecto's bulk-update return shape here: `{count, nil}` without a
`select`, and `{count, returned}` when a `select` is present.

This is the right choice for bulk archive/cleanup workflows, but it requires a
schema-aware root query. See [Query Support](query-support.md) for the allowed
query shapes.

### Hard-delete one row

Use `Repo.hard_delete/2` when you explicitly want ordinary physical delete
semantics.

```elixir
{:ok, _post} = Repo.hard_delete(post)
deleted_post = Repo.hard_delete!(post)
```

Use `Repo.hard_delete!/2` when you prefer the raising variant.

### Hard-delete many rows

Use `Repo.hard_delete_all/2` for explicit bulk physical deletes.

```elixir
{3, nil} =
  Repo.hard_delete_all(
    from(row in "audit_logs", where: field(row, :inserted_at) < ^cutoff)
  )

{3, ids} =
  Repo.hard_delete_all(
    from(post in Post,
      where: post.author_id == ^author_id,
      select: post.id
    )
  )
```

Like ordinary Ecto bulk deletes, the return value is `{count, nil}` without a
`select`, and `{count, returned}` when a `select` is present.

Hard delete is the escape hatch, so it remains available for schema-backed
queries AND raw-table queries that Ecto can delete from.

### Ordinary `Repo.delete*` calls

Outside bypassed schemas and tables, Lazarus disables direct `Repo.delete*` and
`Repo.delete_all*` calls:

- `Repo.delete/1`
- `Repo.delete/2`
- `Repo.delete!/1`
- `Repo.delete!/2`
- `Repo.delete_all/1`
- `Repo.delete_all/2`

Use `Repo.soft_delete*` or `Repo.hard_delete*` instead.

## Repo APIs vs `Lazarus` Helpers

The `Repo.*` delete helpers are the usual application-facing API:

- `Repo.soft_delete/2`
- `Repo.soft_delete!/2`
- `Repo.soft_delete_all/2`
- `Repo.hard_delete/2`
- `Repo.hard_delete!/2`
- `Repo.hard_delete_all/2`

The `Lazarus.*` helpers are the repo-explicit equivalents for cases where you
want to pass the Repo module yourself:

- `Lazarus.soft_delete(Repo, struct_or_changeset, opts)`
- `Lazarus.soft_delete!(Repo, struct_or_changeset, opts)`
- `Lazarus.soft_delete_all(Repo, queryable, opts)`

For most application code, the Repo API is the natural choice. The explicit
`Lazarus.*` helpers are more useful in shared helpers, tests, or integrations
that should not assume a specific Repo module has already imported the injected
functions.

## Where to Read Next

- Read `Lazarus` for exact return values, options, and examples for the
  repo-explicit soft-delete helpers.
- Read `Lazarus.Repo` for the reference docs of the functions injected into
  your Repo by `use Lazarus`.
- Read [Query Support](query-support.md) for supported read and write query
  shapes.
- Read [Cascade Soft-Deletes](cascade-soft-deletes.md) for cascading behavior.
- Read [Assoc Replace](assoc-replace.md) for `on_replace` behavior.
