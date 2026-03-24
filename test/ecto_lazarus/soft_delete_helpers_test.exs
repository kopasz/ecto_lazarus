defmodule EctoLazarus.SoftDeleteHelpersTest do
  use EctoLazarus.DataCase, async: false

  alias EctoLazarus.TestSchemas.CustomDeletedAtTypeRecord

  test "schema helper uses the configured deleted_at type and fixed reason type" do
    assert CustomDeletedAtTypeRecord.__schema__(:type, :deleted_at) == :integer
    assert CustomDeletedAtTypeRecord.__schema__(:type, :deletion_reason) == :string
  end

  test "migration helper uses the configured deleted_at type and fixed reason column type" do
    %{rows: rows} =
      Ecto.Adapters.SQL.query!(Repo, "PRAGMA table_info('custom_deleted_at_type_records')", [])

    columns =
      Map.new(rows, fn [_cid, name, type, _notnull, _default, _pk] ->
        {name, type}
      end)

    assert columns["deleted_at"] == "INTEGER"
    assert columns["deletion_reason"] == "TEXT"
  end
end
