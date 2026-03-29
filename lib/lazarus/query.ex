defmodule Lazarus.Query do
  @moduledoc """
  Query helpers for filtering soft-deleted rows.
  """

  import Ecto.Query
  alias Lazarus.Config

  @doc """
  Recursively applies soft-delete filtering to a query unless
  `with_deleted: true` is given.
  """
  def deep_filter_soft_deleted(%Ecto.Query{} = query, opts) do
    query
    |> maybe_filter_root(opts)
    |> maybe_recurse_from(opts)
    |> maybe_filter_joins(opts)
    |> maybe_recurse_wheres(opts)
    |> maybe_recurse_unions(opts)
  end

  def deep_filter_soft_deleted(other, _opts), do: other

  defp maybe_filter_root(%Ecto.Query{from: %{source: {_, schema}}} = query, opts)
       when is_atom(schema) do
    cond do
      opts[:with_deleted] ->
        query

      not schema_has_deleted_at?(schema) ->
        query

      true ->
        deleted_at_field = deleted_at_field()
        where(query, [row], is_nil(field(row, ^deleted_at_field)))
    end
  end

  defp maybe_filter_root(query, _opts), do: query

  defp maybe_recurse_from(
         %Ecto.Query{from: %{source: %Ecto.SubQuery{query: inner}}} = query,
         opts
       ) do
    put_in(query.from.source.query, deep_filter_soft_deleted(inner, opts))
  end

  defp maybe_recurse_from(query, _opts), do: query

  defp maybe_filter_joins(%Ecto.Query{joins: joins} = query, opts)
       when is_list(joins) and joins != [] do
    initial_schemas = [source_schema(query.from.source)]

    {new_joins, _schemas} =
      joins
      |> Enum.with_index(1)
      |> Enum.map_reduce(initial_schemas, fn {join, join_ix}, schemas ->
        join = maybe_recurse_join_source(join, opts)
        schema = join_schema(join, schemas)
        join = maybe_filter_join(join, schema, join_ix, opts)
        {join, schemas ++ [schema]}
      end)

    %{query | joins: new_joins}
  end

  defp maybe_filter_joins(query, _opts), do: query

  defp maybe_recurse_join_source(
         %Ecto.Query.JoinExpr{source: %Ecto.SubQuery{query: inner}} = join,
         opts
       ) do
    put_in(join.source.query, deep_filter_soft_deleted(inner, opts))
  end

  defp maybe_recurse_join_source(join, _opts), do: join

  defp maybe_filter_join(join, schema, join_ix, opts) do
    if opts[:with_deleted] do
      join
    else
      maybe_filter_join_without_with_deleted(join, schema, join_ix)
    end
  end

  defp maybe_filter_join_without_with_deleted(
         %Ecto.Query.JoinExpr{qual: qual} = join,
         _schema,
         _join_ix
       )
       when qual in [:cross, :cross_lateral],
       do: join

  defp maybe_filter_join_without_with_deleted(join, schema, join_ix) do
    if schema_has_deleted_at?(schema) do
      add_soft_delete_predicate_to_join(join, join_ix)
    else
      join
    end
  end

  defp add_soft_delete_predicate_to_join(%Ecto.Query.JoinExpr{on: on} = join, join_ix) do
    deleted_at_field = deleted_at_field()

    deleted_at_expr = {{:., [], [{:&, [], [join_ix]}, deleted_at_field]}, [], []}
    predicate = {:is_nil, [], [deleted_at_expr]}

    %{join | on: %{on | expr: {:and, [], [on.expr, predicate]}}}
  end

  defp join_schema(%Ecto.Query.JoinExpr{source: {_, schema}}, _schemas) when is_atom(schema),
    do: schema

  defp join_schema(%Ecto.Query.JoinExpr{assoc: {parent_ix, assoc_name}}, schemas)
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

  defp join_schema(_join, _schemas), do: nil

  defp maybe_recurse_wheres(%Ecto.Query{wheres: wheres} = query, opts)
       when is_list(wheres) and wheres != [] do
    new_wheres =
      Enum.map(wheres, fn
        %Ecto.Query.BooleanExpr{subqueries: subqueries} = expr
        when is_list(subqueries) and subqueries != [] ->
          new_subqueries =
            Enum.map(subqueries, fn
              %Ecto.SubQuery{query: inner} = subquery ->
                %{subquery | query: deep_filter_soft_deleted(inner, opts)}
            end)

          %{expr | subqueries: new_subqueries}

        expr ->
          expr
      end)

    %{query | wheres: new_wheres}
  end

  defp maybe_recurse_wheres(query, _opts), do: query

  defp maybe_recurse_unions(%Ecto.Query{combinations: combinations} = query, opts)
       when is_list(combinations) and combinations != [] do
    new_combinations =
      Enum.map(combinations, fn
        {operation, %Ecto.Query{} = inner_query} ->
          {operation, deep_filter_soft_deleted(inner_query, opts)}
      end)

    %{query | combinations: new_combinations}
  end

  defp maybe_recurse_unions(query, _opts), do: query

  defp source_schema({_, schema}) when is_atom(schema), do: schema
  defp source_schema(%Ecto.SubQuery{query: inner}), do: source_schema(inner.from.source)
  defp source_schema(_source), do: nil

  defp schema_has_deleted_at?(schema), do: schema_has_field?(schema, deleted_at_field())

  defp schema_has_field?(schema, field) when is_atom(schema) do
    function_exported?(schema, :__schema__, 1) and field in schema.__schema__(:fields)
  end

  defp schema_has_field?(_schema, _field), do: false

  defp deleted_at_field, do: Config.deleted_at_field()
end
