defmodule EctoLazarus.MixProject do
  use Mix.Project

  def project do
    [
      app: :ecto_lazarus,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      description: description(),
      package: package(),
      docs: [
        main: "readme",
        extras: ["README.md"]
      ],
      deps: deps()
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp description do
    "A safe soft-delete library for Elixir that enforces explicit soft and hard delete paths."
  end

  defp package do
    [
      licenses: ["MIT"]
    ]
  end

  defp deps do
    [
      {:ecto, "~> 3.13"},
      {:ecto_sql, "~> 3.13", only: :test},
      {:ecto_sqlite3, "~> 0.22", only: :test},
      {:ex_doc, "~> 0.38", only: :dev, runtime: false}
    ]
  end
end
