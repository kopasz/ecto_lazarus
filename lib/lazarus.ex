defmodule Lazarus do
  @moduledoc """
  Soft-delete primitives and Repo integration for Ecto schemas that include
  soft-delete fields.

  `Lazarus` is the main entrypoint for the library. Use it in your Repo to
  opt into explicit soft-delete APIs and automatic filtering of soft-deleted
  rows at read time.

  ## Repo usage

      defmodule MyApp.Repo do
        use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
        use Lazarus
      end

  ## Schema usage

      defmodule MyApp.Post do
        use Ecto.Schema
        use Lazarus.Schema

        schema "posts" do
          soft_deletes()
        end
      end

  ## Migration usage

      defmodule MyApp.Repo.Migrations.AddSoftDeletesToPosts do
        use Ecto.Migration
        use Lazarus.Migrations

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
    Lazarus.Runtime.soft_delete(repo, struct_or_changeset, opts)
  end

  @doc """
  Soft-deletes a single struct or changeset and raises on failure.
  """
  def soft_delete!(repo, struct_or_changeset, opts \\ []) do
    Lazarus.Runtime.soft_delete!(repo, struct_or_changeset, opts)
  end

  @doc """
  Soft-deletes all rows matching a queryable.
  """
  def soft_delete_all(repo, queryable, opts \\ []) do
    Lazarus.Runtime.soft_delete_all(repo, queryable, opts)
  end

  @doc """
  Recursively applies soft-delete filtering to an Ecto query unless
  `with_deleted: true` is given.
  """
  def deep_filter_soft_deleted(query, opts) do
    Lazarus.Query.deep_filter_soft_deleted(query, opts)
  end

  defmacro __using__(opts \\ []) do
    quote do
      use Lazarus.Repo, unquote(opts)
    end
  end
end
