defmodule EctoLazarus.Query do
  @moduledoc """
  Query helpers for filtering soft-deleted rows.
  """

  import Ecto.Query
  alias EctoLazarus.Config

  @doc """
  Recursively applies soft-delete filtering to a query unless
  `with_deleted: true` is given.
  """
  def deep_filter_soft_deleted(%Ecto.Query{} = query, opts) do
    query
    |> maybe_filter_root(opts)
    |> maybe_recurse_from(opts)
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

  defp schema_has_deleted_at?(schema), do: schema_has_field?(schema, deleted_at_field())

  defp schema_has_field?(schema, field) when is_atom(schema) do
    function_exported?(schema, :__schema__, 1) and field in schema.__schema__(:fields)
  end

  defp schema_has_field?(_schema, _field), do: false

  defp deleted_at_field, do: Config.deleted_at_field()
end
