defmodule Lazarus.TestRepo.Migrations.CreateConfiguredSoftDeleteTable do
  @moduledoc false

  use Ecto.Migration
  use Lazarus.Migrations

  def change do
    create table(:configured_soft_delete_records) do
      add(:label, :string)
      soft_deletes()
    end
  end
end

defmodule Lazarus.SoftDeleteHelpersTest do
  use Lazarus.DataCase, async: false

  alias Lazarus.TestSchemas.CustomDeletedAtTypeRecord

  test "schema helper uses the configured deleted_at type and fixed reason type" do
    assert CustomDeletedAtTypeRecord.__schema__(:type, :deleted_at) == :integer
    assert CustomDeletedAtTypeRecord.__schema__(:type, :deletion_reason) == :string
  end

  test "migration helper uses the per-call deleted_at type and fixed reason column type" do
    columns = table_columns(Repo, "custom_deleted_at_type_records")

    assert columns["deleted_at"] == "integer"
    assert columns["deletion_reason"] == "text"
  end

  test "migration helper reads deleted_at_type and include_reason defaults from repo config" do
    repo = Lazarus.ConfigMigrationRepo
    base_config = Application.fetch_env!(:lazarus, repo)

    repo_config =
      Keyword.put(
        base_config,
        :migration_soft_deletes,
        deleted_at_type: :integer,
        include_reason: false
      )

    Application.put_env(
      :lazarus,
      repo,
      repo_config
    )

    on_exit(fn ->
      Application.put_env(:lazarus, repo, base_config)
    end)

    {:ok, _pid} = repo.start_link()

    _ =
      Ecto.Migrator.up(repo, 1, Lazarus.TestRepo.Migrations.CreateConfiguredSoftDeleteTable,
        log: false
      )

    columns = table_columns(repo, "configured_soft_delete_records")

    assert columns["deleted_at"] == "integer"
    refute Map.has_key?(columns, "deletion_reason")
  end

  defp table_columns(repo, table_name) do
    %{rows: rows} =
      Ecto.Adapters.SQL.query!(
        repo,
        """
        SELECT column_name, data_type
        FROM information_schema.columns
        WHERE table_schema = current_schema()
          AND table_name = $1
        """,
        [table_name]
      )

    Map.new(rows, fn [name, type] -> {name, type} end)
  end
end
