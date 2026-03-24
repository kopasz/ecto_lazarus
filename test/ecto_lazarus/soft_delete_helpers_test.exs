defmodule EctoLazarus.ConfigMigrationRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :ecto_lazarus,
    adapter: Ecto.Adapters.SQLite3
end

defmodule EctoLazarus.TestRepo.Migrations.CreateConfiguredSoftDeleteTable do
  @moduledoc false

  use Ecto.Migration
  use EctoLazarus.Migrations

  def change do
    create table(:configured_soft_delete_records) do
      add(:label, :string)
      soft_deletes()
    end
  end
end

defmodule EctoLazarus.SoftDeleteHelpersTest do
  use EctoLazarus.DataCase, async: false

  alias EctoLazarus.TestSchemas.CustomDeletedAtTypeRecord

  test "schema helper uses the configured deleted_at type and fixed reason type" do
    assert CustomDeletedAtTypeRecord.__schema__(:type, :deleted_at) == :integer
    assert CustomDeletedAtTypeRecord.__schema__(:type, :deletion_reason) == :string
  end

  test "migration helper uses the per-call deleted_at type and fixed reason column type" do
    columns = table_columns(Repo, "custom_deleted_at_type_records")

    assert columns["deleted_at"] == "INTEGER"
    assert columns["deletion_reason"] == "TEXT"
  end

  test "migration helper reads deleted_at_type and include_reason defaults from repo config" do
    repo = EctoLazarus.ConfigMigrationRepo
    db_dir = temp_db_dir("config_migration")
    db_path = Path.join(db_dir, "test.sqlite3")

    Application.put_env(
      :ecto_lazarus,
      repo,
      database: db_path,
      log: false,
      foreign_keys: :on,
      pool_size: 1,
      migration_soft_deletes: [deleted_at_type: :integer, include_reason: false]
    )

    {:ok, pid} = repo.start_link()
    Process.unlink(pid)

    on_exit(fn ->
      if Process.alive?(pid), do: repo.stop()
      Application.delete_env(:ecto_lazarus, repo)
      File.rm_rf!(db_dir)
    end)

    :ok =
      Ecto.Migrator.up(
        repo,
        1,
        EctoLazarus.TestRepo.Migrations.CreateConfiguredSoftDeleteTable,
        log: false
      )

    columns = table_columns(repo, "configured_soft_delete_records")

    assert columns["deleted_at"] == "INTEGER"
    refute Map.has_key?(columns, "deletion_reason")
  end

  defp table_columns(repo, table_name) do
    %{rows: rows} =
      Ecto.Adapters.SQL.query!(repo, "PRAGMA table_info('#{table_name}')", [])

    Map.new(rows, fn [_cid, name, type, _notnull, _default, _pk] ->
      {name, type}
    end)
  end

  defp temp_db_dir(prefix) do
    run_id =
      "#{prefix}_#{System.system_time(:microsecond)}_#{System.unique_integer([:positive, :monotonic])}"

    db_dir = Path.join(System.tmp_dir!(), run_id)
    File.mkdir_p!(db_dir)
    db_dir
  end
end
