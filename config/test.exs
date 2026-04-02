import Config

base_repo_config = [
  username: "postgres",
  password: "postgres",
  hostname: "127.0.0.1",
  port: 5432,
  log: false,
  stacktrace: true
]

config :lazarus,
  ecto_repos: [Lazarus.TestRepo, Lazarus.ConfigMigrationRepo]

config :lazarus,
       Lazarus.TestRepo,
       base_repo_config ++
         [
           database: "lazarus_test",
           pool: Ecto.Adapters.SQL.Sandbox,
           pool_size: 10
         ]

config :lazarus,
       Lazarus.ConfigMigrationRepo,
       base_repo_config ++
         [
           database: "lazarus_config_migration_test",
           pool_size: 2
         ]
