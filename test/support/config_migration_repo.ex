defmodule Lazarus.ConfigMigrationRepo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :lazarus,
    adapter: Ecto.Adapters.Postgres
end
