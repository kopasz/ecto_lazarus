defmodule EctoLazarus.TestMigrationRepo do
  @moduledoc false

  # We keep migrations on a dedicated repo so test bootstrapping does not
  # share SQLite connections with the sandboxed test repo.
  use Ecto.Repo,
    otp_app: :ecto_lazarus,
    adapter: Ecto.Adapters.SQLite3
end
