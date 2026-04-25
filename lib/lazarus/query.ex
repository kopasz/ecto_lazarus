defmodule Lazarus.Query do
  @moduledoc """
  Lower-level query helper used to filter soft-deleted rows from reads.

  Most applications will not call this module directly. The same behavior is
  normally reached through `use Lazarus` or `Lazarus.deep_filter_soft_deleted/2`.

  It filters schema-backed query roots and joined sources, and recurses into
  subqueries and query combinations.
  """

  import Ecto.Query
  alias Lazarus.Config

  @doc """
  Recursively applies soft-delete filtering to a query unless
  `with_deleted: true` is given.

  Non-query values are returned unchanged.
  """
  def deep_filter_soft_deleted(%Ecto.Query{} = query, opts) do
    opts = with_derived_raw_sources(opts, query)

    query
    |> filter_root_source(opts)
    |> filter_join_sources(opts)
    |> recurse_from_subquery(opts)
    |> recurse_expr_field(:select, opts)
    |> recurse_expr_field(:distinct, opts)
    |> recurse_expr_list(:wheres, opts)
    |> recurse_expr_list(:havings, opts)
    |> recurse_expr_list(:order_bys, opts)
    |> recurse_expr_list(:group_bys, opts)
    |> recurse_windows(opts)
    |> recurse_with_ctes(opts)
    |> recurse_combination_queries(opts)
  end

  def deep_filter_soft_deleted(other, _opts), do: other

  # Matches unsupported raw root sources like:
  #   from(row in "authors")
  defp filter_root_source(%Ecto.Query{from: %{source: {table, nil}}} = query, opts)
       when is_binary(table) do
    cond do
      opts[:with_deleted] ->
        query

      bypassed_source?({table, nil}, opts) ->
        query

      derived_raw_source?(table, opts) ->
        query

      true ->
        raise_unsupported_raw_source!(:root, table)
    end
  end

  # Matches schema-aware root sources like:
  #   from(author in Author)
  #   from(author in {"authors", Author})
  defp filter_root_source(%Ecto.Query{from: %{source: {_, schema}}} = query, opts)
       when is_atom(schema) do
    cond do
      opts[:with_deleted] ->
        query

      bypassed_source?(query.from.source, opts) ->
        query

      not schema_has_deleted_at?(schema) ->
        query

      true ->
        deleted_at_field = deleted_at_field()
        where(query, [row], is_nil(field(row, ^deleted_at_field)))
    end
  end

  defp filter_root_source(query, _opts), do: query

  defp recurse_from_subquery(
         %Ecto.Query{from: %{source: %Ecto.SubQuery{} = source}} = query,
         opts
       ) do
    %{query | from: %{query.from | source: recurse_subquery(source, opts)}}
  end

  defp recurse_from_subquery(query, _opts), do: query

  defp recurse_expr_list(%Ecto.Query{} = query, field, opts) do
    case Map.get(query, field) do
      exprs when is_list(exprs) and exprs != [] ->
        Map.put(query, field, Enum.map(exprs, &recurse_expr_subqueries(&1, opts)))

      _ ->
        query
    end
  end

  # Covers singular expression containers like `select` and `distinct`.
  defp recurse_expr_field(%Ecto.Query{} = query, field, opts) do
    case Map.get(query, field) do
      nil ->
        query

      expr ->
        Map.put(query, field, recurse_expr_subqueries(expr, opts))
    end
  end

  # Window definitions are stored as named expression structs instead of a
  # plain list field on the query.
  defp recurse_windows(%Ecto.Query{windows: windows} = query, opts)
       when is_list(windows) and windows != [] do
    %{
      query
      | windows:
          Enum.map(windows, fn {name, expr} -> {name, recurse_expr_subqueries(expr, opts)} end)
    }
  end

  defp recurse_windows(query, _opts), do: query

  # CTEs carry full nested queries under `with_ctes.queries`.
  defp recurse_with_ctes(%Ecto.Query{with_ctes: %Ecto.Query.WithExpr{} = with_ctes} = query, opts) do
    new_queries =
      Enum.map(with_ctes.queries, fn
        {name, operation, %Ecto.Query{} = cte_query} ->
          {name, operation, recurse_query(cte_query, opts)}

        other ->
          other
      end)

    %{query | with_ctes: %{with_ctes | queries: new_queries}}
  end

  defp recurse_with_ctes(query, _opts), do: query

  defp recurse_combination_queries(%Ecto.Query{combinations: combinations} = query, opts)
       when is_list(combinations) and combinations != [] do
    new_combinations =
      Enum.map(combinations, fn
        {operation, %Ecto.Query{} = inner_query} ->
          {operation, recurse_query(inner_query, opts)}
      end)

    %{query | combinations: new_combinations}
  end

  defp recurse_combination_queries(query, _opts), do: query

  defp recurse_expr_subqueries(%{subqueries: subqueries} = expr, opts)
       when is_list(subqueries) and subqueries != [] do
    %{expr | subqueries: Enum.map(subqueries, &recurse_subquery(&1, opts))}
  end

  defp recurse_expr_subqueries(expr, _opts), do: expr

  # Joined soft-delete predicates live in `on` so outer joins keep their
  # semantics while hiding soft-deleted joined rows.
  defp filter_join_sources(%Ecto.Query{joins: joins} = query, opts)
       when is_list(joins) and joins != [] do
    initial_schemas = [source_schema(query.from.source)]

    {new_joins, _schemas} =
      joins
      |> Enum.with_index(1)
      |> Enum.map_reduce(initial_schemas, fn {join, join_ix}, schemas ->
        join = recurse_join_source(join, opts)
        schema = resolve_join_schema(join, schemas)
        join = filter_join_source(join, schema, join_ix, opts)
        {join, schemas ++ [schema]}
      end)

    %{query | joins: new_joins}
  end

  defp filter_join_sources(query, _opts), do: query

  defp recurse_join_source(%Ecto.Query.JoinExpr{source: %Ecto.SubQuery{} = source} = join, opts) do
    %{join | source: recurse_subquery(source, opts)}
  end

  defp recurse_join_source(join, _opts), do: join

  defp filter_join_source(join, schema, join_ix, opts) do
    cond do
      opts[:with_deleted] ->
        join

      bypassed_join_source?(join, schema, opts) ->
        join

      unsupported_raw_join_source?(join, opts) ->
        raise_unsupported_raw_source!(:join, join.source)

      true ->
        filter_join_source_without_with_deleted(join, schema, join_ix)
    end
  end

  defp filter_join_source_without_with_deleted(
         %Ecto.Query.JoinExpr{qual: :cross} = join,
         schema,
         join_ix
       ) do
    if schema_has_deleted_at?(schema) do
      join
      |> Map.put(:qual, :inner)
      |> add_soft_delete_predicate_to_join(join_ix)
    else
      join
    end
  end

  defp filter_join_source_without_with_deleted(
         %Ecto.Query.JoinExpr{qual: :cross_lateral} = join,
         _schema,
         _join_ix
       ) do
    # Supported cross_lateral usage is typically subquery-backed and gets
    # filtered via recurse_join_source/2. Direct schema-backed forms are not a
    # reachable PostgreSQL query shape, so we intentionally skip join-level
    # rewriting here.
    join
  end

  defp filter_join_source_without_with_deleted(join, schema, join_ix) do
    if schema_has_deleted_at?(schema) do
      add_soft_delete_predicate_to_join(join, join_ix)
    else
      join
    end
  end

  defp resolve_join_schema(%Ecto.Query.JoinExpr{source: {_, schema}}, _schemas)
       when is_atom(schema),
       do: schema

  defp resolve_join_schema(%Ecto.Query.JoinExpr{assoc: {parent_ix, assoc_name}}, schemas)
       when is_integer(parent_ix) do
    with parent_schema when is_atom(parent_schema) <- Enum.at(schemas, parent_ix),
         true <- function_exported?(parent_schema, :__schema__, 2),
         association when not is_nil(association) <-
           parent_schema.__schema__(:association, assoc_name) do
      association.related
    else
      _ -> nil
    end
  end

  defp resolve_join_schema(_join, _schemas), do: nil

  defp recurse_subquery(%Ecto.SubQuery{query: inner} = subquery, opts) do
    %{subquery | query: recurse_query(inner, opts)}
  end

  defp recurse_query(%Ecto.Query{} = query, opts), do: deep_filter_soft_deleted(query, opts)

  defp add_soft_delete_predicate_to_join(%Ecto.Query.JoinExpr{on: on} = join, join_ix) do
    deleted_at_field = deleted_at_field()

    deleted_at_expr = {{:., [], [{:&, [], [join_ix]}, deleted_at_field]}, [], []}
    predicate = {:is_nil, [], [deleted_at_expr]}

    %{join | on: %{on | expr: {:and, [], [on.expr, predicate]}}}
  end

  defp source_schema({_, schema}) when is_atom(schema), do: schema
  defp source_schema(%Ecto.SubQuery{query: inner}), do: source_schema(inner.from.source)
  defp source_schema(_source), do: nil

  defp bypassed_join_source?(%Ecto.Query.JoinExpr{source: source}, schema, opts) do
    bypassed_source?(source, opts) or bypassed_schema?(schema, opts)
  end

  defp bypassed_source?({table, schema}, opts) when is_binary(table) do
    table in bypass_tables(opts) or bypassed_schema?(schema, opts)
  end

  defp bypassed_source?({_table, schema}, opts), do: bypassed_schema?(schema, opts)
  defp bypassed_source?(_source, _opts), do: false

  defp bypassed_schema?(schema, opts) when is_atom(schema) and not is_nil(schema) do
    schema in bypass_schemas(opts)
  end

  defp bypassed_schema?(_schema, _opts), do: false

  defp bypass_tables(opts), do: Keyword.get(opts, :_lazarus_bypass_tables, [])
  defp bypass_schemas(opts), do: Keyword.get(opts, :_lazarus_bypass_schemas, [])

  defp unsupported_raw_join_source?(%Ecto.Query.JoinExpr{source: {table, nil}}, opts)
       when is_binary(table) do
    not (derived_raw_source?(table, opts) or bypassed_source?({table, nil}, opts))
  end

  defp unsupported_raw_join_source?(_join, _opts), do: false

  defp with_derived_raw_sources(opts, %Ecto.Query{
         with_ctes: %Ecto.Query.WithExpr{queries: queries}
       }) do
    derived_sources =
      Enum.reduce(queries, derived_raw_sources(opts), fn
        {name, _operation, _definition}, acc when is_binary(name) -> MapSet.put(acc, name)
        _other, acc -> acc
      end)

    Keyword.put(opts, :_derived_raw_sources, derived_sources)
  end

  defp with_derived_raw_sources(opts, _query), do: opts

  defp derived_raw_source?(table, opts), do: MapSet.member?(derived_raw_sources(opts), table)

  defp derived_raw_sources(opts) do
    Keyword.get_lazy(opts, :_derived_raw_sources, fn -> MapSet.new() end)
  end

  defp raise_unsupported_raw_source!(:root, table) do
    raise ArgumentError,
          "unsupported raw sources like #{inspect(table)} are not allowed on Lazarus default reads. " <>
            "Use a schema-aware source such as MyApp.Schema or " <>
            "{#{inspect(table)}, MyApp.Schema}, or pass with_deleted: true to bypass Lazarus filtering."
  end

  defp raise_unsupported_raw_source!(:join, {table, nil}) when is_binary(table) do
    raise ArgumentError,
          "unsupported raw join sources like #{inspect(table)} are not allowed on Lazarus default reads. " <>
            "Use a schema-aware source such as MyApp.Schema or " <>
            "{#{inspect(table)}, MyApp.Schema}, or pass with_deleted: true to bypass Lazarus filtering."
  end

  defp schema_has_deleted_at?(schema), do: schema_has_field?(schema, deleted_at_field())

  defp schema_has_field?(schema, field) when is_atom(schema) do
    function_exported?(schema, :__schema__, 1) and field in schema.__schema__(:fields)
  end

  defp schema_has_field?(_schema, _field), do: false

  defp deleted_at_field, do: Config.deleted_at_field()
end
