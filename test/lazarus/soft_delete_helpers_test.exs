defmodule Lazarus.SoftDeleteHelpersTest do
  use Lazarus.DataCase, async: false

  alias Ecto.Adapters.SQL

  alias Lazarus.TestSchemas.{
    CustomNaiveDeletedAtRecord,
    CustomNaiveUsecDeletedAtRecord,
    CustomUtcDeletedAtRecord
  }

  test "schema helper supports soft-deleting non-default datetime types end to end" do
    record =
      %CustomNaiveDeletedAtRecord{}
      |> Ecto.Changeset.change(%{label: "naive"})
      |> Repo.insert!()

    assert {:ok, deleted} = Repo.soft_delete(record, cascade: false)
    assert %NaiveDateTime{} = deleted.deleted_at
    assert Repo.get(CustomNaiveDeletedAtRecord, record.id) == nil
    assert Repo.get(CustomNaiveDeletedAtRecord, record.id, with_deleted: true).id == record.id
  end

  test "schema helper supports soft-deleting utc_datetime records end to end" do
    record =
      %CustomUtcDeletedAtRecord{}
      |> Ecto.Changeset.change(%{label: "utc"})
      |> Repo.insert!()

    assert {:ok, deleted} = Repo.soft_delete(record, cascade: false)
    assert %DateTime{microsecond: {0, 0}} = deleted.deleted_at

    persisted = Repo.get(CustomUtcDeletedAtRecord, record.id, with_deleted: true)
    assert %DateTime{microsecond: {0, 0}} = persisted.deleted_at
  end

  test "schema helper supports soft-deleting naive_datetime_usec records end to end" do
    record =
      %CustomNaiveUsecDeletedAtRecord{}
      |> Ecto.Changeset.change(%{label: "naive_usec"})
      |> Repo.insert!()

    assert {:ok, deleted} = Repo.soft_delete(record, cascade: false)
    assert %NaiveDateTime{microsecond: {_usec, 6}} = deleted.deleted_at

    persisted = Repo.get(CustomNaiveUsecDeletedAtRecord, record.id, with_deleted: true)
    assert %NaiveDateTime{microsecond: {_usec, 6}} = persisted.deleted_at
  end

  test "schema helper rejects unsupported deleted_at types" do
    module_name = unique_module(:InvalidSchemaDeletedAtType)

    assert_raise ArgumentError,
                 ~r/unsupported deleted_at_type :integer/,
                 fn ->
                   Code.compile_string("""
                   defmodule #{inspect(module_name)} do
                     use Ecto.Schema
                     use Lazarus.Schema

                     schema \"invalid_schema_deleted_at_type_records\" do
                       soft_deletes(deleted_at_type: :integer)
                     end
                   end
                   """)
                 end
  end

  test "schema helper requires include_reason to be a boolean" do
    module_name = unique_module(:InvalidSchemaIncludeReason)

    assert_raise ArgumentError,
                 ~r/expected :include_reason to be a boolean/,
                 fn ->
                   Code.compile_string("""
                   defmodule #{inspect(module_name)} do
                     use Ecto.Schema
                     use Lazarus.Schema

                     schema "invalid_schema_include_reason_records" do
                       soft_deletes(include_reason: "false")
                     end
                   end
                   """)
                 end
  end

  test "schema helper turns hard-delete attributes into generated functions" do
    module_name = unique_module(:GeneratedHardDeleteMetadata)

    Code.compile_string("""
    defmodule #{inspect(module_name)} do
      use Ecto.Schema
      use Lazarus.Schema

      @hard_delete_on_cascade [:audit_logs, :event_entries]
      @hard_delete_on_replace [:audit_logs]

      schema "generated_hard_delete_metadata_records" do
        field(:label, :string)
        soft_deletes()
      end
    end
    """)

    assert module_name.__hard_delete_on_cascade__() == [:audit_logs, :event_entries]
    assert module_name.__hard_delete_on_replace__() == [:audit_logs]
  end

  test "migration helper uses the per-call deleted_at type" do
    columns = table_columns(Repo, "custom_naive_deleted_at_records")

    assert columns["deleted_at"] == "timestamp without time zone"
  end

  test "migration helper reads deleted_at_type defaults from repo config" do
    repo = Lazarus.ConfigMigrationRepo
    table_name = unique_table_name("configured_soft_delete_records")
    module_name = build_configured_migration_module(table_name)
    base_config = Application.fetch_env!(:lazarus, repo)

    repo_config =
      Keyword.put(
        base_config,
        :migration_soft_deletes,
        deleted_at_type: :naive_datetime
      )

    Application.put_env(:lazarus, repo, repo_config)

    on_exit(fn ->
      Application.put_env(:lazarus, repo, base_config)
    end)

    ensure_repo_started(repo)

    _ = Ecto.Migrator.up(repo, unique_migration_version(), module_name, log: false)

    columns = table_columns(repo, table_name)

    assert columns["deleted_at"] == "timestamp without time zone"
  end

  test "migration helper rejects unsupported deleted_at types" do
    repo = Lazarus.ConfigMigrationRepo
    module_name = unique_module(:InvalidMigrationDeletedAtType)

    Code.compile_string("""
    defmodule #{inspect(module_name)} do
      use Ecto.Migration
      use Lazarus.Migrations

      def change do
        create table(:invalid_migration_deleted_at_type_records) do
          add(:label, :string)
          soft_deletes(deleted_at_type: :integer)
        end
      end
    end
    """)

    ensure_repo_started(repo)

    assert_raise ArgumentError,
                 ~r/unsupported deleted_at_type :integer/,
                 fn ->
                   Ecto.Migrator.up(
                     repo,
                     unique_migration_version(),
                     module_name,
                     log: false
                   )
                 end
  end

  test "migration helper requires include_reason to be a boolean" do
    repo = Lazarus.ConfigMigrationRepo
    module_name = unique_module(:InvalidMigrationIncludeReason)

    Code.compile_string("""
    defmodule #{inspect(module_name)} do
      use Ecto.Migration
      use Lazarus.Migrations

      def change do
        create table(:invalid_migration_include_reason_records) do
          add(:label, :string)
          soft_deletes(include_reason: "false")
        end
      end
    end
    """)

    ensure_repo_started(repo)

    assert_raise ArgumentError,
                 ~r/expected :include_reason to be a boolean/,
                 fn ->
                   Ecto.Migrator.up(
                     repo,
                     unique_migration_version(),
                     module_name,
                     log: false
                   )
                 end
  end

  defp ensure_repo_started(repo) do
    case repo.start_link() do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  defp build_configured_migration_module(table_name) do
    module_name = unique_module(:ConfiguredSoftDeleteTable)

    Code.compile_string("""
    defmodule #{inspect(module_name)} do
      use Ecto.Migration
      use Lazarus.Migrations

      def change do
        create table(#{inspect(String.to_atom(table_name))}) do
          add(:label, :string)
          soft_deletes()
        end
      end
    end
    """)

    module_name
  end

  defp table_columns(repo, table_name) do
    %{rows: rows} =
      SQL.query!(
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

  defp unique_module(prefix) do
    Module.concat(__MODULE__, :"#{prefix}#{System.unique_integer([:positive])}")
  end

  defp unique_migration_version do
    System.system_time(:microsecond)
  end

  defp unique_table_name(prefix) do
    "#{prefix}_#{System.system_time(:microsecond)}_#{System.unique_integer([:positive])}"
  end
end
