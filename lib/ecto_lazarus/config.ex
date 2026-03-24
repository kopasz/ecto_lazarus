defmodule EctoLazarus.Config do
  @moduledoc false

  @deleted_at_field :deleted_at
  @deletion_reason_field :deletion_reason

  def deleted_at_field, do: @deleted_at_field
  def deletion_reason_field, do: @deletion_reason_field

  def migration_soft_deletes(nil), do: []

  def migration_soft_deletes(repo) when is_atom(repo) do
    repo
    |> repo_config()
    |> Keyword.get(:migration_soft_deletes, [])
  end

  def migration_soft_deletes(_repo), do: []

  defp repo_config(repo) do
    if function_exported?(repo, :config, 0) do
      repo.config()
    else
      []
    end
  end
end
