ExUnit.start()

# Give every test run its own SQLite file so repeated `mix test` invocations
# never inherit schema state or file locks from an earlier run.
run_id =
  "#{System.system_time(:microsecond)}_#{System.unique_integer([:positive, :monotonic])}"

db_dir = Path.join(System.tmp_dir!(), "ecto_lazarus_soft_delete_#{run_id}")
File.mkdir_p!(db_dir)

db_path = Path.join(db_dir, "test.sqlite3")

repo_config = [
  database: db_path,
  log: false,
  stacktrace: true,
  foreign_keys: :on,
  # SQLite will wait briefly for locks instead of failing immediately while
  # the sandbox swaps ownership between processes.
  busy_timeout: 5_000
]

{:ok, _} = Application.ensure_all_started(:ecto_sql)

# Run migrations through a plain repo first. Using the sandboxed repo for this
# can produce intermittent `database is locked` startup noise with SQLite.
Application.put_env(
  :ecto_lazarus,
  EctoLazarus.TestMigrationRepo,
  Keyword.put(repo_config, :pool_size, 1)
)

{:ok, _} = EctoLazarus.TestMigrationRepo.start_link()

# We own the schema inside the test run, so applying the known migrations
# directly is simpler and more predictable than relying on external setup.
Enum.each(
  [{1, EctoLazarus.TestRepo.Migrations.CreateSoftDeleteTables}],
  fn {version, migration} ->
    :ok = Ecto.Migrator.up(EctoLazarus.TestMigrationRepo, version, migration, log: false)
  end
)

EctoLazarus.TestMigrationRepo.stop()

# The real test repo uses SQL Sandbox and a single SQLite connection.
# SQLite allows only one writer at a time, so keeping the pool at 1 avoids
# spurious lock errors while still letting each test run in a transaction.
Application.put_env(
  :ecto_lazarus,
  EctoLazarus.TestRepo,
  repo_config
  |> Keyword.put(:pool, Ecto.Adapters.SQL.Sandbox)
  |> Keyword.put(:pool_size, 1)
)

{:ok, _} = EctoLazarus.TestRepo.start_link()

# Manual mode lets each test opt into its own sandbox owner in DataCase.
Ecto.Adapters.SQL.Sandbox.mode(EctoLazarus.TestRepo, :manual)
