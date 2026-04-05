defmodule Lazarus.TestRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres

  use Lazarus,
    bypass_schemas: [Lazarus.TestSchemas.BypassSchema],
    bypass_tables: ["bypass_only_records"]
end
