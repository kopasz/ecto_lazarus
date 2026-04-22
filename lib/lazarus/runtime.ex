defmodule Lazarus.Runtime do
  @moduledoc """
  Lower-level soft-delete operations that accept an explicit Repo module.

  These functions power the Repo API injected by `use Lazarus`, but can also be
  called directly when you want Lazarus behavior without going through
  Repo-injected functions.

  Most applications should use the functions injected into their Repo or the
  delegators on `Lazarus`. This module is mainly useful in tests, helper
  modules, or advanced integrations.

  ## Common options

    * `:reason` - persists a deletion reason when the schema includes the field
    * `:cascade` - cascades through eligible associations when true
    * `:reload_after_delete` - reloads the soft-deleted struct from the database
      when true
    * `:skip_associations` - skips selected association fields during cascade
    * `:cascade_depth` - caps recursive cascade depth

  Cascading requires a schema-backed query root because association metadata is
  read from the Ecto schema definitions. For the behavior of cascades and
  `on_replace`, see the "Cascade Soft-Deletes" and "Assoc Replace" guides.
  """

  import Ecto.Query
  alias Lazarus.Config

  @lazarus_option_keys [
    :reason,
    :cascade,
    :reload_after_delete,
    :skip_associations,
    :cascade_depth,
    :with_deleted,
    :_visited,
    :_lazarus_soft_delete_set
  ]

  @doc """
  Soft-deletes a single Ecto schema struct or changeset by setting its
  deleted-at field.

  Options:
    * `:reason` - sets the deletion-reason field when the schema supports it
    * `:cascade` - cascades to associations when true (default: `true`)
    * `:reload_after_delete` - loads the soft-deleted struct from the database on
      success (default: repo config `:reload_after_delete`, then `false`). The
      default in-memory return avoids an additional database call and is faster,
      but may be less accurate than a fresh load; associations on the returned
      struct are reset to `Ecto.Association.NotLoaded`. Loading after deletion
      is more accurate, but costs one additional database call.
    * `:cascade_depth` - max cascade depth (default: `10`)
    * `:skip_associations` - associations to skip when cascading

  Returns `{:ok, struct}` on success. By default Lazarus returns an updated
  in-memory struct with associations reset to `Ecto.Association.NotLoaded`;
  when `reload_after_delete: true` is enabled per-call or via repo config, it
  reloads the row instead. Returns `{:error, :not_found}` when the row is
  already soft-deleted or no longer exists.
  """
  def soft_delete(repo, struct_or_changeset, opts \\ []) do
    struct =
      case struct_or_changeset do
        %Ecto.Changeset{data: data} -> data
        data -> data
      end

    schema = struct.__struct__
    pk_field = pk_field!(schema)
    id = Map.fetch!(struct, pk_field)
    query = from(row in schema, where: field(row, ^pk_field) == ^id)
    opts = put_struct_prefix(opts, struct)
    set = soft_delete_set(schema, opts)
    update_opts = Keyword.put(opts, :_lazarus_soft_delete_set, {schema, set})

    case soft_delete_all(repo, query, update_opts) do
      {1, nil} ->
        {:ok, maybe_load_soft_deleted_struct(repo, struct, schema, id, set, opts)}

      {0, nil} ->
        {:error, :not_found}
    end
  end

  @doc """
  Soft-deletes a single struct or changeset and raises on failure.

  ## Returns

    * the deleted struct on success

  ## Options

  Accepts the same options as `soft_delete/3`.

  ## Raises

    * `ArgumentError` when the row was already soft-deleted or no longer
      exists
  """
  def soft_delete!(repo, struct, opts \\ []) do
    case soft_delete(repo, struct, opts) do
      {:ok, soft_deleted_struct} ->
        soft_deleted_struct

      {:error, :not_found} ->
        raise ArgumentError, "cannot soft-delete an already deleted record"
    end
  end

  @doc """
  Soft-deletes all records matching the given query.

  ## Returns

    * `{count, nil}` when the query does not include a `select`
    * `{count, returned}` when the query includes a `select`, matching the
      usual Ecto bulk-update return shape

  ## Options

    * `:reason` - string reason persisted to `deletion_reason` when the schema
      includes that field
    * `:cascade` - boolean controlling whether eligible associations are
      cascaded (accepted values: `true`, `false`; default: `true`)
    * `:skip_associations` - list of association field names to skip during
      cascading, such as `[:comments, :ratings]`
    * `:cascade_depth` - non-negative integer recursion cap for cascading
      (default: `10`; values less than or equal to `0` raise when cascading is
      enabled)

  ## Query Requirements

  With `cascade: true`, the query root must be schema-backed. Raw-table and
  subquery roots are rejected for soft-delete writes.
  """
  def soft_delete_all(repo, queryable, opts \\ []) do
    if Keyword.get(opts, :cascade, true) do
      soft_delete_all_with_cascade(repo, queryable, opts)
    else
      soft_delete_all_without_cascade(repo, queryable, opts)
    end
  end

  defp soft_delete_all_without_cascade(repo, queryable, opts) do
    query = Ecto.Queryable.to_query(queryable)
    schema = ensure_schema_aware_root_source!(query, "soft_delete_all/3")
    deleted_at_field = deleted_at_field()
    set = soft_delete_set(schema, opts)

    query
    |> where([row], is_nil(field(row, ^deleted_at_field)))
    |> repo.update_all([set: set], repo_opts(opts))
  end

  defp soft_delete_all_with_cascade(repo, queryable, opts) do
    query = Ecto.Queryable.to_query(queryable)
    schema = ensure_schema_aware_root_source!(query, "soft_delete_all/3")

    depth = Keyword.get(opts, :cascade_depth, 10)
    visited = Keyword.get(opts, :_visited, MapSet.new())
    skip = Keyword.get(opts, :skip_associations, [])

    if depth <= 0 do
      raise RuntimeError, "cascade depth limit reached (possible circular reference)"
    end

    if MapSet.member?(visited, schema) do
      {0, nil}
    else
      visited = MapSet.put(visited, schema)
      active_query = active_only_query(query)
      associations = get_cascade_associations(schema, skip)

      for association <- associations do
        cascade_to_association(repo, active_query, association, opts, depth, visited)
      end

      soft_delete_all_without_cascade(repo, active_query, opts)
    end
  end

  defp active_only_query(query) do
    deleted_at_field = deleted_at_field()

    where(query, [row], is_nil(field(row, ^deleted_at_field)))
  end

  defp get_cascade_associations(schema, skip) do
    schema.__schema__(:associations)
    |> Enum.map(&schema.__schema__(:association, &1))
    |> Enum.filter(fn association ->
      association.relationship in [:child, :one] and
        association.field not in skip and
        should_cascade?(association)
    end)
  end

  defp should_cascade?(association) do
    case Map.get(association, :on_delete) do
      :delete_all -> true
      _ -> false
    end
  end

  defp should_hard_delete_cascade?(schema, association_field) do
    if function_exported?(schema, :__hard_delete_on_cascade__, 0) do
      association_field in schema.__hard_delete_on_cascade__()
    else
      false
    end
  end

  defp cascade_to_association(repo, parent_query, association, opts, depth, visited) do
    owner_schema = root_schema(parent_query)
    related_schema = association.related
    parent_key = association.owner_key
    foreign_key = association.related_key

    related_query =
      from(row in related_schema,
        where:
          field(row, ^foreign_key) in subquery(
            from(parent in parent_query, select: field(parent, ^parent_key))
          )
      )

    if should_hard_delete_cascade?(owner_schema, association.field) do
      repo.hard_delete_all(related_query, repo_opts(opts))
    else
      cascade_opts =
        opts
        |> Keyword.put(:cascade_depth, depth - 1)
        |> Keyword.put(:_visited, cascade_visited(visited, owner_schema, related_schema))

      if self_referential_association?(owner_schema, related_schema) and
           not active_rows_exist?(repo, related_query, opts) do
        {0, nil}
      else
        soft_delete_all_with_cascade(repo, related_query, cascade_opts)
      end
    end
  end

  defp cascade_visited(visited, schema, schema), do: MapSet.delete(visited, schema)
  defp cascade_visited(visited, _owner_schema, _related_schema), do: visited

  defp self_referential_association?(schema, schema), do: true
  defp self_referential_association?(_owner_schema, _related_schema), do: false

  defp active_rows_exist?(repo, query, opts) do
    query
    |> active_only_query()
    |> repo.exists?(repo_opts(opts))
  end

  defp pk_field!(schema) when is_atom(schema) and not is_nil(schema) do
    case schema.__schema__(:primary_key) do
      [field] -> field
      [] -> raise ArgumentError, "schema #{inspect(schema)} has no primary key"
      many -> raise ArgumentError, "composite primary keys (#{inspect(many)}) are not supported"
    end
  end

  defp ensure_schema_aware_root_source!(%Ecto.Query{from: %{source: {_, schema}}}, _operation)
       when is_atom(schema) and not is_nil(schema) do
    schema
  end

  defp ensure_schema_aware_root_source!(%Ecto.Query{from: %{source: {table, nil}}}, operation)
       when is_binary(table) do
    raise ArgumentError,
          "#{operation} requires a schema-aware source (MyApp.Schema or {#{inspect(table)}, MyApp.Schema}), " <>
            "got unsupported raw source #{inspect(table)}"
  end

  defp ensure_schema_aware_root_source!(%Ecto.Query{from: %{source: %Ecto.SubQuery{}}}, operation) do
    raise ArgumentError,
          "#{operation} does not support subquery roots. Ecto update_all cannot target " <>
            "`from(row in subquery(...))`. Use a schema-aware source as the query root " <>
            "and move the subquery into a where/join clause instead."
  end

  defp ensure_schema_aware_root_source!(%Ecto.Query{} = query, operation) do
    raise ArgumentError,
          "#{operation} requires a schema-aware source (MyApp.Schema or {\"table\", MyApp.Schema}), " <>
            "got query root #{inspect(query.from.source)}"
  end

  defp root_schema(%Ecto.Query{from: %{source: {_, schema}}}) when is_atom(schema), do: schema

  defp schema_has_deletion_reason?(schema), do: schema_has_field?(schema, deletion_reason_field())

  defp maybe_load_soft_deleted_struct(repo, struct, schema, id, set, opts) do
    if Keyword.get(opts, :reload_after_delete, Config.reload_after_delete(repo)) do
      repo.get!(schema, id, Keyword.put(repo_opts(opts), :with_deleted, true))
    else
      struct
      |> struct(Map.new(set))
      |> unload_associations(schema)
    end
  end

  defp unload_associations(struct, schema) do
    schema.__schema__(:associations)
    |> Enum.reduce(struct, fn field, struct ->
      association = schema.__schema__(:association, field)

      not_loaded = %Ecto.Association.NotLoaded{
        __field__: field,
        __owner__: schema,
        __cardinality__: association.cardinality
      }

      struct(struct, %{field => not_loaded})
    end)
  end

  defp soft_delete_set(schema, opts) do
    case Keyword.get(opts, :_lazarus_soft_delete_set) do
      {^schema, set} ->
        set

      _ ->
        build_soft_delete_set(schema, opts)
    end
  end

  defp put_struct_prefix(opts, %{__meta__: %{prefix: prefix}})
       when not is_nil(prefix) do
    if Keyword.has_key?(opts, :prefix) do
      opts
    else
      Keyword.put(opts, :prefix, prefix)
    end
  end

  defp put_struct_prefix(opts, _struct), do: opts

  defp repo_opts(opts), do: Keyword.drop(opts, @lazarus_option_keys)

  defp build_soft_delete_set(schema, opts) do
    reason = Keyword.get(opts, :reason)
    deleted_at = deleted_at_value(schema)

    if is_binary(reason) and schema_has_deletion_reason?(schema) do
      [{deleted_at_field(), deleted_at}, {deletion_reason_field(), reason}]
    else
      [{deleted_at_field(), deleted_at}]
    end
  end

  defp schema_has_field?(schema, field) when is_atom(schema) do
    function_exported?(schema, :__schema__, 1) and field in schema.__schema__(:fields)
  end

  defp deleted_at_value(schema), do: Config.deleted_at_value_for_schema!(schema)
  defp deleted_at_field, do: Config.deleted_at_field()
  defp deletion_reason_field, do: Config.deletion_reason_field()
end
