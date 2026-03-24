# EctoLazarus

[![Elixir CI](https://github.com/kopasz/ecto_lazarus/actions/workflows/elixir.yml/badge.svg?branch=main)](https://github.com/kopasz/ecto_lazarus/actions/workflows/elixir.yml)

A soft-delete library for Ecto/Elixir with guard rails.

## Motivation

Soft deletion is one of those patterns that looks simple until a team has to live with it at scale. Across multiple teams and projects, I kept seeing the same class of bugs surface around deletion logic: records being hard-deleted accidentally, soft-deleted records leaking back into queries, and edge cases slipping through in more complex queries through subqueries, joins, and unions. The root problem was rarely the idea of soft deletion itself, but the lack of guard rails, explicit workflows, and documented conventions around how deletion should work. This package came out of that frustration: it aims to make safe deletion the default, reduce the number of ways developers can get it wrong, and make soft-delete behavior predictable even in large or unfamiliar codebases.

## Features

- Direct `Repo.delete*` and `Repo.delete_all*` are deprecated and overridden to raise, in favour of forcing explicit soft and hard delete paths (e.g. `Repo.soft_delete`, `Repo.hard_delete`).
- Reads (`Repo.get/2`, `Repo.all/1`, etc.) skip soft-deleted rows by default. To include soft-deleted rows, `with_deleted: true` option can be passed.
- Soft deletes cascade associations where schemas define `on_delete: :delete_all` behaviour.
- Automatic soft-delete for Ecto associations: When using `cast_assoc` with `on_replace` option (e.g. `on_replace: :delete_if_exists`), associated records are automatically soft-deleted if they have a `deleted_at` field, otherwise they are hard-deleted. Can be overriden.
- Schema and migration helpers

## Installation

```elixir
def deps do
  [
    {:ecto_lazarus, "~> 0.1.0"}
  ]
end
```

## Wiring Repo module

### Basic usage

```elixir
defmodule MyApp.Repo do
  use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
  use EctoLazarus
end
```

### Can be configured to bypass schemas and tables:

You can list schema modules and table names that must perform real deletes (won't be intercepted by `EctoLazarus`)

```elixir
use EctoLazarus,
  bypass_schemas: [Oban.Job],
  bypass_tables: ["oban_jobs", "oban_peers"]
```

### Custom `prepare_query/3`

`EctoLazarus` injects its own `prepare_query/3` into your Repo so reads exclude soft-deleted rows by default. If your Repo also needs custom `prepare_query/3` logic, there are two supported approaches.

#### Preferred: extend the existing callback

Use `EctoLazarus.extend_prepare_query` when you want to add extra query logic without replacing the library's soft-delete filtering:

```elixir
defmodule MyApp.Repo do
  use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
  use EctoLazarus

  import Ecto.Query

  EctoLazarus.extend_prepare_query do
    # ...
    # `op`, `query`, and `opts` available here
    # ...
    {query, opts}
  end
end
```

The block runs after `super/3`, so `query` already includes `EctoLazarus` soft-delete filtering.

#### Full override: `allow_prepare_query_override: true`

If you want to define `prepare_query/3` yourself, enable `allow_prepare_query_override: true`:

```elixir
defmodule MyApp.Repo do
  use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
  use EctoLazarus, allow_prepare_query_override: true

  import Ecto.Query

  @impl true
  def prepare_query(op, queryable, opts) do
    {query, opts} = super(op, queryable, opts)

    # ...

    {query, opts}
  end
end
```

With this option enabled, your Repo can override the callback directly. Calling `super/3` keeps the soft-delete filtering in place before your custom logic runs.

If you skip `super/3`, you replace `EctoLazarus` query preparation entirely, which usually means soft-deleted rows will no longer be filtered automatically. In most cases, `EctoLazarus.extend_prepare_query` is the safer option.

## Wiring schemas

Use the schema helper to include `deleted_at` field and optional `reason_deleted` field

### Basic usage

```elixir
use EctoLazarus.Schema
schema "posts" do
  soft_deletes()
end
```

### Module options

```elixir
# Defaults
@soft_deletes_opts [
  include_reason: true,
  deleted_at_type: :utc_datetime_usec
]
```

### Per-call options

```elixir
# Defaults
soft_deletes([
  include_reason: true,
  deleted_at_type: :utc_datetime_usec
])
```

See docs for configuration options

## Wiring migrations

### Basic usage

```elixir
use EctoLazarus.Migrations
create table(:my_table) do
  soft_deletes()
end
```

### Per-call options

```elixir
# Defaults
soft_deletes([
  include_reason: true,
  deleted_at_type: :utc_datetime_usec
])
```

### Repo configuration

```elixir
# Defaults
config :my_app, MyApp.Repo,
  migration_soft_deletes: [
    include_reason: true,
    deleted_at_type: :utc_datetime_usec
  ]
```

See docs for configuration options

## Usage examples

Provided custom API (Repo-bound):

- ~~`delete/1`~~, ~~`delete/2`~~, ~~`delete!/1`~~, ~~`delete!/2`~~
- ~~`delete_all/1`~~, ~~`delete_all/2`~~
- `soft_delete/1`, `soft_delete/2`, `soft_delete!/1`, `soft_delete!/2`
- `soft_delete_all/1`, `soft_delete_all/2`
- `hard_delete/1`, `hard_delete/2`, `hard_delete!/1`, `hard_delete!/2`
- `hard_delete_all/1`, `hard_delete_all/2`

### Soft-delete a single record:

```elixir
post = Repo.get!(Post, id)
{:ok, deleted_post} = Repo.soft_delete(post)
```

### Soft-delete with a reason:

```elixir
{:ok, deleted_post} = Repo.soft_delete(post, reason: "deleted by user")
```

### Soft-delete all records matching a query:

```elixir
import Ecto.Query

from(p in Post, where: p.status == "draft")
|> Repo.soft_delete_all(reason: "cleanup job")
```

### To include soft-deleted rows:

```elixir
Repo.get(Post, id, with_deleted: true)
Repo.all(Post, with_deleted: true)
```

### Hard-delete when you really mean it:

```elixir
post = Repo.get!(Post, id, with_deleted: true)
Repo.hard_delete(post)
```

### Hard-delete for a query:

```elixir
import Ecto.Query

from(p in Post, where: not is_nil(p.deleted_at))
|> Repo.hard_delete_all()
```

## Soft-delete cascading behavior

Cascade delete will happen only if **all** conditions are met:

1. The association has `on_delete: :delete_all` explicitly set in the schema
2. The related schema has a `deleted_at` field (see [wiring schemas](#wiring-schemas))
3. Calling function (e.g. `Repo.soft_delete_all`) must set `cascade: true` option (it's already set to `true` by default)

To disable cascading for a particular soft-delete operation, pass `cascade: false`.

Keep cascade rules in schemas, not only in database migrations: soft-delete behavior is driven by Ecto schema metadata, not by database FK actions, so it's recommended that you keep cascade rules in schemas rather than relying on migrations/database only. Keep in mind defining them in both places can easily drift out of sync.

Using `on_delete: :nilify_all` with soft-deletes will not nillify related records. It will not cascade either. This is because wanting to nillify something usually means you want to preserve the associated record without deleting it if the parent gets hard-deleted. However, because we're only soft-deleting, we don't need to touch the FK fields at all - relationship remains.

### Examples:

```elixir
# This WILL cascade when deleting a competition
schema "competitions" do
  has_many :tickets, Ticket, on_delete: :delete_all
end
```

```elixir
# This will NOT cascade (default behavior)
schema "competitions" do
  has_many :audit_logs, AuditLog  # No on_delete specified
end
```

```elixir
# This will NOT cascade (explicit)
schema "competitions" do
  has_many :audit_logs, AuditLog, on_delete: :nothing
end
```

```elixir
# This will NOT cascade (no need to nillify with soft-deletes)
schema "competitions" do
  has_many :audit_logs, AuditLog, on_delete: :nilify_all
end
```

Soft-delete Posts and all associations (cascade enabled by default)

```elixir
Repo.soft_delete_all(Post, reason: "deleted by user")
```

Disable cascading for the same query (only posts get deleted)

```elixir
Repo.soft_delete_all(Post, cascade: false, reason: "deleted by user")
```

Skip certain associations

```elixir
Repo.soft_delete_all(
  Post,
  cascade: true,
  skip_associations: [:comments],
  reason: "deleted by cleanup process"
)
```

### Forcing hard-delete cascade for specific fields

In case you'd like associations to be always hard-deleted during cascade operations, even if it's being cascaded from a soft-delete, list them in `@hard_delete_on_cascade`

```elixir
@hard_delete_on_cascade [:account_tokens]

schema "accounts" do
  # Default: soft-deleted (Post has deleted_at)
  has_many :posts, Post, on_delete: :delete_all

  # Override: hard-deleted
  has_many :account_tokens, AccountToken, on_delete: :delete_all
end
```

## Ecto association handling

When Ecto internally calls `Repo.delete/2` as part of association management (e.g., `cast_assoc` with `on_replace: :delete_if_exists`), this package handles the deletion:

**Default behavior** (without `@hard_delete_on_replace`):

- If the associated schema has a `deleted_at` field -> soft-delete (preserve data)
- If the associated schema does NOT have a `deleted_at` field -> hard-delete

**With `@hard_delete_on_replace [:association_name]`**:

- Always hard-delete those specific associations, even if the schema has `deleted_at`

This means you can safely use `on_replace: :delete_if_exists` on associations and the package will automatically preserve data by soft-deleting when possible.

### Forcing hard-delete for specific associations

The `@hard_delete_on_replace` attribute **overrides** the default soft-delete behavior,
forcing hard-deletion even for schemas that have `deleted_at`

```elixir
@hard_delete_on_replace [:audit_logs]

schema "entries" do
  # Default: soft-deleted (EventEntry has deleted_at)
  has_many :event_entries, EventEntry, on_replace: :delete_if_exists

  # Override: hard-deleted (even though AuditLog has deleted_at)
  has_many :audit_logs, AuditLog, on_replace: :delete_if_exists
end
```

### Combining @hard_delete_on_cascade and @hard_delete_on_replace

You can use both attributes together. They control different deletion paths

- `@hard_delete_on_cascade` - Controls deletion when the **parent is deleted**
- `@hard_delete_on_replace` - Controls deletion with **`on_replace: :delete_if_exists`**

```elixir
@hard_delete_on_cascade [:audit_logs, :event_entries]
@hard_delete_on_replace [:audit_logs]

schema "entries" do
  # Hard-deleted on both - parent delete AND replace
  has_many :audit_logs, AuditLog, on_delete: :delete_all, on_replace: :delete_if_exists

  # Hard-deleted on parent delete only, soft-deleted on replace
  has_many :event_entries, EventEntry, on_replace: :delete_if_exists
end
```
