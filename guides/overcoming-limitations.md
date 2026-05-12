# Overcoming Limitations

Lazarus is deliberately schema-first. The safest path is to describe your
tables and relationships with Ecto schemas, then let Lazarus add soft-delete
predicates and cascade behavior from that metadata. When a project cannot do
that everywhere, use the smallest escape hatch that matches the limitation.

## Schema completeness

Soft-delete cascades depend on schema metadata. Database relationships must be
reflected in schemas, and `on_delete` behavior must be represented on the Ecto
association. Otherwise Lazarus cannot know which related records should be
soft-deleted, ignored, nilified, or hard-deleted.

Preferred fix:

- add schemas for soft-deleted tables
- add `soft_deletes()` fields to those schemas
- define associations and their `on_delete` behavior

See [Cascade Soft-Deletes](cascade-soft-deletes.md) for cascade rules.

## Soft-delete write roots

Bulk soft-delete writes need a schema-aware root. Lazarus cannot safely
implement `Repo.soft_delete_all(from(row in "posts"))` (queries based on table
names only), even with escape hatches, because it needs schema metadata to
know which deleted-at field and deletion-reason field to update.

Use a schema-aware shape instead:

```elixir
Repo.soft_delete_all(Post)
Repo.soft_delete_all(from(post in Post, where: post.author_id == ^author_id))
Repo.soft_delete_all(from(post in {"posts", Post}, where: post.author_id == ^author_id))
```

## Raw SQL

Lazarus cannot safely inspect arbitrary SQL. This includes Ecto fragments,
fragment-backed sources, fragment-backed CTE definitions, direct `Repo.query*`
calls, and raw SQL `Repo.stream/3`.

Prefer schema-aware Ecto expressions when possible:

```elixir
from(author in Author, where: author.name == ^name)
```

If the raw SQL is intentional, opt in per call with `allow_raw_sql: true`:

```elixir
from(author in Author,
  where: fragment("lower(?) = ?", author.name, ^name)
)
|> Repo.all(allow_raw_sql: true)

Repo.query!("select * from authors where id = $1", [id], allow_raw_sql: true)
```

Repo-level `allow_raw_sql: true` is not recommended. It compromises safety by
removing Lazarus' ability to nudge developers toward schema-aware Ecto patterns
it can inspect, which can let soft-delete bugs slip in later. Consider
[separate repos](#separate-repos) first when the problem is a third-party
library or a broad integration boundary.

If fighting Lazarus' raw SQL restrictions becomes too disruptive and there is
no narrower option, set the default on the repo as a last resort:

```elixir
use Lazarus,
  allow_raw_sql: true
```

Per-call `allow_raw_sql: false` still forces Lazarus to reject raw SQL on that
repo.

Direct calls to `Ecto.Adapters.SQL.query/4` and
`Ecto.Adapters.SQL.stream/4` bypass Lazarus entirely.

## Schema-less sources

Ecto queries can use string table names:

```elixir
from(row in "authors", select: field(row, :id))
```

Lazarus can see that query shape, but it cannot attach schema-aware
soft-delete filters without schema metadata. Prefer one of these:

```elixir
from(author in Author, select: author.id)
from(author in {"authors", Author}, select: author.id)
```

For rare one-off reads where a schema-less source is intentional, pass:

```elixir
Repo.all(query, allow_schema_less_sources: true)
```

This option does not allow fragments or direct SQL calls. If a query contains
both a fragment and a schema-less source, it needs both `allow_raw_sql: true`
and `allow_schema_less_sources: true`.

## Third-party tables

Use `bypass_schemas` and `bypass_tables` for tables owned by another library
that Lazarus should not manage.

```elixir
use Lazarus,
  bypass_schemas: [Oban.Job],
  bypass_tables: ["oban_peers"]
```

Bypassed schemas and tables are left alone by Lazarus. Reads, updates, and
deletes against them use Ecto behavior, including `update`, `update_all`,
`delete`, and `delete_all` where those operations apply. When a bypassed source
is the root of an Ecto query, Lazarus leaves that whole query alone, including
fragments. A bypassed join is allowed, but it does not make unrelated fragments
or unrelated schema-less sources safe.

Bypasses apply only when Lazarus can identify the source structurally from an
Ecto query or schema. They do not apply to direct raw SQL calls.

If a third-party library needs to run direct raw SQL through the Repo, source
bypasses cannot help. The reliable options are to pass that library a
[separate unwrapped repo](#separate-repos), or to enable
[repo-level `allow_raw_sql: true`](#raw-sql).

## Separate repos

If a third-party library broadly conflicts with Lazarus because it issues raw
SQL, uses schema-less sources in many places, or expects original Repo behavior
internally, use a separate unwrapped Repo for that integration.

```elixir
defmodule MyApp.Repo do
  use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
  use Lazarus
end

defmodule MyApp.ThirdPartyRepo do
  use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
end
```

This creates a clear boundary: application code uses the Lazarus repo, while
the third-party library uses the unwrapped repo. Account for the usual
multi-repo tradeoffs: connection pools, sandbox setup, telemetry, and
transaction boundaries are separate.
