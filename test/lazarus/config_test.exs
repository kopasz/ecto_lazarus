defmodule Lazarus.NoConfigRepo do
  @moduledoc false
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
end
