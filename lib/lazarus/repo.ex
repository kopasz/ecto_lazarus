defmodule Lazarus.Repo do
  @moduledoc """
  Repo integration for `Lazarus`.

  This module is usually used indirectly via `use Lazarus`.
  """

  @doc """
  Safely extends `prepare_query/3` after `Lazarus` has injected its
  read-side soft-delete filtering.
  """
  defmacro extend_prepare_query(do: block) do
    quote do
      defoverridable prepare_query: 3

      @impl true
      def prepare_query(op, queryable, opts) do
        {query, opts} = super(op, queryable, opts)
        unquote(block)
      end
    end
  end

  defmacro __using__(opts \\ []) do
    allow_override? = Keyword.get(opts, :allow_prepare_query_override, false)
    bypass_tables = Keyword.get(opts, :bypass_tables, [])
    bypass_schemas = Keyword.get(opts, :bypass_schemas, [])
    deleted_at_field = Lazarus.Config.deleted_at_field()

    # credo:disable-for-next-line Credo.Check.Refactor.LongQuoteBlocks
    quote do
      @bypass_schemas unquote(bypass_schemas)
      @bypass_tables unquote(bypass_tables)

      @bypassed_ecto_modules [
        Ecto.Association.Has,
        Ecto.Association.BelongsTo,
        Ecto.Association.ManyToMany
      ]

      @doc "Soft-deletes a single struct by setting the deleted-at field."
      def soft_delete(struct, opts \\ []) do
        Lazarus.Runtime.soft_delete(__MODULE__, struct, opts)
      end

      @doc "Soft-deletes a single struct by setting the deleted-at field (bang version)."
      def soft_delete!(struct, opts \\ []) do
        Lazarus.Runtime.soft_delete!(__MODULE__, struct, opts)
      end

      @doc "Soft-deletes a list of structs by setting the deleted-at field."
      def soft_delete_list(structs, opts \\ []) do
        Lazarus.Runtime.soft_delete_list(__MODULE__, structs, opts)
      end

      @doc "Soft-deletes all rows matching a query by setting the deleted-at field."
      def soft_delete_all(queryable, opts \\ []) do
        Lazarus.Runtime.soft_delete_all(__MODULE__, queryable, opts)
      end

      defoverridable delete: 1, delete: 2, delete!: 1, delete!: 2, delete_all: 1, delete_all: 2

      @doc false
      @deprecated "Repo.delete/1 is disabled. Use Repo.soft_delete/1 or Repo.hard_delete/2."
      def delete(struct_or_changeset) do
        if __bypass_soft_delete__(struct_or_changeset) do
          super(struct_or_changeset)
        else
          raise ArgumentError,
                "Repo.delete/1 is disabled. Use Repo.soft_delete/1 or Repo.hard_delete/2."
        end
      end

      @impl true
      @deprecated "Repo.delete/2 is disabled. Use Repo.soft_delete/1 or Repo.hard_delete/2."
      def delete(struct_or_changeset, opts) do
        cond do
          __bypass_soft_delete__(struct_or_changeset) ->
            super(struct_or_changeset, opts)

          Keyword.get(opts, :__hard_delete__, false) ->
            super(struct_or_changeset, Keyword.delete(opts, :__hard_delete__))

          __from_ecto_association__() ->
            case __should_hard_delete_on_replace__(struct_or_changeset) or
                   not __supports_soft_delete__(struct_or_changeset) do
              true ->
                super(struct_or_changeset, opts)

              false ->
                reason = __get_association_deletion_reason__(struct_or_changeset)
                opts_with_reason = Keyword.put(opts, :reason, reason)
                soft_delete(struct_or_changeset, opts_with_reason)
            end

          true ->
            raise ArgumentError,
                  "Repo.delete/2 is disabled. Use Repo.soft_delete/1 or Repo.hard_delete/2."
        end
      end

      @doc false
      @deprecated "Repo.delete!/1 is disabled. Use Repo.soft_delete!/1 or Repo.hard_delete!/2."
      def delete!(struct_or_changeset) do
        if __bypass_soft_delete__(struct_or_changeset) do
          super(struct_or_changeset)
        else
          raise ArgumentError,
                "Repo.delete!/1 is disabled. Use Repo.soft_delete!/1 or Repo.hard_delete!/2."
        end
      end

      @impl true
      @deprecated "Repo.delete!/2 is disabled. Use Repo.soft_delete!/1 or Repo.hard_delete!/2."
      def delete!(struct_or_changeset, opts) do
        cond do
          __bypass_soft_delete__(struct_or_changeset) ->
            super(struct_or_changeset, opts)

          Keyword.get(opts, :__hard_delete__, false) ->
            super(struct_or_changeset, Keyword.delete(opts, :__hard_delete__))

          __from_ecto_association__() ->
            case __should_hard_delete_on_replace__(struct_or_changeset) or
                   not __supports_soft_delete__(struct_or_changeset) do
              true ->
                super(struct_or_changeset, opts)

              false ->
                reason = __get_association_deletion_reason__(struct_or_changeset)
                opts_with_reason = Keyword.put(opts, :reason, reason)
                soft_delete!(struct_or_changeset, opts_with_reason)
            end

          true ->
            raise ArgumentError,
                  "Repo.delete!/2 is disabled. Use Repo.soft_delete!/1 or Repo.hard_delete!/2."
        end
      end

      @doc false
      @deprecated "Repo.delete_all/1 is disabled. Use Repo.soft_delete_all/1 or Repo.hard_delete_all/2."
      def delete_all(queryable) do
        if __bypass_soft_delete__(queryable) do
          super(queryable)
        else
          raise ArgumentError,
                "Repo.delete_all/1 is disabled. Use Repo.soft_delete_all/1 or Repo.hard_delete_all/2."
        end
      end

      @impl true
      @deprecated "Repo.delete_all/2 is disabled. Use Repo.soft_delete_all/1 or Repo.hard_delete_all/2."
      def delete_all(queryable, opts) do
        cond do
          __bypass_soft_delete__(queryable) ->
            super(queryable, opts)

          Keyword.get(opts, :__hard_delete__, false) ->
            super(queryable, Keyword.delete(opts, :__hard_delete__))

          true ->
            raise ArgumentError,
                  "Repo.delete_all/2 is disabled. Use Repo.soft_delete_all/1 or Repo.hard_delete_all/2."
        end
      end

      @doc "Hard-deletes a single struct or changeset."
      def hard_delete(struct_or_changeset, opts \\ []) do
        delete(struct_or_changeset, Keyword.put(opts, :__hard_delete__, true))
      end

      @doc "Hard-deletes a single struct or changeset (bang version)."
      def hard_delete!(struct_or_changeset, opts \\ []) do
        delete!(struct_or_changeset, Keyword.put(opts, :__hard_delete__, true))
      end

      @doc "Hard-deletes all rows matching a query."
      def hard_delete_all(queryable, opts \\ []) do
        delete_all(queryable, Keyword.put(opts, :__hard_delete__, true))
      end

      @impl true
      def prepare_query(operation, queryable, opts) do
        query = Ecto.Queryable.to_query(queryable)

        query =
          case operation do
            op when op in [:all, :stream] ->
              if __internal_raw_source__(query) do
                query
              else
                Lazarus.Query.deep_filter_soft_deleted(query, opts)
              end

            _other ->
              query
          end

        {query, opts}
      end

      if unquote(allow_override?) do
        defoverridable prepare_query: 3
      end

      defp __bypass_soft_delete__(%{__struct__: schema}) when schema in @bypass_schemas,
        do: true

      defp __bypass_soft_delete__(%Ecto.Changeset{data: %{__struct__: schema}})
           when schema in @bypass_schemas,
           do: true

      defp __bypass_soft_delete__(%Ecto.Query{from: %{source: {table, schema}}})
           when is_binary(table) do
        table in @bypass_tables or
          schema in @bypass_schemas or
          __bypass_schema_source__(table)
      end

      defp __bypass_soft_delete__(schema) when schema in @bypass_schemas, do: true
      defp __bypass_soft_delete__(_other), do: false

      defp __bypass_schema_source__(table) do
        Enum.any?(@bypass_schemas, fn schema ->
          Code.ensure_loaded?(schema) and
            function_exported?(schema, :__schema__, 1) and
            schema.__schema__(:source) == table
        end)
      end

      # Ecto's migrator reads its bookkeeping table through a raw source before
      # application code ever runs. That table is framework-owned, not an
      # application source Lazarus treats as schema-aware, so we skip the
      # default-read guard for it.
      defp __internal_raw_source__(%Ecto.Query{from: %{source: {"schema_migrations", nil}}}),
        do: true

      defp __internal_raw_source__(_query), do: false

      defp __from_ecto_association__ do
        stacktrace = Process.info(self(), :current_stacktrace) |> elem(1)

        Enum.any?(stacktrace, fn
          {module, :on_repo_change, _, _} when module in @bypassed_ecto_modules -> true
          _ -> false
        end)
      end

      defp extract_struct(%Ecto.Changeset{data: data}), do: data
      defp extract_struct(struct), do: struct

      defp find_parent_info(struct, child_schema) do
        candidates =
          child_schema.__schema__(:associations)
          |> Enum.filter(fn association_name ->
            association = child_schema.__schema__(:association, association_name)
            association.__struct__ == Ecto.Association.BelongsTo
          end)
          |> Enum.flat_map(fn association_name ->
            association = child_schema.__schema__(:association, association_name)
            foreign_key = association.owner_key

            with parent_id when not is_nil(parent_id) <- Map.get(struct, foreign_key),
                 parent_schema = association.related,
                 parent_association when not is_nil(parent_association) <-
                   find_inverse_has_association(parent_schema, child_schema, foreign_key) do
              [{parent_schema, parent_association}]
            else
              _ -> []
            end
          end)

        deletion_triggering_strategies = [:delete, :delete_if_exists]

        Enum.find(candidates, List.first(candidates), fn {_parent_schema, parent_association} ->
          Map.get(parent_association, :on_replace) in deletion_triggering_strategies
        end)
      end

      defp find_inverse_has_association(parent_schema, child_schema, foreign_key) do
        parent_schema.__schema__(:associations)
        |> Enum.find_value(fn parent_association_name ->
          parent_association = parent_schema.__schema__(:association, parent_association_name)

          if parent_association.__struct__ == Ecto.Association.Has and
               parent_association.related == child_schema and
               parent_association.related_key == foreign_key do
            parent_association
          end
        end)
      end

      defp __should_hard_delete_on_replace__(struct_or_changeset) do
        struct = extract_struct(struct_or_changeset)
        child_schema = struct.__struct__

        case find_parent_info(struct, child_schema) do
          {parent_schema, parent_association} ->
            if function_exported?(parent_schema, :__hard_delete_on_replace__, 0) do
              parent_association.field in parent_schema.__hard_delete_on_replace__()
            else
              false
            end

          nil ->
            false
        end
      end

      defp __get_association_deletion_reason__(struct_or_changeset) do
        struct = extract_struct(struct_or_changeset)
        child_schema = struct.__struct__
        child_schema_name = child_schema |> Module.split() |> List.last()
        operation = __detect_association_operation__()

        case find_parent_info(struct, child_schema) do
          {parent_schema, parent_association} ->
            parent_schema_name = parent_schema |> Module.split() |> List.last()
            on_replace = Map.get(parent_association, :on_replace)
            operation_desc = format_operation(operation, on_replace)

            "Removed by Ecto from parent association (#{parent_association.field} in #{parent_schema_name} #{operation_desc})"

          nil ->
            "Removed by Ecto from parent association (#{child_schema_name})"
        end
      end

      defp __detect_association_operation__ do
        stacktrace = Process.info(self(), :current_stacktrace) |> elem(1)

        Enum.find_value(stacktrace, :unknown, fn
          {module, :on_repo_change, arity, _}
          when arity in [5, 6] and module in @bypassed_ecto_modules ->
            :on_replace

          _ ->
            nil
        end)
      end

      defp format_operation(:on_replace, on_replace_strategy) do
        case on_replace_strategy do
          :delete -> "via on_replace: :delete"
          :delete_if_exists -> "via on_replace: :delete_if_exists"
          :nilify -> "via on_replace: :nilify"
          :update -> "via on_replace: :update"
          :mark_as_invalid -> "via on_replace: :mark_as_invalid"
          _ -> "via on_replace"
        end
      end

      defp format_operation(:unknown, _), do: ""
      defp format_operation(_, _), do: ""

      defp __supports_soft_delete__(%Ecto.Changeset{data: %{__struct__: schema}}),
        do: __schema_has_deleted_at__(schema)

      defp __supports_soft_delete__(%{__struct__: schema}),
        do: __schema_has_deleted_at__(schema)

      defp __supports_soft_delete__(_), do: false

      defp __schema_has_deleted_at__(schema) when is_atom(schema) do
        function_exported?(schema, :__schema__, 1) and
          unquote(deleted_at_field) in schema.__schema__(:fields)
      end

      defp __schema_has_deleted_at__(_), do: false
    end
  end
end
