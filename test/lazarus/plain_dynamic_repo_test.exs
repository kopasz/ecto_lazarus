defmodule Lazarus.PlainDynamicRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres,
    default_dynamic_repo: Lazarus.TestRepo

  def default_options(_operation) do
    [
      with_deleted: true,
      allow_raw_sql: true,
      allow_schema_less_sources: true
    ]
  end
end

defmodule Lazarus.PlainDynamicRepoTest do
  use Lazarus.DataCase, async: true

  alias Lazarus.PlainDynamicRepo
  alias Lazarus.TestSchemas.TestAccount

  test "raw SQL calls use the wrapped repo pool without Lazarus raw SQL guards" do
    refute Process.whereis(PlainDynamicRepo)

    assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
      Repo.query!("SELECT $1::integer", [42])
    end

    assert %{rows: [[42]]} = PlainDynamicRepo.query!("SELECT $1::integer", [42])
  end

  test "delete uses plain Ecto behavior through the wrapped repo pool" do
    account =
      %TestAccount{}
      |> change(%{name: "Hard deleted", email: "hard-delete@example.com"})
      |> Repo.insert!()

    assert_raise ArgumentError, ~r/Repo.delete\/1 is disabled/, fn ->
      # credo:disable-for-next-line Credo.Check.Refactor.Apply
      apply(Repo, :delete, [account])
    end

    assert {:ok, %TestAccount{id: deleted_id}} = PlainDynamicRepo.delete(account)
    refute Repo.get(TestAccount, deleted_id, with_deleted: true)
  end

  test "default options neutralize Lazarus prepare_query filtering on reads" do
    deleted_at = DateTime.utc_now()

    account =
      %TestAccount{}
      |> change(%{
        name: "Already soft deleted",
        email: "already-soft-deleted@example.com",
        deleted_at: deleted_at
      })
      |> Repo.insert!()

    assert Repo.get(TestAccount, account.id) == nil

    assert %TestAccount{id: id, deleted_at: ^deleted_at} =
             PlainDynamicRepo.get(TestAccount, account.id)

    assert id == account.id
  end

  test "default options allow fragments in queries that still pass through Lazarus prepare_query" do
    account =
      %TestAccount{}
      |> change(%{name: "Fragment visible", email: "fragment-visible@example.com"})
      |> Repo.insert!()

    query =
      from(account in TestAccount,
        where: fragment("? = ?", account.id, ^account.id),
        select: account.id
      )

    assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
      Repo.all(query)
    end

    assert PlainDynamicRepo.all(query) == [account.id]
  end

  test "wrapped repo transactions roll back plain repo writes" do
    assert {:error, :rolled_back} =
             Repo.transaction(fn ->
               account =
                 %TestAccount{}
                 |> change(%{
                   name: "Rollback from wrapped transaction",
                   email: "wrapped-rollback@example.com"
                 })
                 |> PlainDynamicRepo.insert!()

               send(self(), {:wrapped_transaction_account_id, account.id})

               Repo.rollback(:rolled_back)
             end)

    assert_receive {:wrapped_transaction_account_id, account_id}
    refute PlainDynamicRepo.get(TestAccount, account_id)
  end

  test "plain repo transactions roll back wrapped repo writes" do
    assert {:error, :rolled_back} =
             PlainDynamicRepo.transaction(fn ->
               account =
                 %TestAccount{}
                 |> change(%{
                   name: "Rollback from plain transaction",
                   email: "plain-rollback@example.com"
                 })
                 |> Repo.insert!()

               send(self(), {:plain_transaction_account_id, account.id})

               PlainDynamicRepo.rollback(:rolled_back)
             end)

    assert_receive {:plain_transaction_account_id, account_id}
    refute PlainDynamicRepo.get(TestAccount, account_id)
  end
end
