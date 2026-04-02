ExUnit.start()

{:ok, _} = Application.ensure_all_started(:ecto_sql)
{:ok, _} = Application.ensure_all_started(:postgrex)
{:ok, _pid} = Lazarus.TestRepo.start_link()

_ =
  Ecto.Migrator.up(Lazarus.TestRepo, 1, Lazarus.TestRepo.Migrations.CreateSoftDeleteTables,
    log: false
  )

# Manual mode lets each test opt into its own sandbox owner in DataCase.
Ecto.Adapters.SQL.Sandbox.mode(Lazarus.TestRepo, :manual)
