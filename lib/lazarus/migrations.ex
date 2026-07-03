defmodule Lazarus.Migrations do
  @moduledoc """
  Migration macros for adding the columns expected by `Lazarus.Schema`.

  Use this module inside `create table(...)` or `alter table(...)` blocks to
  add the `deleted_at` column and optional deletion-reason column that your
  schemas expect.

  ## Example

      use Lazarus.Migrations

      create table(:posts) do
        soft_deletes()
      end

  You can also use the helper inside `alter table(...)`.

  ## Per-call options

      soft_deletes(
        include_reason: true,
        deleted_at_type: :utc_datetime_usec
      )

  ## Repo configuration

  Defaults can be configured per migration Repo:

      config :my_app, MyApp.Repo,
        migration_soft_deletes: [
          include_reason: true,
          deleted_at_type: :utc_datetime_usec
        ]

  `soft_deletes/1` merges repo-level defaults with the per-call options, with
  per-call values taking precedence.

  Keep migration and schema helpers aligned so the columns added here match the
  fields declared with `Lazarus.Schema`.
  """

  @doc """
  Adds soft-delete columns inside a migration block.

  Defaults for `:deleted_at_type` and `:include_reason` can be configured on the migration repo with `:migration_soft_deletes`.

  Options:
    * `:deleted_at_type` - column type for the deleted-at field. Supported values: `:utc_datetime`, `:utc_datetime_usec`, `:naive_datetime`, `:naive_datetime_usec` (default: `:utc_datetime_usec`)
    * `:include_reason` - adds the deletion-reason field when true (default: `true`)

  The deletion-reason column is always added as `:text` when included.
  """
  defmacro soft_deletes(opts \\ []) do
    deleted_at_field = Lazarus.Config.deleted_at_field()
    deletion_reason_field = Lazarus.Config.deletion_reason_field()

    quote do
      opts =
        Lazarus.Config.migration_soft_deletes(Ecto.Migration.repo())
        |> Keyword.merge(unquote(opts))
        |> Lazarus.Config.validate_schema_options!()

      deleted_at_type =
        opts
        |> Keyword.get(:deleted_at_type, :utc_datetime_usec)
        |> Lazarus.Config.validate_deleted_at_type!()

      include_reason? = Keyword.get(opts, :include_reason, true)

      add(unquote(deleted_at_field), deleted_at_type)

      if include_reason? do
        add(unquote(deletion_reason_field), :text)
      end
    end
  end

  @doc false
  defmacro __using__(_opts) do
    quote do
      import unquote(__MODULE__), only: [soft_deletes: 0, soft_deletes: 1]
    end
  end
end
