defmodule Lazarus.NoConfigRepo do
  @moduledoc false
end

defmodule Lazarus.InvalidReloadConfigRepo do
  @moduledoc false

  def config, do: [reload_after_delete: "false"]
end

defmodule Lazarus.UtcDeletedAtSchema do
  @moduledoc false

  use Ecto.Schema

  schema "utc_deleted_at_schemas" do
    field(:deleted_at, :utc_datetime)
  end
end

defmodule Lazarus.NaiveUsecDeletedAtSchema do
  @moduledoc false

  use Ecto.Schema

  schema "naive_usec_deleted_at_schemas" do
    field(:deleted_at, :naive_datetime_usec)
  end
end

defmodule Lazarus.MissingDeletedAtSchema do
  @moduledoc false

  use Ecto.Schema

  schema "missing_deleted_at_schemas" do
    field(:label, :string)
  end
end

defmodule Lazarus.ConfigTest do
  use ExUnit.Case, async: true

  alias Lazarus.Config

  test "supported_deleted_at_types enumerates the allowed runtime types" do
    assert Config.supported_deleted_at_types() == [
             :utc_datetime,
             :utc_datetime_usec,
             :naive_datetime,
             :naive_datetime_usec
           ]
  end

  test "deleted_at_value_for_schema! matches the schema field precision" do
    assert %DateTime{microsecond: {0, 0}} =
             Config.deleted_at_value_for_schema!(Lazarus.UtcDeletedAtSchema)

    assert %NaiveDateTime{microsecond: {_usec, 6}} =
             Config.deleted_at_value_for_schema!(Lazarus.NaiveUsecDeletedAtSchema)
  end

  test "deleted_at_value_for_schema! raises for non-schemas and missing deleted_at fields" do
    assert_raise ArgumentError,
                 ~r/expected schema module with __schema__\/2/,
                 fn ->
                   Config.deleted_at_value_for_schema!(Lazarus.NoConfigRepo)
                 end

    assert_raise ArgumentError,
                 ~r/does not define :deleted_at/,
                 fn ->
                   Config.deleted_at_value_for_schema!(Lazarus.MissingDeletedAtSchema)
                 end
  end

  test "query and update options require strict booleans" do
    valid_opts = [
      with_deleted: false,
      allow_raw_sql: true,
      allow_schema_less_sources: false
    ]

    assert Config.validate_query_options!(valid_opts) == valid_opts
    assert Config.validate_update_options!(valid_opts) == valid_opts

    for option_name <- [:with_deleted, :allow_raw_sql, :allow_schema_less_sources] do
      invalid_opts = [{option_name, "false"}]

      assert_raise ArgumentError,
                   Regex.compile!("expected #{inspect(option_name)} to be a boolean"),
                   fn ->
                     Config.validate_query_options!(invalid_opts)
                   end
    end
  end

  test "soft-delete options validate their documented value types" do
    valid_opts = [
      reason: "cleanup",
      cascade: true,
      reload_after_delete: false,
      cascade_depth: 3,
      skip_associations: [:comments]
    ]

    assert Config.validate_soft_delete_options!(valid_opts) == valid_opts
    assert Config.validate_soft_delete_options!(reason: nil) == [reason: nil]

    invalid_options = [
      {[reason: 123], ~r/expected :reason to be nil or a string/},
      {[cascade: "false"], ~r/expected :cascade to be a boolean/},
      {[reload_after_delete: :yes], ~r/expected :reload_after_delete to be a boolean/},
      {[cascade_depth: 0], ~r/expected :cascade_depth to be a positive integer/},
      {[cascade_depth: 1.5], ~r/expected :cascade_depth to be a positive integer/},
      {[skip_associations: [:comments, "ratings"]],
       ~r/expected :skip_associations to be a list of atoms/},
      {[skip_associations: nil], ~r/expected :skip_associations to be a list of atoms/}
    ]

    for {opts, message} <- invalid_options do
      assert_raise ArgumentError, message, fn ->
        Config.validate_soft_delete_options!(opts)
      end
    end
  end

  test "schema options require a boolean include_reason value" do
    assert Config.validate_schema_options!(include_reason: false) == [include_reason: false]

    assert_raise ArgumentError, ~r/expected :include_reason to be a boolean/, fn ->
      Config.validate_schema_options!(include_reason: "false")
    end
  end

  test "repo reload_after_delete config requires a boolean value" do
    assert_raise ArgumentError, ~r/expected :reload_after_delete to be a boolean/, fn ->
      Config.reload_after_delete(Lazarus.InvalidReloadConfigRepo)
    end
  end

  test "option validators require keyword lists" do
    assert_raise ArgumentError, ~r/expected options to be a keyword list/, fn ->
      Config.validate_query_options!(%{with_deleted: true})
    end

    assert_raise ArgumentError, ~r/expected options to be a keyword list/, fn ->
      Config.validate_soft_delete_options!([true])
    end
  end
end
