defmodule EctoLazarus.Migrations do
  @moduledoc """
  Migration helpers for adding soft-delete columns.

  Usage:

      use EctoLazarus.Migrations

      alter table(:posts) do
        soft_deletes()
      end
  """

  @doc """
  Adds soft-delete columns inside a migration block.

  Options:
    * `:include_reason` - adds the deletion-reason field when true (default: `true`)
  """
  defmacro soft_deletes(opts \\ []) do
    deleted_at_field = EctoLazarus.Config.deleted_at_field()
    deletion_reason_field = EctoLazarus.Config.deletion_reason_field()

    quote do
      include_reason? = Keyword.get(unquote(opts), :include_reason, true)

      add(unquote(deleted_at_field), :utc_datetime_usec)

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
