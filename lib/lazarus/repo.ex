defmodule Lazarus.Repo do
  @moduledoc """
  Lower-level Repo integration behind `use Lazarus`.

  Most applications should use `Lazarus` rather than referencing this module
  directly. This module primarily exists to implement and document the
  repo-specific hooks that power `use Lazarus`.

  The functions documented below are injected into your Repo module when you
  call `use Lazarus`. In other words, this module is the reference for the
  `Repo.update*` behavior that skips soft-deleted rows plus the
  `Repo.soft_delete*` and `Repo.hard_delete*` APIs, even though those functions
  ultimately live on your own Repo module.

  ## What `use Lazarus` adds to a Repo

    * `Repo.update*`, loaded `Repo.insert_or_update*`, and `Repo.update_all/3`
      behavior that skips soft-deleted rows unless `with_deleted: true` is
      passed
    * `Repo.soft_delete/2` and `Repo.soft_delete!/2` for single-row soft
      deletes
    * `Repo.soft_delete_all/2` for bulk soft deletes
    * `Repo.hard_delete/2`, `Repo.hard_delete!/2`, and
      `Repo.hard_delete_all/2` as explicit hard-delete escape hatches
    * protection against accidental `Repo.delete*` and `Repo.delete_all*`
      calls
    * a `prepare_query/3` callback that filters soft-deleted rows from reads
      and bulk updates unless `with_deleted: true` is passed
    * protection against raw SQL unless `allow_raw_sql: true` is passed
    * protection against schema-less sources unless
      `allow_schema_less_sources: true` is passed
    * composition with any Repo-defined `prepare_query/3`, with Lazarus running
      after the Repo callback and respecting options such as `with_deleted:
      true`

  ## `use` options

    * `:bypass_schemas` - schemas that should keep ordinary `update*`,
      `delete*`, `update_all`, and `delete_all*` behavior, and skip read and
      update filtering
    * `:bypass_tables` - schema-less table names that should keep ordinary
      `update_all` and `delete_all*` behavior and skip read and update
      raw-source filtering
    * `:allow_raw_sql` - boolean controlling whether raw SQL fragments and
      direct raw SQL calls are allowed by default for this Repo

  ## Example

      defmodule MyApp.Repo do
        use Ecto.Repo, otp_app: :my_app, adapter: Ecto.Adapters.Postgres
        use Lazarus
      end

  Most users will want the README plus the "Repo Module Setup", "Fetch,
  Update, and Delete APIs", "Query Support", "Cascade Soft-Deletes", and
  "Assoc Replace" guides for end-to-end usage. This module is better read as
  API reference for repo-level behavior.
  """

  alias Ecto.Adapters.SQL

  defmacro __before_compile__(env) do
    sql_call_wrappers =
      [:query, :query!, :query_many, :query_many!]
      |> Enum.filter(fn name -> Module.defines?(env.module, {name, 3}) end)
      |> Enum.map(fn name ->
        quote do
          defoverridable [{unquote(name), 1}, {unquote(name), 2}, {unquote(name), 3}]

          def unquote(name)(sql, params \\ [], opts \\ []) do
            __lazarus_validate_raw_sql!(opts)
            super(sql, params, __lazarus_sql_opts__(opts))
          end
        end
      end)

    raw_sql_stream_wrapper =
      if Code.ensure_loaded?(SQL) do
        quote do
          def stream(sql, params, opts) do
            __lazarus_validate_raw_sql!(opts)

            unquote(SQL).stream(
              get_dynamic_repo(),
              sql,
              params,
              __lazarus_sql_opts__(opts)
            )
          end
        end
      else
        []
      end

    quote do
      defoverridable prepare_query: 3

      @impl true
      def prepare_query(operation, query, opts) do
        {query, opts} = super(operation, query, opts)
        __lazarus_prepare_query__(operation, query, opts)
      end

      unquote_splicing(sql_call_wrappers)

      unquote(raw_sql_stream_wrapper)
    end
  end

  @doc false
  defmacro __using__(opts \\ []) do
    bypass_tables = Keyword.get(opts, :bypass_tables, [])
    bypass_schemas = Keyword.get(opts, :bypass_schemas, [])
    allow_raw_sql = Keyword.get(opts, :allow_raw_sql, false)
    deleted_at_field = Lazarus.Config.deleted_at_field()

    # credo:disable-for-next-line Credo.Check.Refactor.LongQuoteBlocks
    quote do
      @before_compile Lazarus.Repo

      @bypass_schemas unquote(bypass_schemas)
      @bypass_tables unquote(bypass_tables)
      @allow_raw_sql unquote(allow_raw_sql)

      @bypassed_ecto_modules [
        Ecto.Association.Has,
        Ecto.Association.BelongsTo,
        Ecto.Association.ManyToMany
      ]

      @doc """
      Soft-deletes a single struct or changeset.

      This is the Repo-attached equivalent of `Lazarus.soft_delete/3`.

      ## Returns

        * `{:ok, struct}` on success
        * `{:error, :not_found}` when the row was already soft-deleted or no
          longer exists

      ## Options

        * `:reason` - string reason persisted to `deletion_reason` when the
          schema includes that field
        * `:cascade` - boolean controlling whether eligible associations are
          cascaded (accepted values: `true`, `false`; default: `true`)
        * `:reload_after_delete` - boolean controlling whether Lazarus reloads
          the soft-deleted struct from the database (accepted values: `true`,
          `false`; default: repo config `:reload_after_delete`, then `false`).
          The default in-memory return avoids an additional database call and
          resets associations to `Ecto.Association.NotLoaded`; loading after
          deletion is more accurate, but costs one additional database call.
        * `:skip_associations` - list of association field names to skip during
          cascading, such as `[:comments, :ratings]`
        * `:cascade_depth` - non-negative integer recursion cap for cascading
          (default: `10`; values less than or equal to `0` raise when
          cascading is enabled)

      ## Examples

          {:ok, deleted_post} = Repo.soft_delete(post)
          {:ok, deleted_post} = Repo.soft_delete(post, reason: "Deleted by user")
          {:ok, deleted_post} = Repo.soft_delete(post, reload_after_delete: true)
      """
      def soft_delete(struct_or_changeset, opts \\ []) do
        Lazarus.Runtime.soft_delete(__MODULE__, struct_or_changeset, opts)
      end

      @doc """
      Soft-deletes a single struct or changeset and raises on failure.

      This is the Repo-attached equivalent of `Lazarus.soft_delete!/3`.

      ## Returns

        * the deleted struct on success

      ## Options

      Accepts the same options as `soft_delete/2`.

      ## Raises

        * `ArgumentError` when the row was already soft-deleted or no longer
          exists

      ## Examples

          deleted_post = Repo.soft_delete!(post)
          deleted_post = Repo.soft_delete!(post, reason: "Moderator action")
          deleted_post = Repo.soft_delete!(post, reload_after_delete: true)
      """
      def soft_delete!(struct_or_changeset, opts \\ []) do
        Lazarus.Runtime.soft_delete!(__MODULE__, struct_or_changeset, opts)
      end

      @doc """
      Soft-deletes all rows matched by a schema-aware queryable.

      This is the Repo-attached equivalent of `Lazarus.soft_delete_all/3`.

      ## Returns

        * `{count, nil}` when the query does not include a `select`
        * `{count, returned}` when the query includes a `select`, matching the
          usual Ecto bulk-update return shape

      ## Options

        * `:reason` - string reason persisted to `deletion_reason` when the
          schema includes that field
        * `:cascade` - boolean controlling whether eligible associations are
          cascaded (accepted values: `true`, `false`; default: `true`)
        * `:skip_associations` - list of association field names to skip during
          cascading, such as `[:comments, :ratings]`
        * `:cascade_depth` - non-negative integer recursion cap for cascading
          (default: `10`; values less than or equal to `0` raise when
          cascading is enabled)
        * `:allow_raw_sql` - boolean controlling whether fragments are allowed
          in the bulk soft-delete query (accepted values: `true`, `false`;
          default: repo config `:allow_raw_sql`, then `false`)
        * `:allow_schema_less_sources` - boolean controlling whether
          schema-less joins and nested sources are allowed in the bulk
          soft-delete query (accepted values: `true`, `false`; default:
          `false`). The root source must still be schema-aware.

      ## Query Requirements

        * the query root must be schema-aware, such as `Post` or
          `{"posts", Post}`
        * schema-less roots such as `from(row in "posts")` are not supported
        * subquery roots such as `from(row in subquery(...))` are not
          supported
        * schema-less joins and nested schema-less sources require
          `allow_schema_less_sources: true`

      ## Examples

          Repo.soft_delete_all(Post)

          Repo.soft_delete_all(
            from(post in Post, where: post.author_id == ^author_id),
            reason: "Bulk cleanup"
          )
      """
      def soft_delete_all(queryable, opts \\ []) do
        Lazarus.Runtime.soft_delete_all(__MODULE__, queryable, __lazarus_runtime_opts__(opts))
      end

      defoverridable update: 1,
                     update: 2,
                     update!: 1,
                     update!: 2,
                     insert_or_update: 1,
                     insert_or_update: 2,
                     insert_or_update!: 1,
                     insert_or_update!: 2

      @doc """
      Updates a changeset while skipping Lazarus soft-deleted rows by default.

      For schemas that include Lazarus soft-delete fields, changed updates only
      affect active rows by default. If the loaded row is already soft-deleted,
      Lazarus treats the update as stale before `prepare_changes/2` callbacks
      run.

      Pass `with_deleted: true` to intentionally update a soft-deleted row.
      Schemas without Lazarus soft-delete fields and bypassed schemas keep
      Ecto update behavior.

      ## Options

      Accepts the same options as `Ecto.Repo.update/2`. Lazarus also consumes
      `:with_deleted` to opt into updating soft-deleted rows. Ecto stale
      options such as `:stale_error_field`, `:stale_error_message`, and
      `:allow_stale` continue to apply.

      ## Examples

          {:ok, post} =
            post
            |> Ecto.Changeset.change(title: "Updated")
            |> Repo.update()

          {:ok, post} =
            post
            |> Ecto.Changeset.change(title: "Administrative correction")
            |> Repo.update(with_deleted: true)
      """
      @impl true
      def update(struct_or_changeset, opts \\ []) do
        case __lazarus_guard_update_changeset__(struct_or_changeset, opts) do
          {:update, changeset} ->
            super(changeset, __lazarus_schema_write_opts__(opts))

          {:stale, changeset} ->
            __lazarus_stale_update__(changeset, opts)
        end
      end

      @doc """
      Updates a changeset and raises on failure.

      This is the raising variant of `update/2`; it applies the same Lazarus
      soft-delete update behavior and accepts the same options.
      """
      @impl true
      def update!(struct_or_changeset, opts \\ []) do
        case update(struct_or_changeset, opts) do
          {:ok, struct} ->
            struct

          {:error, %Ecto.Changeset{} = changeset} ->
            raise Ecto.InvalidChangesetError, action: :update, changeset: changeset
        end
      end

      @doc """
      Inserts or updates a changeset.

      Built changesets keep ordinary insert behavior. Loaded changesets use the
      same update behavior as `update/2`, so soft-deleted rows are not
      changed unless `with_deleted: true` is passed.

      ## Options

      Accepts the same options as `Ecto.Repo.insert_or_update/2`. Lazarus also
      consumes `:with_deleted` for the loaded update side.
      """
      @impl true
      def insert_or_update(changeset, opts \\ []) do
        case __lazarus_insert_or_update_state__(changeset) do
          :loaded ->
            update(changeset, opts)

          _other ->
            super(changeset, __lazarus_schema_write_opts__(opts))
        end
      end

      @doc """
      Inserts or updates a changeset and raises on failure.

      This is the raising variant of `insert_or_update/2`; built changesets
      insert normally and loaded changesets use the update path that skips
      soft-deleted rows.
      """
      @impl true
      def insert_or_update!(changeset, opts \\ []) do
        case insert_or_update(changeset, opts) do
          {:ok, struct} ->
            struct

          {:error, %Ecto.Changeset{} = changeset} ->
            raise Ecto.InvalidChangesetError,
              action: changeset.action || :insert_or_update,
              changeset: changeset
        end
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

      @doc """
      Hard-deletes a single struct or changeset.

      Use this when you explicitly want a physical delete rather than a soft
      delete.

      ## Returns

        * `{:ok, struct}` on success
        * the same error shapes `Ecto.Repo.delete/2` would normally return on
          failure

      ## Options

      Accepts the same options as `Ecto.Repo.delete/2`. Lazarus does not add
      any soft-delete-specific options here.

      ## Examples

          {:ok, _post} = Repo.hard_delete(post)
          {:ok, _post} = Repo.hard_delete(Ecto.Changeset.change(post))
      """
      def hard_delete(struct_or_changeset, opts \\ []) do
        delete(struct_or_changeset, Keyword.put(opts, :__hard_delete__, true))
      end

      @doc """
      Hard-deletes a single struct or changeset and raises on failure.

      ## Returns

        * the deleted struct on success

      ## Options

      Accepts the same options as `Ecto.Repo.delete!/2`. Lazarus does not add
      any soft-delete-specific options here.

      ## Examples

          deleted_post = Repo.hard_delete!(post)
      """
      def hard_delete!(struct_or_changeset, opts \\ []) do
        delete!(struct_or_changeset, Keyword.put(opts, :__hard_delete__, true))
      end

      @doc """
      Hard-deletes all rows matched by a query.

      ## Returns

        * `{count, nil}` when the query does not include a `select`
        * `{count, returned}` when the query includes a `select`, matching the
          usual `Ecto.Repo.delete_all/2` return shape

      ## Options

      Accepts the same options as `Ecto.Repo.delete_all/2`. Lazarus does not
      add any soft-delete-specific options here.

      ## Query Support

      Hard delete is the explicit escape hatch, so it remains available for
      schema-backed queries and schema-less table queries that Ecto can delete
      from.

      ## Examples

          Repo.hard_delete_all(Post)
          Repo.hard_delete_all(from(row in "audit_logs", where: field(row, :inserted_at) < ^cutoff))
      """
      def hard_delete_all(queryable, opts \\ []) do
        delete_all(queryable, Keyword.put(opts, :__hard_delete__, true))
      end

      defp __lazarus_prepare_query__(operation, query, opts) do
        query =
          case operation do
            op when op in [:all, :stream] ->
              if __internal_raw_source__(query) do
                query
              else
                Lazarus.Query.deep_filter_soft_deleted(query, __lazarus_read_filter_opts__(opts))
              end

            :update_all ->
              Lazarus.Query.filter_update_soft_deleted(query, __lazarus_write_filter_opts__(opts))

            _other ->
              query
          end

        {query, opts}
      end

      defp __lazarus_guard_update_changeset__(%Ecto.Changeset{} = changeset, opts) do
        cond do
          Keyword.get(opts, :with_deleted, false) ->
            {:update, changeset}

          __bypass_soft_delete__(changeset) ->
            {:update, changeset}

          not __supports_soft_delete__(changeset) ->
            {:update, changeset}

          not changeset.valid? ->
            {:update, changeset}

          not __lazarus_update_attempt?(changeset, opts) ->
            {:update, changeset}

          __lazarus_soft_deleted_data?(changeset.data) ->
            {:stale, changeset}

          not __lazarus_active_update_target?(changeset, opts) ->
            {:stale, changeset}

          true ->
            {:update, changeset}
        end
      end

      defp __lazarus_guard_update_changeset__(struct_or_changeset, _opts) do
        {:update, struct_or_changeset}
      end

      defp __lazarus_update_attempt?(changeset, opts) do
        changeset.changes != %{} or Keyword.get(opts, :force, false)
      end

      defp __lazarus_soft_deleted_data?(data) do
        Map.get(data, unquote(deleted_at_field)) != nil
      end

      defp __lazarus_active_update_target?(
             %Ecto.Changeset{data: %{__struct__: schema} = data},
             opts
           ) do
        pk_fields = schema.__schema__(:primary_key)

        if pk_fields == [] or Enum.any?(pk_fields, &(Map.get(data, &1) == nil)) do
          true
        else
          exists?(
            Lazarus.Query.active_pk_query(schema, data),
            __lazarus_update_guard_read_opts__(opts, data)
          )
        end
      end

      defp __lazarus_active_update_target?(_changeset, _opts), do: true

      defp __lazarus_update_guard_read_opts__(opts, data) do
        opts
        |> Keyword.take([:prefix, :timeout, :log, :telemetry_event, :telemetry_options])
        |> __lazarus_put_struct_prefix__(data)
        |> Keyword.put(:with_deleted, true)
      end

      defp __lazarus_stale_update__(changeset, opts) do
        changeset =
          __lazarus_put_repo_and_action__(changeset, :update, __lazarus_schema_write_opts__(opts))

        if Keyword.get(opts, :allow_stale, false) do
          {:ok, Ecto.Changeset.apply_changes(changeset)}
        else
          case Keyword.fetch(opts, :stale_error_field) do
            {:ok, stale_error_field} when is_atom(stale_error_field) ->
              stale_message = Keyword.get(opts, :stale_error_message, "is stale")

              {:error,
               Ecto.Changeset.add_error(changeset, stale_error_field, stale_message, stale: true)}

            _other ->
              raise Ecto.StaleEntryError, changeset: changeset, action: :update
          end
        end
      end

      defp __lazarus_put_repo_and_action__(
             %{action: :ignore, valid?: valid?} = changeset,
             action,
             opts
           ) do
        if valid? do
          raise ArgumentError,
                "a valid changeset with action :ignore was given to " <>
                  "#{inspect(__MODULE__)}.#{action}/2. Changesets can only be ignored " <>
                  "in a repository action if they are also invalid"
        else
          %{changeset | action: action, repo: __MODULE__, repo_opts: opts}
        end
      end

      defp __lazarus_put_repo_and_action__(%{action: given}, action, _opts)
           when given != nil and given != action do
        raise ArgumentError,
              "a changeset with action #{inspect(given)} was given to " <>
                "#{inspect(__MODULE__)}.#{action}/2"
      end

      defp __lazarus_put_repo_and_action__(changeset, action, opts) do
        %{changeset | action: action, repo: __MODULE__, repo_opts: opts}
      end

      defp __lazarus_insert_or_update_state__(%Ecto.Changeset{
             data: %{__meta__: %{state: state}}
           }) do
        state
      end

      defp __lazarus_insert_or_update_state__(_other), do: :unknown

      defp __lazarus_put_struct_prefix__(opts, %{__meta__: %{prefix: prefix}})
           when not is_nil(prefix) do
        if Keyword.has_key?(opts, :prefix) do
          opts
        else
          Keyword.put(opts, :prefix, prefix)
        end
      end

      defp __lazarus_put_struct_prefix__(opts, _struct), do: opts

      defp __bypass_soft_delete__(%Ecto.Query{from: %{source: {table, schema}}})
           when is_binary(table) do
        __bypass_table__(table) or
          __bypass_schema__(schema) or
          __bypass_schema_source__(table)
      end

      defp __bypass_soft_delete__(%Ecto.Changeset{data: %{__struct__: schema}}) do
        __bypass_schema__(schema)
      end

      defp __bypass_soft_delete__(%{__struct__: schema}) do
        __bypass_schema__(schema)
      end

      defp __bypass_soft_delete__(schema) when is_atom(schema) do
        __bypass_schema__(schema)
      end

      defp __bypass_soft_delete__(_other), do: false

      defp __bypass_table__(table), do: Enum.member?(@bypass_tables, table)
      defp __bypass_schema__(schema), do: Enum.member?(@bypass_schemas, schema)

      defp __lazarus_read_filter_opts__(opts) do
        opts
        |> Keyword.put_new(:allow_raw_sql, @allow_raw_sql)
        |> Keyword.put(:_lazarus_bypass_schemas, @bypass_schemas)
        |> Keyword.put(:_lazarus_bypass_tables, __lazarus_bypass_tables__())
      end

      defp __lazarus_write_filter_opts__(opts), do: __lazarus_read_filter_opts__(opts)

      defp __lazarus_validate_raw_sql!(opts) do
        unless Keyword.get(opts, :allow_raw_sql, @allow_raw_sql) do
          raise ArgumentError,
                "raw SQL calls are not allowed by Lazarus because Lazarus cannot safely inspect arbitrary SQL. " <>
                  "Use schema-aware Ecto queries, or pass allow_raw_sql: true to acknowledge the raw SQL."
        end
      end

      defp __lazarus_sql_opts__(opts) do
        Keyword.drop(opts, [:allow_raw_sql, :allow_schema_less_sources])
      end

      defp __lazarus_schema_write_opts__(opts) do
        Keyword.drop(opts, [:with_deleted, :allow_raw_sql, :allow_schema_less_sources])
      end

      defp __lazarus_runtime_opts__(opts) do
        Keyword.put_new(opts, :allow_raw_sql, @allow_raw_sql)
      end

      defp __lazarus_bypass_tables__ do
        @bypass_tables ++ __bypass_schema_sources__()
      end

      defp __bypass_schema_sources__ do
        Enum.flat_map(@bypass_schemas, fn schema ->
          if Code.ensure_loaded?(schema) and function_exported?(schema, :__schema__, 1) do
            [schema.__schema__(:source)]
          else
            []
          end
        end)
      end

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
