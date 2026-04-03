defmodule Lazarus.Schema do
  @moduledoc """
  Schema helpers for soft-delete-enabled Ecto schemas.

  Usage:

      defmodule MyApp.Post do
        use Ecto.Schema
        use Lazarus.Schema

        schema "posts" do
          soft_deletes()
        end
      end

  Schemas can also opt specific associations into hard-deletion for cascades or
  `on_replace` flows:

      @hard_delete_on_cascade [:comments]
      @hard_delete_on_replace [:audit_logs]
  """

  defmacro __using__(_opts) do
    quote do
      import unquote(__MODULE__), only: [soft_deletes: 0, soft_deletes: 1]
      Module.register_attribute(__MODULE__, :soft_deletes_opts, accumulate: false)
      Module.register_attribute(__MODULE__, :hard_delete_on_cascade, accumulate: false)
      Module.register_attribute(__MODULE__, :hard_delete_on_replace, accumulate: false)
      @soft_deletes_opts []
      @before_compile unquote(__MODULE__)
    end
  end

  @doc """
  Adds soft-delete fields inside a schema block.

  Options:
    * `:deleted_at_type` - field type for the deleted-at field. Supported values:
      `:utc_datetime`, `:utc_datetime_usec`, `:naive_datetime`, `:naive_datetime_usec`
      (default: `:utc_datetime_usec`)
    * `:include_reason` - adds the deletion-reason field when true (default: `true`)
  """
  defmacro soft_deletes(opts \\ []) do
    deleted_at_field = Lazarus.Config.deleted_at_field()
    deletion_reason_field = Lazarus.Config.deletion_reason_field()

    quote do
      opts =
        @soft_deletes_opts
        |> Keyword.merge(unquote(opts))

      deleted_at_type =
        opts
        |> Keyword.get(:deleted_at_type, :utc_datetime_usec)
        |> Lazarus.Config.validate_deleted_at_type!()

      include_reason? = Keyword.get(opts, :include_reason, true)

      field(unquote(deleted_at_field), deleted_at_type)

      if include_reason? do
        field(unquote(deletion_reason_field), :string)
      end
    end
  end

  defmacro __before_compile__(env) do
    hard_delete_on_cascade = Module.get_attribute(env.module, :hard_delete_on_cascade) || []
    hard_delete_on_replace = Module.get_attribute(env.module, :hard_delete_on_replace) || []

    quote do
      def __hard_delete_on_cascade__, do: unquote(hard_delete_on_cascade)
      def __hard_delete_on_replace__, do: unquote(hard_delete_on_replace)
    end
  end
end
