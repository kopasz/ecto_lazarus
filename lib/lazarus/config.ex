defmodule Lazarus.Config do
  @moduledoc false

  @deleted_at_field :deleted_at
  @deletion_reason_field :deletion_reason
  @supported_deleted_at_types [
    :utc_datetime,
    :utc_datetime_usec,
    :naive_datetime,
    :naive_datetime_usec
  ]

  def deleted_at_field, do: @deleted_at_field
  def deletion_reason_field, do: @deletion_reason_field
  def supported_deleted_at_types, do: @supported_deleted_at_types

  def validate_deleted_at_type!(deleted_at_type)

  def validate_deleted_at_type!(deleted_at_type)
      when deleted_at_type in @supported_deleted_at_types,
      do: deleted_at_type

  def validate_deleted_at_type!(deleted_at_type) do
    raise ArgumentError,
          "unsupported deleted_at_type #{inspect(deleted_at_type)}. Expected one of: #{inspect(@supported_deleted_at_types)}"
  end

  def deleted_at_value_for_schema!(schema) when is_atom(schema) do
    schema
    |> deleted_at_type_for_schema!()
    |> deleted_at_value_for_type!()
  end

  def migration_soft_deletes(repo) when is_atom(repo) do
    repo
    |> repo_config()
    |> Keyword.get(:migration_soft_deletes, [])
  end

  def migration_soft_deletes(_repo), do: []

  def reload_after_delete(repo) when is_atom(repo) do
    repo
    |> repo_config()
    |> Keyword.get(:reload_after_delete, false)
  end

  def reload_after_delete(_repo), do: false

  defp repo_config(repo) do
    if function_exported?(repo, :config, 0) do
      repo.config()
    else
      []
    end
  end

  defp deleted_at_type_for_schema!(schema) do
    deleted_at_field = deleted_at_field()

    unless function_exported?(schema, :__schema__, 2) do
      raise ArgumentError, "expected schema module with __schema__/2, got: #{inspect(schema)}"
    end

    case schema.__schema__(:type, deleted_at_field) do
      nil ->
        raise ArgumentError,
              "schema #{inspect(schema)} does not define #{inspect(deleted_at_field)}"

      deleted_at_type ->
        validate_deleted_at_type!(deleted_at_type)
    end
  end

  defp deleted_at_value_for_type!(deleted_at_type) do
    case deleted_at_type do
      :utc_datetime -> DateTime.utc_now() |> DateTime.truncate(:second)
      :utc_datetime_usec -> DateTime.utc_now()
      :naive_datetime -> NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
      :naive_datetime_usec -> NaiveDateTime.utc_now()
    end
  end
end
