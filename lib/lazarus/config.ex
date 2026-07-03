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

  def validate_query_options!(opts) do
    opts
    |> validate_keyword_options!()
    |> validate_boolean_options!([
      :with_deleted,
      :allow_raw_sql,
      :allow_schema_less_sources
    ])
  end

  def validate_update_options!(opts) do
    opts
    |> validate_keyword_options!()
    |> validate_boolean_options!([
      :with_deleted,
      :allow_raw_sql,
      :allow_schema_less_sources
    ])
  end

  def validate_soft_delete_options!(opts) do
    opts
    |> validate_keyword_options!()
    |> validate_boolean_options!([
      :cascade,
      :reload_after_delete,
      :with_deleted,
      :allow_raw_sql,
      :allow_schema_less_sources
    ])
    |> validate_reason_option!()
    |> validate_positive_integer_option!(:cascade_depth)
    |> validate_atom_list_option!(:skip_associations)
  end

  def validate_schema_options!(opts) do
    opts
    |> validate_keyword_options!()
    |> validate_boolean_options!([:include_reason])
  end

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
    opts = repo_config(repo)
    validate_boolean_options!(opts, [:reload_after_delete])
    Keyword.get(opts, :reload_after_delete, false)
  end

  def reload_after_delete(_repo), do: false

  defp validate_keyword_options!(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      opts
    else
      raise ArgumentError, "expected options to be a keyword list, got: #{inspect(opts)}"
    end
  end

  defp validate_keyword_options!(opts) do
    raise ArgumentError, "expected options to be a keyword list, got: #{inspect(opts)}"
  end

  defp validate_boolean_options!(opts, option_names) do
    Enum.each(option_names, fn option_name ->
      case Keyword.fetch(opts, option_name) do
        {:ok, value} when is_boolean(value) ->
          :ok

        {:ok, value} ->
          raise ArgumentError,
                "expected #{inspect(option_name)} to be a boolean, got: #{inspect(value)}"

        :error ->
          :ok
      end
    end)

    opts
  end

  defp validate_reason_option!(opts) do
    case Keyword.fetch(opts, :reason) do
      {:ok, value} when is_binary(value) or is_nil(value) ->
        opts

      {:ok, value} ->
        raise ArgumentError,
              "expected :reason to be nil or a string, got: #{inspect(value)}"

      :error ->
        opts
    end
  end

  defp validate_positive_integer_option!(opts, option_name) do
    case Keyword.fetch(opts, option_name) do
      {:ok, value} when is_integer(value) and value > 0 ->
        opts

      {:ok, value} ->
        raise ArgumentError,
              "expected #{inspect(option_name)} to be a positive integer, got: #{inspect(value)}"

      :error ->
        opts
    end
  end

  defp validate_atom_list_option!(opts, option_name) do
    case Keyword.fetch(opts, option_name) do
      {:ok, value} when is_list(value) ->
        if Enum.all?(value, &is_atom/1) do
          opts
        else
          raise_invalid_atom_list!(option_name, value)
        end

      {:ok, value} ->
        raise_invalid_atom_list!(option_name, value)

      :error ->
        opts
    end
  end

  defp raise_invalid_atom_list!(option_name, value) do
    raise ArgumentError,
          "expected #{inspect(option_name)} to be a list of atoms, got: #{inspect(value)}"
  end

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
