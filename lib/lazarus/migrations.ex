defmodule Lazarus.Migrations do
  @moduledoc """
  Migration helpers for adding soft-delete columns.

  Usage:

      use Lazarus.Migrations

      alter table(:posts) do
        soft_deletes()
      end
  """

  @doc """
  Adds soft-delete columns inside a migration block.

  Defaults for `:deleted_at_type` and `:include_reason` can be configured on the migration repo with `:migration_soft_deletes`.

  Options:
    * `:deleted_at_type` - column type for the deleted-at field. Supported values: `:utc_datetime`, `:utc_datetime_usec`, `:naive_datetime`, `:naive_datetime_usec` (default: `:utc_datetime_usec`)
    * `:include_reason` - adds the deletion-reason field when true (default: `true`)
  """
  defmacro soft_deletes(opts \\ []) do
    deleted_at_field = Lazarus.Config.deleted_at_field()
    deletion_reason_field = Lazarus.Config.deletion_reason_field()

    quote do
      opts =
        Lazarus.Config.migration_soft_deletes(Ecto.Migration.repo())
        |> Keyword.merge(unquote(opts))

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

  defmacro __using__(_opts) do
    quote do
      import unquote(__MODULE__), only: [soft_deletes: 0, soft_deletes: 1]
    end
  end
end
