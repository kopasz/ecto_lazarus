defmodule EctoLazarus.TestRepo do
  use Ecto.Repo,
    otp_app: :ecto_lazarus,
    adapter: Ecto.Adapters.SQLite3

  use EctoLazarus,
    bypass_schemas: [EctoLazarus.TestSchemas.BypassSchema],
    bypass_tables: ["bypass_only_records"]
end
