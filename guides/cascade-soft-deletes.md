# Cascade Soft-Deletes

When you soft-delete record(s), you can cascade soft-delete relationships.

Soft-delete cascade will only happen if:
1. Delete runs with `cascade: true` (the default)
2. Association sets `on_delete: :delete_all`
3. Related schema has a `deleted_at` field (see [Schema Setup](schema-setup.md) guide)

If related schema is being soft-deleted, sets `on_delete: :delete_all`, but does not include `deleted_at`, the operation will raise `ArgumentError`. It will NOT silently fail, skip, or hard delete.

Related schema does not need `deleted_at` if it's being hard-deleted via `@hard_delete_on_cascade` (see [Forcing hard delete during cascades](#forcing-hard-delete-during-cascades))

## Schema examples

Suppose we have a `Post` which has many `Comment`'s

If we want `Repo.soft_delete(post)` to cascade soft-delete all comments that belong to that post, we'd need to set them up like so:

```elixir
# comment.ex
schema "comments" do
  soft_deletes()
end

# post.ex
schema "posts" do
  has_many :comments, Comment, on_delete: :delete_all
end
```

These `Post` configurations would NOT cascade:

```elixir
# Do not cascade (default behaviour)
schema "posts" do
  has_many :comments, Comment
end
```

```elixir
# Do not cascade (explicit)
schema "posts" do
  has_many :comments, Comment, on_delete: :nothing
end
```

```elixir
# Do not cascade (parent row still exists, so there's nothing to nillify)
schema "posts" do
  has_many :comments, Comment, on_delete: :nilify_all
end
```

## Controlling cascades

By default, cascading is enabled. A simple soft-delete function call like this will cascade all eligible associations:

```elixir
Repo.soft_delete(post)
```

You can disable cascades for specific function calls:

```elixir
Repo.soft_delete(post, cascade: false)
```

You can also skip specific associations:

```elixir
Repo.soft_delete(post, cascade: true, skip_associations: [:comments])
```

## Forcing hard delete during cascades

Use `@hard_delete_on_cascade` when a particular association should always be physically deleted even though the parent delete is a soft delete:

```elixir
@hard_delete_on_cascade [:ratings]

schema "post" do
  has_many :comments, Comment, on_delete: :delete_all
  has_many :ratings, Rating, on_delete: :delete_all
end
```

```elixir
Repo.soft_delete(post)
```

In the example above, `:comments` are soft-deleted if they support soft deletion, while `:ratings` are hard-deleted.

Associations listed in `@hard_delete_on_cascade` do not need `deleted_at`.

## Additional notes

Keep cascade rules in schemas, not only in database migrations: soft-delete behavior is driven by Ecto schema metadata, not by database FK actions, so it's recommended that you keep cascade rules in schemas rather than relying on migrations/database only. Keep in mind defining them in both places can easily drift out of sync.
