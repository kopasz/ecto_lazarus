defmodule EctoLazarus do
  @moduledoc """
  Soft-delete primitives and Repo integration for Ecto schemas that include a
  `:deleted_at` field.

  `EctoLazarus` is the main entrypoint for the library. Use it in your Repo to
  opt into explicit soft-delete APIs and automatic filtering of soft-deleted
  rows at read time.

  ## Repo usage

      defmodule MyApp.Repo do
        use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
        use EctoLazarus
      end

  ## Schema usage

      defmodule MyApp.Post do
        use Ecto.Schema
        use EctoLazarus.Schema

        schema "posts" do
          soft_deletes()
        end
      end

  ## Migration usage

      defmodule MyApp.Repo.Migrations.AddSoftDeletesToPosts do
        use Ecto.Migration
        use EctoLazarus.Migrations

        def change do
          alter table(:posts) do
            soft_deletes()
          end
        end
      end
  """

  @doc """
  Soft-deletes a single struct or changeset.
  """
  def soft_delete(repo, struct_or_changeset, opts \\ []) do
    EctoLazarus.Runtime.soft_delete(repo, struct_or_changeset, opts)
  end

  @doc """
  Soft-deletes a single struct or changeset and raises on failure.
  """
  def soft_delete!(repo, struct_or_changeset, opts \\ []) do
    EctoLazarus.Runtime.soft_delete!(repo, struct_or_changeset, opts)
  end

  @doc """
  Soft-deletes all rows matching a queryable.
  """
  def soft_delete_all(repo, queryable, opts \\ []) do
    EctoLazarus.Runtime.soft_delete_all(repo, queryable, opts)
  end

  @doc """
  Soft-deletes a list of structs from the same schema.
  """
  def soft_delete_list(repo, structs, opts \\ []) do
    EctoLazarus.Runtime.soft_delete_list(repo, structs, opts)
  end

  @doc """
  Soft-deletes all rows from a schema or query whose primary key is in `ids`.
  """
  def soft_delete_ids(repo, query_or_schema, ids, opts \\ []) do
    EctoLazarus.Runtime.soft_delete_ids(repo, query_or_schema, ids, opts)
  end

  @doc """
  Recursively applies soft-delete filtering to an Ecto query unless
  `with_deleted: true` is given.
  """
  def deep_filter_soft_deleted(query, opts) do
    EctoLazarus.Query.deep_filter_soft_deleted(query, opts)
  end

  defmacro __using__(opts \\ []) do
    quote do
      use EctoLazarus.Repo, unquote(opts)
    end
  end

  defmacro extend_prepare_query(do: block) do
    quote do
      require EctoLazarus.Repo

      EctoLazarus.Repo.extend_prepare_query do
        unquote(block)
      end
    end
  end
end
