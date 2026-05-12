defmodule Lazarus.CustomPrepareQueryRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres

  use Lazarus,
    bypass_schemas: [Lazarus.TestSchemas.BypassSchema, Lazarus.TestSchemas.TestAuthor],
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

defmodule Lazarus.RawSqlAllowedRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres

  use Lazarus,
    allow_raw_sql: true
end

defmodule Lazarus.RepoPrepareQueryTest do
  use ExUnit.Case, async: true

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Lazarus.TestSchemas.TestAccount
  alias Lazarus.TestSchemas.TestAuthor
  alias Lazarus.TestSchemas.TestLocation

  @repos [
    Lazarus.CustomPrepareQueryRepo,
    Lazarus.WithDeletedPrepareQueryRepo,
    Lazarus.RawSqlAllowedRepo
  ]

  setup_all do
    repo_config = Application.fetch_env!(:lazarus, Lazarus.TestRepo)

    for repo <- @repos do
      Application.put_env(:lazarus, repo, repo_config)
      {:ok, _pid} = repo.start_link()
      Sandbox.mode(repo, :manual)
    end

    :ok
  end

  setup tags do
    owners =
      for repo <- @repos do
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
    query = from(account in TestAccount)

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

  test "update_all receives Lazarus filtering after repo-defined prepare_query" do
    query = from(account in TestAccount)

    {prepared_query, opts} = Lazarus.CustomPrepareQueryRepo.prepare_query(:update_all, query, [])

    where_expressions = Enum.map(prepared_query.wheres, &Macro.to_string(&1.expr))

    assert opts[:user_prepare_query_operation] == :update_all
    assert where_expressions == ["is_nil(&0.deleted_at())"]
  end

  test "non-update write operations do not receive Lazarus filtering" do
    query = from(account in TestAccount)

    {prepared_query, opts} = Lazarus.CustomPrepareQueryRepo.prepare_query(:delete_all, query, [])

    assert opts[:user_prepare_query_operation] == :delete_all
    assert prepared_query.wheres == []
  end

  test "Repo.all still hides soft-deleted rows when user prepare_query does not call super" do
    _blocked =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "blocked-by-user",
        email: "blocked@example.com",
        deleted_at: nil
      })
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    _gone =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "soft-deleted",
        email: "gone@example.com",
        deleted_at: DateTime.utc_now()
      })
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    kept =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "kept",
        email: "kept@example.com",
        deleted_at: nil
      })
      |> Lazarus.CustomPrepareQueryRepo.insert!()

    assert Lazarus.CustomPrepareQueryRepo.all(from(account in TestAccount, select: account.name)) ==
             [
               kept.name
             ]
  end

  test "Repo.get returns soft-deleted rows for bypassed schema-aware sources" do
    repo = Lazarus.CustomPrepareQueryRepo

    location =
      %TestLocation{}
      |> Ecto.Changeset.change(%{address: "Bypass schema location", deleted_at: nil})
      |> repo.insert!()

    record =
      %TestAuthor{}
      |> Ecto.Changeset.change(%{
        name: "soft-deleted bypassed schema",
        test_location_id: location.id,
        deleted_at: DateTime.utc_now()
      })
      |> repo.insert!()

    assert %TestAuthor{id: id, deleted_at: %DateTime{}} = repo.get(TestAuthor, record.id)
    assert id == record.id
  end

  test "repo-level allow_raw_sql allows fragments and direct SQL by default" do
    repo = Lazarus.RawSqlAllowedRepo

    account =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "repo-level raw SQL",
        email: "repo-level-raw-sql@example.com",
        deleted_at: nil
      })
      |> repo.insert!()

    query =
      from(account in TestAccount,
        where: fragment("? = ?", account.id, ^account.id),
        select: account.id
      )

    assert repo.all(query) == [account.id]
    assert %{rows: [[42]]} = repo.query!("SELECT $1::integer", [42])
  end

  test "per-call allow_raw_sql false overrides repo-level allow_raw_sql" do
    repo = Lazarus.RawSqlAllowedRepo

    account =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "override raw SQL",
        email: "override-raw-sql@example.com",
        deleted_at: nil
      })
      |> repo.insert!()

    query =
      from(account in TestAccount,
        where: fragment("? = ?", account.id, ^account.id),
        select: account.id
      )

    assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
      repo.all(query, allow_raw_sql: false)
    end

    assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
      repo.query!("SELECT $1::integer", [42], allow_raw_sql: false)
    end
  end

  test "repo-level allow_raw_sql does not allow schema-less sources" do
    repo = Lazarus.RawSqlAllowedRepo

    account =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "schema-less source",
        email: "schema-less-source@example.com",
        deleted_at: nil
      })
      |> repo.insert!()

    query =
      from(row in "test_accounts",
        where: field(row, :id) == ^account.id,
        select: field(row, :id)
      )

    assert_raise ArgumentError, ~r/schema-less sources like "test_accounts"/, fn ->
      repo.all(query)
    end

    assert repo.all(query, allow_schema_less_sources: true) == [account.id]
  end

  test "repo-level allow_raw_sql applies to bulk soft-delete fragments" do
    repo = Lazarus.RawSqlAllowedRepo

    account =
      %TestAccount{}
      |> Ecto.Changeset.change(%{
        name: "repo-level raw SQL soft delete",
        email: "repo-level-raw-sql-soft-delete@example.com",
        deleted_at: nil
      })
      |> repo.insert!()

    query =
      from(account in TestAccount,
        where: fragment("? = ?", account.id, ^account.id)
      )

    assert repo.soft_delete_all(query, cascade: false) == {1, nil}
    assert repo.get(TestAccount, account.id) == nil

    assert %TestAccount{deleted_at: %DateTime{}} =
             repo.get(TestAccount, account.id, with_deleted: true)
  end
end
