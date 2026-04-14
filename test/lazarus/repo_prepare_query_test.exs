defmodule Lazarus.CustomPrepareQueryRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres

  use Lazarus,
    bypass_schemas: [Lazarus.TestSchemas.BypassSchema],
    bypass_tables: ["bypass_only_records"]

  import Ecto.Query

  @impl true
  def prepare_query(:all, query, opts) do
    query = where(query, [author], author.name != ^"blocked-by-user")
    {query, Keyword.put(opts, :user_prepare_query_called, true)}
  end

  def prepare_query(operation, query, opts) do
    {query, Keyword.put(opts, :user_prepare_query_operation, operation)}
  end
end

defmodule Lazarus.WithDeletedPrepareQueryRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres

  use Lazarus,
    bypass_schemas: [Lazarus.TestSchemas.BypassSchema],
    bypass_tables: ["bypass_only_records"]

  @impl true
  def prepare_query(:all, query, opts) do
    {query, Keyword.put(opts, :with_deleted, true)}
  end

  def prepare_query(_operation, query, opts) do
    {query, opts}
  end
end

defmodule Lazarus.RepoPrepareQueryTest do
  use ExUnit.Case, async: true

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Lazarus.TestSchemas.TestAuthor
  alias Lazarus.TestSchemas.TestLocation

  setup_all do
    repo_config = Application.fetch_env!(:lazarus, Lazarus.TestRepo)

    for repo <- [Lazarus.CustomPrepareQueryRepo, Lazarus.WithDeletedPrepareQueryRepo] do
      Application.put_env(:lazarus, repo, repo_config)
      {:ok, _pid} = repo.start_link()
      Sandbox.mode(repo, :manual)
    end

    :ok
  end

  setup tags do
    owners =
      for repo <- [Lazarus.CustomPrepareQueryRepo, Lazarus.WithDeletedPrepareQueryRepo] do
        {repo, Sandbox.start_owner!(repo, shared: not tags[:async])}
      end

    on_exit(fn ->
      Enum.each(owners, fn {_repo, owner} ->
        Sandbox.stop_owner(owner)
      end)
    end)

    :ok
  end

  test "repo-defined prepare_query adds its own predicate and still keeps Lazarus filtering" do
    query = from(author in TestAuthor)

    {prepared_query, opts} = Lazarus.CustomPrepareQueryRepo.prepare_query(:all, query, [])

    where_expressions = Enum.map(prepared_query.wheres, &Macro.to_string(&1.expr))

    assert opts[:user_prepare_query_called]
    assert where_expressions == ["&0.name() != ^0", "is_nil(&0.deleted_at())"]
  end

  test "repo-defined with_deleted opt disables Lazarus filtering" do
    query = from(author in TestAuthor)

    {prepared_query, opts} = Lazarus.WithDeletedPrepareQueryRepo.prepare_query(:all, query, [])

    assert opts[:with_deleted]
    assert prepared_query.wheres == []
  end

  test "non-read operations do not receive Lazarus filtering" do
    query = from(author in TestAuthor)

    {prepared_query, opts} = Lazarus.CustomPrepareQueryRepo.prepare_query(:update_all, query, [])

    assert opts[:user_prepare_query_operation] == :update_all
    assert prepared_query.wheres == []
  end

  test "Repo.all still hides soft-deleted rows when user prepare_query does not call super" do
    location =
      %TestLocation{}
      |> Ecto.Changeset.change(%{address: "Test location", deleted_at: nil})
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    _blocked =
      %TestAuthor{}
      |> Ecto.Changeset.change(%{
        name: "blocked-by-user",
        test_location_id: location.id,
        deleted_at: nil
      })
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    _gone =
      %TestAuthor{}
      |> Ecto.Changeset.change(%{
        name: "soft-deleted",
        test_location_id: location.id,
        deleted_at: DateTime.utc_now()
      })
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    kept =
      %TestAuthor{}
      |> Ecto.Changeset.change(%{
        name: "kept",
        test_location_id: location.id,
        deleted_at: nil
      })
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    assert Lazarus.CustomPrepareQueryRepo.all(from(author in TestAuthor, select: author.name)) ==
             [
               kept.name
             ]
  end
end
