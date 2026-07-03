# credo:disable-for-this-file Credo.Check.Refactor.Apply

defmodule Lazarus.RepoSoftDeleteTest do
  use Lazarus.DataCase, async: false

  import Ecto.Query

  alias Lazarus.TestRepo, as: Repo

  alias Lazarus.TestSchemas.{
    BypassSchema,
    TestAccount,
    TestAccountNoHardDelete,
    TestAuthor,
    TestCascadeDeleteGrandchild,
    TestCascadeHardChild,
    TestCascadeNilifyChild,
    TestCascadeNilifyGrandchild,
    TestCascadeParent,
    TestChild,
    TestComment,
    TestCycleA,
    TestCycleB,
    TestLocation,
    TestParent,
    TestPost,
    TestRating,
    TestToken,
    TestTreeNode
  }

  defp now, do: DateTime.utc_now()

  defp quoted_identifier(identifier) do
    escaped = String.replace(identifier, "\"", "\"\"")
    "\"#{escaped}\""
  end

  defp create_tenant_prefix(tables) do
    prefix = "tenant_#{System.unique_integer([:positive])}"
    quoted_prefix = quoted_identifier(prefix)

    Repo.query!("CREATE SCHEMA #{quoted_prefix}", [], allow_raw_sql: true)

    for table <- tables do
      quoted_table = quoted_identifier(table)

      Repo.query!(
        "CREATE TABLE #{quoted_prefix}.#{quoted_table} " <>
          "(LIKE #{quoted_identifier("public")}.#{quoted_table} INCLUDING ALL)",
        [],
        allow_raw_sql: true
      )
    end

    prefix
  end

  defp insert_location(attrs \\ %{}, repo_opts \\ []) do
    defaults = %{address: "Loc #{System.unique_integer([:positive])}", deleted_at: nil}

    %TestLocation{}
    |> Ecto.Changeset.change(Map.merge(defaults, attrs))
    |> Repo.insert!(repo_opts)
  end

  defp insert_author(%TestLocation{} = location, attrs \\ %{}, repo_opts \\ []) do
    defaults = %{
      name: "Author #{System.unique_integer([:positive])}",
      test_location_id: location.id,
      deleted_at: nil
    }

    %TestAuthor{} |> Ecto.Changeset.change(Map.merge(defaults, attrs)) |> Repo.insert!(repo_opts)
  end

  defp insert_post(attrs \\ %{}) do
    defaults = %{
      title: "Post #{System.unique_integer([:positive])}",
      content: "Content",
      deleted_at: nil
    }

    %TestPost{} |> Ecto.Changeset.change(Map.merge(defaults, attrs)) |> Repo.insert!()
  end

  defp insert_comment(%TestPost{} = post, attrs \\ %{}) do
    defaults = %{
      body: "Comment #{System.unique_integer([:positive])}",
      test_post_id: post.id,
      deleted_at: nil
    }

    %TestComment{} |> Ecto.Changeset.change(Map.merge(defaults, attrs)) |> Repo.insert!()
  end

  defp insert_rating(%TestComment{} = comment, attrs) do
    defaults = %{
      score: 5,
      test_comment_id: comment.id,
      deleted_at: nil
    }

    %TestRating{} |> Ecto.Changeset.change(Map.merge(defaults, attrs)) |> Repo.insert!()
  end

  defp insert_tree_node(attrs) do
    defaults = %{
      name: "Node #{System.unique_integer([:positive])}",
      deleted_at: nil
    }

    %TestTreeNode{} |> Ecto.Changeset.change(Map.merge(defaults, attrs)) |> Repo.insert!()
  end

  defp insert_cascade_parent(attrs \\ %{}) do
    defaults = %{name: "Cascade Parent #{System.unique_integer([:positive])}", deleted_at: nil}

    %TestCascadeParent{} |> Ecto.Changeset.change(Map.merge(defaults, attrs)) |> Repo.insert!()
  end

  defp insert_cascade_nilify_child(%TestCascadeParent{} = parent, attrs \\ %{}) do
    defaults = %{
      name: "Cascade Nilify Child #{System.unique_integer([:positive])}",
      parent_id: parent.id,
      deleted_at: nil
    }

    %TestCascadeNilifyChild{}
    |> Ecto.Changeset.change(Map.merge(defaults, attrs))
    |> Repo.insert!()
  end

  defp insert_cascade_hard_child(%TestCascadeParent{} = parent, attrs \\ %{}) do
    defaults = %{
      name: "Cascade Hard Child #{System.unique_integer([:positive])}",
      parent_id: parent.id,
      deleted_at: nil
    }

    %TestCascadeHardChild{}
    |> Ecto.Changeset.change(Map.merge(defaults, attrs))
    |> Repo.insert!()
  end

  defp insert_cascade_nilify_grandchild(%TestCascadeHardChild{} = child, attrs \\ %{}) do
    defaults = %{
      name: "Cascade Nilify Grandchild #{System.unique_integer([:positive])}",
      hard_child_id: child.id,
      deleted_at: nil
    }

    %TestCascadeNilifyGrandchild{}
    |> Ecto.Changeset.change(Map.merge(defaults, attrs))
    |> Repo.insert!()
  end

  defp insert_cascade_delete_grandchild(%TestCascadeHardChild{} = child, attrs \\ %{}) do
    defaults = %{
      name: "Cascade Delete Grandchild #{System.unique_integer([:positive])}",
      hard_child_id: child.id,
      deleted_at: nil
    }

    %TestCascadeDeleteGrandchild{}
    |> Ecto.Changeset.change(Map.merge(defaults, attrs))
    |> Repo.insert!()
  end

  defp normalize_bulk_return(nil), do: nil
  defp normalize_bulk_return(rows) when is_list(rows), do: Enum.sort(rows)
  defp projected_bool(value), do: value in [true, 1]

  defp assert_raw_sql_read_requires_opt(query, expected) do
    assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
      Repo.all(query)
    end

    assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
      Repo.all(query, with_deleted: true)
    end

    assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
      Repo.all(query, allow_schema_less_sources: true)
    end

    assert Repo.all(query, allow_raw_sql: true) == expected
  end

  describe "base filtering on TestAuthor and TestLocation" do
    test "get/all hide soft-deleted authors by default; with_deleted opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      assert Repo.get(TestAuthor, gone.id) == nil
      assert Repo.get(TestAuthor, kept.id).id == kept.id
      assert Repo.get(TestAuthor, gone.id, with_deleted: true).id == gone.id

      assert Repo.all(from(author in TestAuthor, select: author.id)) == [kept.id]

      assert Repo.all(from(author in TestAuthor, select: author.id), with_deleted: true)
             |> Enum.sort() == Enum.sort([gone.id, kept.id])
    end

    test "get/all hide soft-deleted locations by default; with_deleted opts in" do
      gone = insert_location(%{deleted_at: now()})
      kept = insert_location()

      assert Repo.get(TestLocation, gone.id) == nil
      assert Repo.get(TestLocation, kept.id).id == kept.id
      assert Repo.get(TestLocation, gone.id, with_deleted: true).id == gone.id

      assert Repo.all(from(location in TestLocation, select: location.id)) == [kept.id]
    end
  end

  describe "preloads respect soft-delete on the target schema" do
    test "belongs_to preloads hide soft-deleted rows by default" do
      location_gone = insert_location(%{deleted_at: now()})
      location_kept = insert_location()
      author1 = insert_author(location_gone)
      author2 = insert_author(location_kept)

      [author1, author2] =
        TestAuthor
        |> where([author], author.id in ^[author1.id, author2.id])
        |> Repo.all()
        |> Repo.preload(:test_location)

      assert author1.test_location == nil
      assert author2.test_location.id == location_kept.id
    end

    test "belongs_to preloads respect with_deleted: true" do
      location_gone = insert_location(%{deleted_at: now()})
      author = insert_author(location_gone)

      author =
        Repo.get!(TestAuthor, author.id) |> Repo.preload(:test_location, with_deleted: true)

      assert author.test_location.id == location_gone.id
    end

    test "has_many preloads hide soft-deleted rows by default" do
      location = insert_location()
      _gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      location = Repo.get!(TestLocation, location.id) |> Repo.preload(:test_authors)
      assert Enum.map(location.test_authors, & &1.id) == [kept.id]
    end

    test "has_many preloads respect with_deleted: true" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      location =
        Repo.get!(TestLocation, location.id) |> Repo.preload(:test_authors, with_deleted: true)

      assert Enum.sort(Enum.map(location.test_authors, & &1.id)) ==
               Enum.sort([gone.id, kept.id])
    end
  end

  describe "subqueries, unions, and exists clauses" do
    test "subqueries rooted at a soft-delete schema stay filtered" do
      location = insert_location()
      _gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      inner = from(author in TestAuthor, select: author)
      query = from(author in subquery(inner), select: author.id)

      assert Repo.all(query) == [kept.id]
    end

    test "union_all filters both sides unless with_deleted is set" do
      location = insert_location()
      gone_a = insert_author(location, %{deleted_at: now(), name: "A"})
      gone_b = insert_author(location, %{deleted_at: now(), name: "B"})
      kept_a = insert_author(location, %{name: "A"})
      kept_b = insert_author(location, %{name: "B"})

      query_a = from(author in TestAuthor, where: author.name == "A", select: %{id: author.id})
      query_b = from(author in TestAuthor, where: author.name == "B", select: %{id: author.id})

      unioned =
        from(result in subquery(query_a))
        |> union_all(^subquery(query_b))

      ids =
        unioned
        |> select([result], result.id)
        |> Repo.all()
        |> Enum.sort()

      assert ids == Enum.sort([kept_a.id, kept_b.id])

      ids_with_deleted =
        unioned
        |> select([result], result.id)
        |> Repo.all(with_deleted: true)
        |> Enum.sort()

      assert ids_with_deleted == Enum.sort([gone_a.id, gone_b.id, kept_a.id, kept_b.id])
    end

    test "exists() subqueries are filtered" do
      location = insert_location()
      _gone = insert_author(location, %{deleted_at: now()})
      _kept = insert_author(location)

      query =
        from(location in TestLocation,
          as: :location,
          where:
            exists(
              from(author in TestAuthor,
                where: author.test_location_id == parent_as(:location).id,
                select: 1
              )
            ),
          select: location.id
        )

      assert Repo.all(query) == [location.id]

      location
      |> Ecto.assoc(:test_authors)
      |> where([author], is_nil(author.deleted_at))
      |> Repo.update_all(set: [deleted_at: DateTime.utc_now()])

      assert Repo.all(query) == []
      assert Repo.all(query, with_deleted: true) == [location.id]
    end

    test "not exists() excludes rows whose only children are soft-deleted" do
      location_with_author = insert_location()
      location_only_deleted = insert_location()
      _kept_author = insert_author(location_with_author)
      _gone_author = insert_author(location_only_deleted, %{deleted_at: now()})

      query =
        from(location in TestLocation,
          as: :location,
          where:
            not exists(
              from(author in TestAuthor,
                where: author.test_location_id == parent_as(:location).id,
                select: 1
              )
            ),
          select: location.id
        )

      ids = Repo.all(query)
      assert location_only_deleted.id in ids
      refute location_with_author.id in ids
    end
  end

  describe "joins" do
    test "schema-aware inner joins are filtered by default and with_deleted opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      ids =
        from(location in TestLocation,
          join: author in assoc(location, :test_authors),
          where: location.id == ^location.id,
          select: author.id
        )
        |> Repo.all()

      assert ids == [kept.id]

      ids_with_deleted =
        from(location in TestLocation,
          join: author in assoc(location, :test_authors),
          where: location.id == ^location.id,
          select: author.id
        )
        |> Repo.all(with_deleted: true)
        |> Enum.sort()

      assert ids_with_deleted == Enum.sort([gone.id, kept.id])
    end

    test "left joins preserve outer-join semantics when filtering joined sources" do
      location_without_authors = insert_location()
      location_with_deleted_author = insert_location()
      location_with_active_author = insert_location()

      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})
      _kept = insert_author(location_with_active_author)

      query =
        from(location in TestLocation,
          left_join: author in assoc(location, :test_authors),
          where: is_nil(author.id),
          select: location.id
        )

      ids = Repo.all(query) |> Enum.sort()

      assert ids ==
               Enum.sort([location_without_authors.id, location_with_deleted_author.id])

      ids_with_deleted = Repo.all(query, with_deleted: true)

      assert ids_with_deleted == [location_without_authors.id]
    end

    test "joined subqueries inherit soft-delete filtering" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      author_subquery = from(author in TestAuthor, select: author)

      ids =
        from(location in TestLocation,
          join: author in subquery(author_subquery),
          on: author.test_location_id == location.id,
          where: location.id == ^location.id,
          select: author.id
        )
        |> Repo.all()

      assert ids == [kept.id]

      ids_with_deleted =
        from(location in TestLocation,
          join: author in subquery(author_subquery),
          on: author.test_location_id == location.id,
          where: location.id == ^location.id,
          select: author.id
        )
        |> Repo.all(with_deleted: true)
        |> Enum.sort()

      assert ids_with_deleted == Enum.sort([gone.id, kept.id])
    end

    test "association joins from subquery roots use the inner source schema" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      location_subquery =
        from(location in TestLocation,
          where: location.id == ^location.id,
          select: location
        )

      ids =
        from(location in subquery(location_subquery),
          join: author in assoc(location, :test_authors),
          order_by: author.id,
          select: author.id
        )
        |> Repo.all()

      assert ids == [kept.id]

      ids_with_deleted =
        from(location in subquery(location_subquery),
          join: author in assoc(location, :test_authors),
          order_by: author.id,
          select: author.id
        )
        |> Repo.all(with_deleted: true)

      assert ids_with_deleted == [gone.id, kept.id]
    end

    test "fragment-backed roots still filter schema-aware joins when raw SQL is allowed" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      query =
        from(location in fragment("select ?::integer as id", ^location.id),
          join: author in TestAuthor,
          on: author.test_location_id == location.id,
          order_by: author.id,
          select: author.id
        )

      assert Repo.all(query, allow_raw_sql: true) == [kept.id]
      assert Repo.all(query, allow_raw_sql: true, with_deleted: true) == [gone.id, kept.id]
    end

    test "cross joins are filtered by default and with_deleted opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      ids =
        from(location in TestLocation,
          cross_join: author in TestAuthor,
          where: location.id == ^location.id and author.test_location_id == location.id,
          order_by: author.id,
          select: author.id
        )
        |> Repo.all()

      assert ids == [kept.id]

      ids_with_deleted =
        from(location in TestLocation,
          cross_join: author in TestAuthor,
          where: location.id == ^location.id and author.test_location_id == location.id,
          order_by: author.id,
          select: author.id
        )
        |> Repo.all(with_deleted: true)

      assert ids_with_deleted == [gone.id, kept.id]
    end

    test "cross joins to schemas without soft-delete fields are left unchanged" do
      account =
        %TestAccount{}
        |> Ecto.Changeset.change(%{
          email: "cross-join-token@example.com",
          name: "Cross join token account",
          deleted_at: nil
        })
        |> Repo.insert!()

      token =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "cross-join-token",
          test_account_id: account.id
        })
        |> Repo.insert!()

      ids =
        from(account in TestAccount,
          cross_join: token in TestToken,
          where: account.id == ^account.id and token.test_account_id == account.id,
          select: token.id
        )
        |> Repo.all()

      assert ids == [token.id]
    end

    test "cross lateral joins backed by subqueries are filtered by default and with_deleted opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      author_query =
        from(author in TestAuthor,
          where: author.test_location_id == parent_as(:location).id,
          select: author
        )

      ids =
        from(location in TestLocation,
          as: :location,
          cross_lateral_join: author in subquery(author_query),
          where: location.id == ^location.id,
          order_by: author.id,
          select: author.id
        )
        |> Repo.all()

      assert ids == [kept.id]

      ids_with_deleted =
        from(location in TestLocation,
          as: :location,
          cross_lateral_join: author in subquery(author_query),
          where: location.id == ^location.id,
          order_by: author.id,
          select: author.id
        )
        |> Repo.all(with_deleted: true)

      assert ids_with_deleted == [gone.id, kept.id]
    end
  end

  describe "additional query containers" do
    test "order_by subqueries are filtered by default and with_deleted opts in" do
      location_with_active_author = insert_location()
      _location_without_authors = insert_location()
      location_with_deleted_author = insert_location()

      _kept = insert_author(location_with_active_author)
      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})

      query =
        from(location in TestLocation,
          as: :location,
          order_by: [
            desc:
              exists(
                from(author in TestAuthor,
                  where: author.test_location_id == parent_as(:location).id,
                  select: 1
                )
              ),
            desc: location.id
          ],
          select: location.id,
          limit: 2
        )

      assert Repo.all(query) == [location_with_active_author.id, location_with_deleted_author.id]

      assert Repo.all(query, with_deleted: true) ==
               [location_with_deleted_author.id, location_with_active_author.id]
    end

    test "select subqueries are filtered by default and with_deleted opts in" do
      location_with_deleted_author = insert_location()
      location_with_active_author = insert_location()
      location_without_authors = insert_location()

      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})
      _kept = insert_author(location_with_active_author)

      query =
        from(location in TestLocation,
          as: :location,
          order_by: location.id,
          select: %{
            id: location.id,
            has_authors:
              exists(
                from(author in TestAuthor,
                  where: author.test_location_id == parent_as(:location).id,
                  select: 1
                )
              )
          }
        )

      assert Repo.all(query)
             |> Map.new(&{&1.id, projected_bool(&1.has_authors)}) == %{
               location_with_deleted_author.id => false,
               location_with_active_author.id => true,
               location_without_authors.id => false
             }

      assert Repo.all(query, with_deleted: true)
             |> Map.new(&{&1.id, projected_bool(&1.has_authors)}) == %{
               location_with_deleted_author.id => true,
               location_with_active_author.id => true,
               location_without_authors.id => false
             }
    end

    test "group_by subqueries are filtered by default and with_deleted opts in" do
      location_with_deleted_author = insert_location()
      location_with_active_author = insert_location()
      _location_without_authors = insert_location()

      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})
      _kept = insert_author(location_with_active_author)

      has_authors_query =
        from(author in TestAuthor,
          where: author.test_location_id == parent_as(:location).id,
          select: 1
        )

      query =
        from(location in TestLocation,
          as: :location,
          group_by: exists(has_authors_query),
          order_by: [asc: exists(has_authors_query)],
          select: {exists(has_authors_query), count(location.id)}
        )

      assert Repo.all(query)
             |> Map.new(fn {flag, count} -> {projected_bool(flag), count} end) == %{
               false => 2,
               true => 1
             }

      assert Repo.all(query, with_deleted: true)
             |> Map.new(fn {flag, count} -> {projected_bool(flag), count} end) == %{
               false => 1,
               true => 2
             }
    end

    test "having subqueries are filtered by default and with_deleted opts in" do
      location_with_deleted_author = insert_location()
      location_with_active_author = insert_location()
      _location_without_authors = insert_location()

      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})
      _kept = insert_author(location_with_active_author)

      query =
        from(location in TestLocation,
          as: :location,
          group_by: location.id,
          having:
            exists(
              from(author in TestAuthor,
                where: author.test_location_id == parent_as(:location).id,
                select: 1
              )
            ),
          select: location.id
        )

      assert Repo.all(query) == [location_with_active_author.id]

      assert Repo.all(query, with_deleted: true) |> Enum.sort() ==
               Enum.sort([location_with_deleted_author.id, location_with_active_author.id])
    end

    test "cte queries are filtered by default and with_deleted opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      cte =
        from(author in TestAuthor,
          select: %{id: author.id}
        )

      query =
        from(row in "visible_authors",
          select: field(row, :id)
        )
        |> with_cte("visible_authors", as: ^cte)

      assert Repo.all(query) == [kept.id]
      assert Repo.all(query, with_deleted: true) |> Enum.sort() == Enum.sort([gone.id, kept.id])
    end

    test "nested schema-less sources raise unless allow_schema_less_sources opts in" do
      location = insert_location()
      _gone = insert_author(location, %{deleted_at: now()})
      _kept = insert_author(location)

      query =
        from(location in TestLocation,
          as: :location,
          where:
            exists(
              from(row in "test_authors",
                where: field(row, :test_location_id) == parent_as(:location).id,
                select: 1
              )
            ),
          select: location.id
        )

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query)
      end

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query, with_deleted: true)
      end

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query, allow_raw_sql: true)
      end

      assert Repo.all(query, allow_schema_less_sources: true) == [location.id]
    end

    test "distinct subqueries are filtered by default and with_deleted opts in" do
      location_with_deleted_author = insert_location()
      location_with_active_author = insert_location()

      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})
      _kept = insert_author(location_with_active_author)

      has_authors_query =
        from(author in TestAuthor,
          where: author.test_location_id == parent_as(:location).id,
          select: 1
        )

      query =
        from(location in TestLocation,
          as: :location,
          distinct: exists(has_authors_query),
          order_by: [asc: exists(has_authors_query)],
          select: exists(has_authors_query)
        )

      assert Repo.all(query) |> Enum.map(&projected_bool/1) == [false, true]
      assert Repo.all(query, with_deleted: true) |> Enum.map(&projected_bool/1) == [true]
    end

    test "windows subqueries are filtered by default and with_deleted opts in" do
      location_with_active_author = insert_location()
      location_without_authors = insert_location()
      location_with_deleted_author = insert_location()

      _kept = insert_author(location_with_active_author)
      _gone = insert_author(location_with_deleted_author, %{deleted_at: now()})

      has_authors_query =
        from(author in TestAuthor,
          where: author.test_location_id == parent_as(:location).id,
          select: 1
        )

      query =
        from(location in TestLocation,
          as: :location,
          windows: [
            authors: [
              partition_by: exists(has_authors_query),
              order_by: [desc: location.id]
            ]
          ],
          order_by: location.id,
          select: {location.id, over(row_number(), :authors)}
        )

      assert Repo.all(query) |> Map.new() == %{
               location_with_active_author.id => 1,
               location_without_authors.id => 2,
               location_with_deleted_author.id => 1
             }

      assert Repo.all(query, with_deleted: true) |> Map.new() == %{
               location_with_active_author.id => 2,
               location_without_authors.id => 1,
               location_with_deleted_author.id => 1
             }
    end
  end

  describe "unsafe fragment policy" do
    test "where fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: fragment("? = ?", author.id, ^kept.id),
          select: author.id
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "select fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.id == ^kept.id,
          select: fragment("?", author.id)
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "exists fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      _kept = insert_author(location)

      author_exists_query =
        from(author in TestAuthor,
          where: fragment("? = ?", author.test_location_id, parent_as(:location).id),
          select: 1
        )

      query =
        from(location in TestLocation,
          as: :location,
          where: exists(author_exists_query),
          select: location.id
        )

      assert_raw_sql_read_requires_opt(query, [location.id])
    end

    test "distinct fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.id == ^kept.id,
          distinct: fragment("?", author.name),
          select: author.id
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "order_by fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.id == ^kept.id,
          order_by: fragment("?", author.id),
          select: author.id
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "group_by fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      _kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.test_location_id == ^location.id,
          group_by: fragment("?", author.test_location_id),
          select: count(author.id)
        )

      assert_raw_sql_read_requires_opt(query, [1])
    end

    test "having fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      _kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.test_location_id == ^location.id,
          group_by: author.test_location_id,
          having: fragment("count(?) > 0", author.id),
          select: author.test_location_id
        )

      assert_raw_sql_read_requires_opt(query, [location.id])
    end

    test "limit fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.test_location_id == ^location.id,
          order_by: author.id,
          limit: fragment("?", ^1),
          select: author.id
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "offset fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      _first = insert_author(location)
      second = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.test_location_id == ^location.id,
          order_by: author.id,
          offset: fragment("?", ^1),
          select: author.id
        )

      assert_raw_sql_read_requires_opt(query, [second.id])
    end

    test "join on fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(location in TestLocation,
          where: location.id == ^location.id,
          join: author in TestAuthor,
          on: fragment("? = ?", author.test_location_id, location.id),
          select: author.id
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "window fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      _kept = insert_author(location)

      query =
        from(author in TestAuthor,
          where: author.test_location_id == ^location.id,
          windows: [
            authors: [
              partition_by: fragment("?", author.test_location_id),
              order_by: author.id
            ]
          ],
          select: over(row_number(), :authors)
        )

      assert_raw_sql_read_requires_opt(query, [1])
    end

    test "CTE-contained fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      _gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      cte =
        from(author in TestAuthor,
          where: fragment("? = ?", author.test_location_id, ^location.id),
          select: %{id: author.id}
        )

      query =
        from(row in "visible_authors_with_fragments",
          order_by: field(row, :id),
          select: field(row, :id)
        )
        |> with_cte("visible_authors_with_fragments", as: ^cte)

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "combination query fragments raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query_a =
        from(author in TestAuthor,
          where: fragment("? = ?", author.id, ^kept.id),
          select: author.id
        )

      query_b =
        from(author in TestAuthor,
          where: author.id == ^kept.id,
          select: author.id
        )

      query =
        query_a
        |> union_all(^query_b)

      assert_raw_sql_read_requires_opt(query, [kept.id, kept.id])
    end

    test "fragment-backed root sources raise by default and allow_raw_sql opts in" do
      query =
        from(row in fragment("select ?::integer as id", ^123),
          select: row.id
        )

      assert_raw_sql_read_requires_opt(query, [123])
    end

    test "fragment-backed join sources raise by default and allow_raw_sql opts in" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(location in TestLocation,
          where: location.id == ^location.id,
          join:
            row in fragment(
              "select ?::integer as test_location_id, ?::integer as id",
              ^location.id,
              ^kept.id
            ),
          on: row.test_location_id == location.id,
          select: row.id
        )

      assert_raw_sql_read_requires_opt(query, [kept.id])
    end

    test "fragment-backed CTE definitions raise by default and allow_raw_sql opts in" do
      query =
        from(row in "raw_author_ids",
          select: field(row, :id)
        )
        |> with_cte("raw_author_ids", as: fragment("select ?::integer as id", ^321))

      assert_raw_sql_read_requires_opt(query, [321])
    end
  end

  describe "schema-less source policy" do
    test "schema-less root sources raise unless allow_schema_less_sources opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      query =
        from(row in "test_authors",
          order_by: field(row, :id),
          select: field(row, :id)
        )

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query)
      end

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query, with_deleted: true)
      end

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query, allow_raw_sql: true)
      end

      assert Repo.all(query, allow_schema_less_sources: true) == [gone.id, kept.id]
    end

    test "schema-less join sources raise unless allow_schema_less_sources opts in" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      query =
        from(location in TestLocation,
          where: location.id == ^location.id,
          join: row in "test_authors",
          on: field(row, :test_location_id) == location.id,
          order_by: field(row, :id),
          select: field(row, :id)
        )

      assert_raise ArgumentError, ~r/schema-less join sources like "test_authors"/, fn ->
        Repo.all(query)
      end

      assert_raise ArgumentError, ~r/schema-less join sources like "test_authors"/, fn ->
        Repo.all(query, with_deleted: true)
      end

      assert_raise ArgumentError, ~r/schema-less join sources like "test_authors"/, fn ->
        Repo.all(query, allow_raw_sql: true)
      end

      assert Repo.all(query, allow_schema_less_sources: true) == [gone.id, kept.id]
    end

    test "queries with raw SQL and schema-less sources require both opts" do
      location = insert_location()
      kept = insert_author(location)

      query =
        from(row in "test_authors",
          where: fragment("? = ?", field(row, :id), ^kept.id),
          select: field(row, :id)
        )

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.all(query)
      end

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.all(query, allow_schema_less_sources: true)
      end

      assert_raise ArgumentError, ~r/schema-less sources like "test_authors"/, fn ->
        Repo.all(query, allow_raw_sql: true)
      end

      assert Repo.all(query, allow_raw_sql: true, allow_schema_less_sources: true) == [kept.id]
    end

    test "schema-attached tuple roots behave like schema-aware sources" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      query =
        from(author in {"test_authors", TestAuthor},
          order_by: author.id,
          select: author.id
        )

      assert Repo.all(query) == [kept.id]
      assert Repo.all(query, with_deleted: true) == [gone.id, kept.id]
    end

    test "schema-attached tuple joins behave like schema-aware sources" do
      location = insert_location()
      gone = insert_author(location, %{deleted_at: now()})
      kept = insert_author(location)

      query =
        from(location in TestLocation,
          where: location.id == ^location.id,
          join: author in {"test_authors", TestAuthor},
          on: author.test_location_id == location.id,
          order_by: author.id,
          select: author.id
        )

      assert Repo.all(query) == [kept.id]
      assert Repo.all(query, with_deleted: true) == [gone.id, kept.id]
    end
  end

  describe "direct raw SQL policy" do
    test "Repo.query raises by default and allow_raw_sql opts in" do
      assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
        Repo.query("SELECT $1::integer", [42])
      end

      assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
        Repo.query("SELECT $1::integer", [42], allow_schema_less_sources: true)
      end

      assert {:ok, %{rows: [[42]]}} =
               Repo.query("SELECT $1::integer", [42],
                 allow_raw_sql: true,
                 allow_schema_less_sources: true
               )
    end

    test "Repo.query! raises by default and allow_raw_sql opts in" do
      assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
        Repo.query!("SELECT $1::integer", [42])
      end

      assert %{rows: [[42]]} = Repo.query!("SELECT $1::integer", [42], allow_raw_sql: true)
    end

    test "Repo.query_many raises by default and delegates when allow_raw_sql opts in" do
      assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
        Repo.query_many("SELECT $1::integer", [42])
      end

      assert_raise RuntimeError, ~r/query_many is not supported in the PostgreSQL adapter/, fn ->
        Repo.query_many("SELECT $1::integer", [42], allow_raw_sql: true)
      end
    end

    test "Repo.query_many! raises by default and delegates when allow_raw_sql opts in" do
      assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
        Repo.query_many!("SELECT $1::integer", [42])
      end

      assert_raise RuntimeError, ~r/query_many is not supported in the PostgreSQL adapter/, fn ->
        Repo.query_many!("SELECT $1::integer", [42], allow_raw_sql: true)
      end
    end

    test "raw SQL streams raise by default and allow_raw_sql opts in" do
      assert_raise ArgumentError, ~r/raw SQL calls are not allowed/, fn ->
        Repo.stream("SELECT $1::integer", [42], [])
      end

      assert {:ok, [%{rows: [[42]]}]} =
               Repo.transact(fn ->
                 result =
                   Repo.stream("SELECT $1::integer", [42], allow_raw_sql: true)
                   |> Enum.to_list()

                 {:ok, result}
               end)
    end
  end

  describe "soft_delete_all and hard delete escape hatches" do
    test "soft_delete_all respects the query scope" do
      location1 = insert_location()
      location2 = insert_location()
      _author1 = insert_author(location1)
      _author2 = insert_author(location1)
      author3 = insert_author(location2)

      assert Repo.soft_delete_all(
               from(author in TestAuthor, where: author.test_location_id == ^location1.id)
             ) ==
               {2, nil}

      assert Repo.all(from(author in TestAuthor, where: author.test_location_id == ^location1.id)) ==
               []

      assert Repo.all(from(author in TestAuthor, where: author.test_location_id == ^location2.id)) ==
               [author3]
    end

    test "soft_delete_all and hard_delete_all return {count, nil} without a select" do
      soft_location = insert_location()
      hard_location = insert_location()

      insert_author(soft_location)
      insert_author(soft_location)
      insert_author(hard_location)
      insert_author(hard_location)

      assert Repo.soft_delete_all(
               from(author in TestAuthor, where: author.test_location_id == ^soft_location.id)
             ) == {2, nil}

      assert Repo.hard_delete_all(
               from(author in TestAuthor, where: author.test_location_id == ^hard_location.id)
             ) == {2, nil}
    end

    test "soft_delete_all and hard_delete_all return selected rows when a select is supplied" do
      soft_location = insert_location()
      soft_control_location = insert_location()
      hard_location = insert_location()
      hard_control_location = insert_location()

      for location <- [soft_location, soft_control_location, hard_location, hard_control_location] do
        insert_author(location, %{name: "Alpha"})
        insert_author(location, %{name: "Beta"})
      end

      soft_query =
        from(author in TestAuthor,
          where: author.test_location_id == ^soft_location.id,
          select: author.name
        )

      soft_control_query =
        from(author in TestAuthor,
          where: author.test_location_id == ^soft_control_location.id,
          select: author.name
        )

      assert {2, soft_returned} = Repo.soft_delete_all(soft_query)

      assert {2, expected_soft_returned} =
               Repo.update_all(soft_control_query, set: [deleted_at: DateTime.utc_now()])

      assert normalize_bulk_return(soft_returned) ==
               normalize_bulk_return(expected_soft_returned)

      hard_query =
        from(author in TestAuthor,
          where: author.test_location_id == ^hard_location.id,
          select: author.name
        )

      hard_control_query =
        from(author in TestAuthor,
          where: author.test_location_id == ^hard_control_location.id,
          select: author.name
        )

      assert {2, hard_returned} = Repo.hard_delete_all(hard_query)

      assert {2, expected_hard_returned} =
               apply(Repo, :delete_all, [hard_control_query, [__hard_delete__: true]])

      assert normalize_bulk_return(hard_returned) ==
               normalize_bulk_return(expected_hard_returned)
    end

    test "soft_delete_all raises for schema-less source queries" do
      location = insert_location()
      author = insert_author(location)

      query =
        from(row in "test_authors",
          where: field(row, :id) == ^author.id
        )

      assert_raise ArgumentError, ~r/soft_delete_all\/3 requires a schema-aware source/, fn ->
        Repo.soft_delete_all(query)
      end

      assert_raise ArgumentError, ~r/soft_delete_all\/3 requires a schema-aware source/, fn ->
        Repo.soft_delete_all(query, allow_raw_sql: true)
      end

      assert_raise ArgumentError, ~r/soft_delete_all\/3 requires a schema-aware source/, fn ->
        Repo.soft_delete_all(query, allow_schema_less_sources: true)
      end

      assert_raise ArgumentError, ~r/soft_delete_all\/3 requires a schema-aware source/, fn ->
        Repo.soft_delete_all(query, allow_raw_sql: true, allow_schema_less_sources: true)
      end
    end

    test "soft_delete_all preserves allow_schema_less_sources for internal update_all" do
      location = insert_location()
      author = insert_author(location)

      query =
        from(location in TestLocation,
          join: author in "test_authors",
          on: field(author, :test_location_id) == location.id,
          where: location.id == ^location.id and field(author, :id) == ^author.id
        )

      assert_raise ArgumentError, ~r/schema-less join sources like "test_authors"/, fn ->
        Repo.soft_delete_all(query, cascade: false)
      end

      assert Repo.soft_delete_all(query, cascade: false, allow_schema_less_sources: true) ==
               {1, nil}

      assert Repo.get(TestLocation, location.id) == nil
      assert Repo.get(TestLocation, location.id, with_deleted: true).deleted_at != nil
    end

    test "soft_delete_all raises for fragment-backed roots even when raw SQL is allowed" do
      query =
        from(row in fragment("select ?::integer as id", ^123),
          where: row.id == ^123
        )

      assert_raise ArgumentError, ~r/soft_delete_all\/3 requires a schema-aware source/, fn ->
        Repo.soft_delete_all(query, allow_raw_sql: true)
      end
    end

    test "soft_delete_all raises for fragment predicates unless allow_raw_sql opts in" do
      location = insert_location()
      author = insert_author(location)

      query =
        from(author in TestAuthor,
          where: fragment("? = ?", author.id, ^author.id)
        )

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.soft_delete_all(query)
      end

      assert Repo.soft_delete_all(query, allow_raw_sql: true) == {1, nil}
      assert Repo.get(TestAuthor, author.id) == nil
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deleted_at != nil
    end

    test "soft_delete_all raises for fragment joins unless allow_raw_sql opts in" do
      location = insert_location()
      author = insert_author(location)

      query =
        from(author in TestAuthor,
          join: location in TestLocation,
          on: fragment("? = ?", author.test_location_id, location.id),
          where: author.id == ^author.id
        )

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.soft_delete_all(query)
      end

      assert Repo.soft_delete_all(query, allow_raw_sql: true) == {1, nil}
      assert Repo.get(TestAuthor, author.id) == nil
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deleted_at != nil
    end

    test "soft_delete_all raises for subquery roots" do
      location = insert_location()
      _author = insert_author(location)

      inner =
        from(active_author in TestAuthor,
          where: active_author.test_location_id == ^location.id,
          select: active_author
        )

      query = from(author in subquery(inner))

      assert_raise ArgumentError,
                   ~r/soft_delete_all\/3 does not support subquery roots.*update_all cannot target/u,
                   fn ->
                     Repo.soft_delete_all(query)
                   end
    end

    test "schema-aware tuple sources are supported by soft_delete_all" do
      location = insert_location()
      author = insert_author(location)

      query =
        from(author in {"test_authors", TestAuthor},
          where: author.id == ^author.id
        )

      assert Repo.soft_delete_all(query) == {1, nil}
      assert Repo.get(TestAuthor, author.id) == nil
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deleted_at != nil
    end

    test "soft_delete_all passes repo prefix opts to update_all on the non-cascade path" do
      prefix = create_tenant_prefix(~w(test_locations test_authors))
      location = insert_location(%{address: "Tenant location"}, prefix: prefix)
      author = insert_author(location, %{name: "Tenant author"}, prefix: prefix)

      query = from(author in TestAuthor, where: author.id == ^author.id)

      assert Repo.soft_delete_all(query,
               cascade: false,
               prefix: prefix,
               reason: "Tenant cleanup"
             ) == {1, nil}

      assert Repo.get(TestAuthor, author.id, prefix: prefix) == nil

      assert Repo.get(TestAuthor, author.id, prefix: prefix, with_deleted: true).deletion_reason ==
               "Tenant cleanup"
    end

    test "hard_delete_all remains available for schema-less source queries" do
      Repo.insert_all("bypass_only_records", [%{label: "one"}, %{label: "two"}])

      assert Repo.hard_delete_all(from(row in "bypass_only_records")) == {2, nil}

      assert Repo.all(
               from(row in "bypass_only_records",
                 order_by: field(row, :label),
                 select: field(row, :label)
               ),
               with_deleted: true
             ) == []
    end

    test "hard_delete and hard_delete_all remove rows physically" do
      location = insert_location()
      author1 = insert_author(location)
      author2 = insert_author(location)
      _gone = insert_author(location, %{deleted_at: now()})

      assert {:ok, _} = Repo.hard_delete(author1)
      assert Repo.get(TestAuthor, author1.id, with_deleted: true) == nil

      assert Repo.hard_delete_all(from(author in TestAuthor, where: author.id == ^author2.id)) ==
               {1, nil}

      assert Repo.get(TestAuthor, author2.id, with_deleted: true) == nil
      assert length(Repo.all(TestAuthor, with_deleted: true)) == 1
    end

    test "delete, delete!, and delete_all raise unless bypassed" do
      location = insert_location()
      author = insert_author(location)

      assert_raise ArgumentError, ~r/Repo.delete\/1 is disabled/, fn ->
        apply(Repo, :delete, [author])
      end

      assert_raise ArgumentError, ~r/Repo.delete!\/1 is disabled/, fn ->
        apply(Repo, :delete!, [author])
      end

      assert_raise ArgumentError, ~r/Repo.delete_all\/1 is disabled/, fn ->
        apply(Repo, :delete_all, [from(author in TestAuthor)])
      end
    end
  end

  describe "single-row soft delete APIs" do
    test "soft_delete hides the row by default and with_deleted reveals it" do
      location = insert_location()
      author = insert_author(location)

      assert {:ok, deleted} = Repo.soft_delete(author)
      assert deleted.id == author.id
      assert deleted.deleted_at != nil

      assert Repo.get(TestAuthor, author.id) == nil
      assert Repo.get(TestAuthor, author.id, with_deleted: true).id == author.id
    end

    test "soft_delete returns an updated in-memory struct and unloads associations" do
      original_address = "Original address"
      updated_address = "Updated in database"
      location = insert_location(%{address: original_address})
      author = insert_author(location)
      location = Repo.preload(location, :test_authors)

      assert Enum.map(location.test_authors, & &1.id) == [author.id]

      # Mutate the row after loading the struct so this test proves the return
      # value came from memory rather than from a fresh database load.
      Repo.update_all(
        from(test_location in TestLocation, where: test_location.id == ^location.id),
        set: [address: updated_address]
      )

      assert {:ok, deleted} =
               Repo.soft_delete(
                 location,
                 cascade: false,
                 reason: "Archive request",
                 reload_after_delete: false
               )

      assert deleted.deleted_at != nil
      assert deleted.deletion_reason == "Archive request"
      assert deleted.address == original_address
      assert %Ecto.Association.NotLoaded{} = deleted.test_authors

      reloaded = Repo.get(TestLocation, location.id, with_deleted: true)
      assert reloaded.address == updated_address
      assert reloaded.deleted_at == deleted.deleted_at
      assert reloaded.deletion_reason == deleted.deletion_reason
    end

    test "soft_delete can load the deleted struct from the database per call" do
      original_address = "Original address"
      updated_address = "Updated in database"
      location = insert_location(%{address: original_address})
      author = insert_author(location)
      location = Repo.preload(location, :test_authors)

      assert Enum.map(location.test_authors, & &1.id) == [author.id]

      # This is the inverse of the in-memory test: a fresh load should see
      # database changes made after the original struct was loaded.
      Repo.update_all(
        from(test_location in TestLocation, where: test_location.id == ^location.id),
        set: [address: updated_address]
      )

      assert {:ok, deleted} =
               Repo.soft_delete(location, cascade: false, reload_after_delete: true)

      assert deleted.deleted_at != nil
      assert deleted.address == updated_address
      assert %Ecto.Association.NotLoaded{} = deleted.test_authors

      assert Repo.get(TestLocation, location.id, with_deleted: true).deleted_at ==
               deleted.deleted_at
    end

    test "soft_delete uses the loaded struct prefix on the non-cascade path" do
      prefix = create_tenant_prefix(~w(test_locations))
      inserted = insert_location(%{address: "Tenant struct"}, prefix: prefix)
      location = Repo.get!(TestLocation, inserted.id, prefix: prefix)

      assert location.__meta__.prefix == prefix

      assert {:ok, deleted} =
               Repo.soft_delete(location,
                 cascade: false,
                 reason: "Tenant struct cleanup"
               )

      assert deleted.deleted_at != nil
      assert Repo.get(TestLocation, location.id, prefix: prefix) == nil

      assert Repo.get(TestLocation, location.id, prefix: prefix, with_deleted: true).deletion_reason ==
               "Tenant struct cleanup"
    end

    test "soft_delete honors explicit prefix over loaded struct prefix" do
      loaded_prefix = create_tenant_prefix(~w(test_locations))
      explicit_prefix = create_tenant_prefix(~w(test_locations))
      loaded_location = insert_location(%{address: "Loaded tenant"}, prefix: loaded_prefix)
      timestamp = DateTime.utc_now()

      assert {1, nil} =
               Repo.insert_all(
                 TestLocation,
                 [
                   %{
                     id: loaded_location.id,
                     address: "Explicit tenant",
                     deleted_at: nil,
                     inserted_at: timestamp,
                     updated_at: timestamp
                   }
                 ],
                 prefix: explicit_prefix
               )

      location = Repo.get!(TestLocation, loaded_location.id, prefix: loaded_prefix)

      assert location.__meta__.prefix == loaded_prefix

      assert {:ok, _deleted} =
               Repo.soft_delete(location,
                 cascade: false,
                 prefix: explicit_prefix,
                 reason: "Explicit prefix cleanup"
               )

      assert Repo.get!(TestLocation, location.id, prefix: loaded_prefix).deleted_at == nil
      assert Repo.get(TestLocation, location.id, prefix: explicit_prefix) == nil

      assert Repo.get(TestLocation, location.id, prefix: explicit_prefix, with_deleted: true).deletion_reason ==
               "Explicit prefix cleanup"
    end

    test "soft_delete reloads from the same prefix when reload_after_delete is true" do
      prefix = create_tenant_prefix(~w(test_locations))
      inserted = insert_location(%{address: "Original tenant address"}, prefix: prefix)

      Repo.update_all(
        from(test_location in TestLocation, where: test_location.id == ^inserted.id),
        [set: [address: "Updated tenant address"]],
        prefix: prefix
      )

      location = Repo.get!(TestLocation, inserted.id, prefix: prefix)

      assert {:ok, deleted} =
               Repo.soft_delete(location,
                 cascade: false,
                 reload_after_delete: true
               )

      assert deleted.address == "Updated tenant address"
      assert deleted.__meta__.prefix == prefix
      assert deleted.deleted_at != nil
    end

    test "soft_delete respects repo config and explicit reload_after_delete overrides" do
      repo_config = Application.fetch_env!(:lazarus, Repo)
      on_exit(fn -> Application.put_env(:lazarus, Repo, repo_config) end)
      Application.put_env(:lazarus, Repo, Keyword.put(repo_config, :reload_after_delete, true))

      config_location = insert_location(%{address: "Config original address"})
      _config_author = insert_author(config_location)
      config_location = Repo.preload(config_location, :test_authors)

      Repo.update_all(
        from(test_location in TestLocation, where: test_location.id == ^config_location.id),
        set: [address: "Config updated address"]
      )

      assert {:ok, config_deleted} =
               Repo.soft_delete(config_location, cascade: false)

      assert config_deleted.deleted_at != nil
      assert config_deleted.address == "Config updated address"
      assert %Ecto.Association.NotLoaded{} = config_deleted.test_authors

      override_location = insert_location(%{address: "Override original address"})
      _override_author = insert_author(override_location)
      override_location = Repo.preload(override_location, :test_authors)

      Repo.update_all(
        from(test_location in TestLocation, where: test_location.id == ^override_location.id),
        set: [address: "Override updated address"]
      )

      assert {:ok, override_deleted} =
               Repo.soft_delete(
                 override_location,
                 cascade: false,
                 reload_after_delete: false
               )

      assert override_deleted.deleted_at != nil
      assert override_deleted.address == "Override original address"
      assert %Ecto.Association.NotLoaded{} = override_deleted.test_authors
    end

    test "soft_delete is idempotent on an already deleted struct" do
      location = insert_location()
      author = insert_author(location)

      {:ok, first} = Repo.soft_delete(author)
      assert Repo.soft_delete(first) == {:error, :not_found}
    end

    test "soft_delete and soft_delete_all persist deletion_reason" do
      location = insert_location()
      author1 = insert_author(location)
      author2 = insert_author(location)

      assert {:ok, deleted} = Repo.soft_delete(author1, reason: "User requested closure")
      assert deleted.deletion_reason == "User requested closure"

      assert Repo.soft_delete_all(from(author in TestAuthor, where: author.id == ^author2.id),
               reason: "Bulk cleanup"
             ) == {1, nil}

      reasons =
        Repo.all(from(author in TestAuthor, order_by: author.id), with_deleted: true)
        |> Enum.map(& &1.deletion_reason)

      assert reasons == ["User requested closure", "Bulk cleanup"]
    end

    test "soft_delete with cascade: false persists deletion_reason on the non-cascading path" do
      location = insert_location()

      assert {:ok, deleted_location} =
               Repo.soft_delete(location, cascade: false, reason: "Archive request")

      assert deleted_location.deletion_reason == "Archive request"
      assert Repo.get(TestLocation, location.id) == nil

      assert Repo.get(TestLocation, location.id, with_deleted: true).deletion_reason ==
               "Archive request"
    end

    test "soft_delete leaves associated rows untouched by default" do
      location = insert_location()
      author = insert_author(location)

      assert {:ok, deleted_location} = Repo.soft_delete(location)

      assert deleted_location.deleted_at != nil
      assert Repo.get(TestLocation, location.id) == nil
      assert Repo.get!(TestAuthor, author.id).id == author.id
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deleted_at == nil
    end

    test "soft_delete with cascade: false returns not_found for already deleted rows" do
      location = insert_location()

      assert {:ok, first} = Repo.soft_delete(location, cascade: false)

      reloaded = Repo.get!(TestLocation, location.id, with_deleted: true)

      assert first.deleted_at != nil
      assert Repo.soft_delete(reloaded, cascade: false) == {:error, :not_found}
    end

    test "soft_delete with cascade: false returns not_found when the row no longer exists" do
      location = insert_location()
      assert {:ok, _} = Repo.hard_delete(location)

      assert Repo.soft_delete(location, cascade: false) == {:error, :not_found}
    end

    test "soft_delete with cascade: true returns not_found for already deleted rows" do
      location = insert_location()
      author = insert_author(location)

      assert {:ok, first} = Repo.soft_delete(location, cascade: true)

      reloaded = Repo.get!(TestLocation, location.id, with_deleted: true)

      assert first.deleted_at != nil
      assert Repo.get(TestAuthor, author.id) == nil
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deleted_at != nil
      assert Repo.soft_delete(reloaded, cascade: true) == {:error, :not_found}
    end

    test "soft_delete with cascade: true does not cascade from an already deleted parent" do
      location = insert_location(%{deleted_at: now(), deletion_reason: "Already archived"})
      author = insert_author(location)

      assert Repo.soft_delete(location, cascade: true, reason: "Repeat archive") ==
               {:error, :not_found}

      assert Repo.get!(TestAuthor, author.id).id == author.id
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deleted_at == nil
      assert Repo.get(TestAuthor, author.id, with_deleted: true).deletion_reason == nil
    end

    test "soft_delete with cascade: true returns not_found when the row no longer exists" do
      location = insert_location()
      assert {:ok, _} = Repo.hard_delete(location)

      assert Repo.soft_delete(location, cascade: true) == {:error, :not_found}
    end

    test "soft_delete! rolls back with the transaction and raises on double delete" do
      location = insert_location()
      author = insert_author(location)

      assert_raise RuntimeError, "boom", fn ->
        Repo.transact(fn ->
          _ = Repo.soft_delete!(author)
          raise "boom"
        end)
      end

      assert Repo.get!(TestAuthor, author.id).id == author.id
      first = Repo.soft_delete!(author)

      assert_raise ArgumentError, ~r/cannot soft-delete an already deleted record/, fn ->
        Repo.soft_delete!(first)
      end
    end

    test "soft_delete! with cascade: false raises on repeated deletes too" do
      location = insert_location()
      first = Repo.soft_delete!(location, cascade: false)

      assert_raise ArgumentError, ~r/cannot soft-delete an already deleted record/, fn ->
        Repo.soft_delete!(first, cascade: false)
      end
    end
  end

  describe "bypass whitelists and nested preload options" do
    test "bypassed schemas allow delete and delete! for structs and changesets" do
      struct_record = %BypassSchema{label: "struct"} |> Repo.insert!()
      changeset_record = %BypassSchema{label: "changeset"} |> Repo.insert!()
      bang_struct_record = %BypassSchema{label: "bang struct"} |> Repo.insert!()
      bang_changeset_record = %BypassSchema{label: "bang changeset"} |> Repo.insert!()

      assert {:ok, %BypassSchema{id: struct_id}} = apply(Repo, :delete, [struct_record])

      assert {:ok, %BypassSchema{id: changeset_id}} =
               apply(Repo, :delete, [Ecto.Changeset.change(changeset_record)])

      assert %BypassSchema{id: bang_struct_id} = apply(Repo, :delete!, [bang_struct_record])

      assert %BypassSchema{id: bang_changeset_id} =
               apply(Repo, :delete!, [Ecto.Changeset.change(bang_changeset_record)])

      assert Repo.get(BypassSchema, struct_id) == nil
      assert Repo.get(BypassSchema, changeset_id) == nil
      assert Repo.get(BypassSchema, bang_struct_id) == nil
      assert Repo.get(BypassSchema, bang_changeset_id) == nil
    end

    test "bypassed schemas cover schema-aware queries and tables cover schema-less ones" do
      schema_query_record = %BypassSchema{label: "schema query"} |> Repo.insert!()
      schema_source_record = %BypassSchema{label: "schema source"} |> Repo.insert!()
      _schema_module_record = %BypassSchema{label: "schema module"} |> Repo.insert!()
      Repo.insert_all("bypass_only_records", [%{label: "table"}])

      assert apply(Repo, :delete_all, [
               from(row in BypassSchema, where: row.id == ^schema_query_record.id)
             ]) == {1, nil}

      assert apply(Repo, :delete_all, [
               from(row in "bypass_schema_records",
                 where: field(row, :id) == ^schema_source_record.id
               )
             ]) == {1, nil}

      assert apply(Repo, :delete_all, [BypassSchema]) == {1, nil}
      assert apply(Repo, :delete_all, [from(row in "bypass_only_records")]) == {1, nil}
    end

    test "bypassed tables and schema source tables skip read-side raw source filtering" do
      schema_record = %BypassSchema{label: "schema source read"} |> Repo.insert!()
      Repo.insert_all("bypass_only_records", [%{label: "table read"}])

      schema_source_query =
        from(row in "bypass_schema_records",
          where: field(row, :id) == ^schema_record.id,
          select: field(row, :label)
        )

      table_query =
        from(row in "bypass_only_records",
          select: field(row, :label)
        )

      assert Repo.all(schema_source_query) == ["schema source read"]
      assert Repo.all(table_query) == ["table read"]
    end

    test "bypassed root sources allow fragments without allow_raw_sql" do
      schema_record = %BypassSchema{label: "schema fragment read"} |> Repo.insert!()
      Repo.insert_all("bypass_only_records", [%{label: "table fragment read"}])

      schema_query =
        from(row in BypassSchema,
          where: fragment("? = ?", row.id, ^schema_record.id),
          select: row.label
        )

      schema_source_query =
        from(row in "bypass_schema_records",
          where: fragment("? = ?", field(row, :id), ^schema_record.id),
          select: field(row, :label)
        )

      table_query =
        from(row in "bypass_only_records",
          where: fragment("? = ?", field(row, :label), ^"table fragment read"),
          select: field(row, :label)
        )

      assert Repo.all(schema_query) == ["schema fragment read"]
      assert Repo.all(schema_source_query) == ["schema fragment read"]
      assert Repo.all(table_query) == ["table fragment read"]
    end

    test "bypassed tables skip read-side raw join filtering" do
      active_location = insert_location()
      deleted_location = insert_location(%{deleted_at: now()})
      Repo.insert_all("bypass_only_records", [%{label: "joined table"}])

      query =
        from(location in TestLocation,
          where: location.id in ^[active_location.id, deleted_location.id],
          join: row in "bypass_only_records",
          on: true,
          select: {location.id, field(row, :label)}
        )

      # bypassed join is allowed and the non-bypassed root is still filtered.
      assert Repo.all(query) == [{active_location.id, "joined table"}]
    end

    test "bypassed raw joins do not allow unrelated fragments" do
      active_location = insert_location()
      Repo.insert_all("bypass_only_records", [%{label: "joined table"}])

      query =
        from(location in TestLocation,
          where: fragment("? = ?", location.id, ^active_location.id),
          join: row in "bypass_only_records",
          on: true,
          select: {location.id, field(row, :label)}
        )

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.all(query)
      end
    end

    test "with_deleted: true applies across nested preloads" do
      location = insert_location(%{deleted_at: now()})
      author_gone = insert_author(location, %{deleted_at: now()})
      author_kept = insert_author(location)

      base = Repo.get!(TestAuthor, author_kept.id) |> Repo.preload(:test_location)
      assert base.test_location == nil

      loaded =
        Repo.get!(TestAuthor, author_kept.id)
        |> Repo.preload([test_location: [:test_authors]], with_deleted: true)

      assert loaded.test_location.id == location.id

      assert Enum.sort(Enum.map(loaded.test_location.test_authors, & &1.id)) ==
               Enum.sort([author_gone.id, author_kept.id])
    end
  end

  describe "cascading soft deletes" do
    test "soft_delete_all with cascade: true cascades to associated authors" do
      location = insert_location()
      author1 = insert_author(location)
      author2 = insert_author(location)

      assert Repo.soft_delete_all(
               from(location in TestLocation, where: location.id == ^location.id),
               cascade: true
             ) == {1, nil}

      assert Repo.get(TestLocation, location.id) == nil
      assert Repo.get(TestLocation, location.id, with_deleted: true).deleted_at != nil

      assert Repo.all(from(author in TestAuthor, where: author.test_location_id == ^location.id)) ==
               []

      deleted_authors =
        Repo.all(from(author in TestAuthor, where: author.test_location_id == ^location.id),
          with_deleted: true
        )

      assert Enum.sort(Enum.map(deleted_authors, & &1.id)) == Enum.sort([author1.id, author2.id])
      assert Enum.all?(deleted_authors, &(&1.deleted_at != nil))
    end

    test "soft_delete_all with cascade: true cascades through self-referential children" do
      root = insert_tree_node(%{name: "Root"})
      child = insert_tree_node(%{name: "Child", parent_id: root.id})
      grandchild = insert_tree_node(%{name: "Grandchild", parent_id: child.id})
      unrelated = insert_tree_node(%{name: "Unrelated"})

      assert Repo.soft_delete_all(
               from(node in TestTreeNode, where: node.id == ^root.id),
               cascade: true,
               reason: "Tree archived"
             ) == {1, nil}

      assert Repo.get(TestTreeNode, root.id) == nil
      assert Repo.get(TestTreeNode, child.id) == nil
      assert Repo.get(TestTreeNode, grandchild.id) == nil
      assert Repo.get!(TestTreeNode, unrelated.id).deleted_at == nil

      deleted_nodes =
        Enum.map([root, child, grandchild], fn node ->
          Repo.get!(TestTreeNode, node.id, with_deleted: true)
        end)

      assert Enum.all?(deleted_nodes, &(&1.deleted_at != nil))
      assert Enum.all?(deleted_nodes, &(&1.deletion_reason == "Tree archived"))
    end

    test "self-referential cascade stops cleanly when an exhausted-depth leaf has no rows" do
      root = insert_tree_node(%{name: "Depth root"})
      child = insert_tree_node(%{name: "Depth child", parent_id: root.id})

      assert Repo.soft_delete_all(
               from(node in TestTreeNode, where: node.id == ^root.id),
               cascade: true,
               cascade_depth: 2
             ) == {1, nil}

      assert Repo.get(TestTreeNode, root.id) == nil
      assert Repo.get(TestTreeNode, child.id) == nil
    end

    test "cascade is disabled by default and associations can be skipped" do
      location1 = insert_location()
      author1 = insert_author(location1)

      assert Repo.soft_delete_all(
               from(location in TestLocation, where: location.id == ^location1.id)
             ) == {1, nil}

      assert Repo.get(TestAuthor, author1.id) != nil

      location2 = insert_location()
      author2 = insert_author(location2)

      assert Repo.soft_delete_all(
               from(location in TestLocation, where: location.id == ^location2.id),
               cascade: true,
               skip_associations: [:test_authors],
               reason: "Cleanup"
             ) == {1, nil}

      assert Repo.get(TestLocation, location2.id, with_deleted: true).deletion_reason == "Cleanup"
      assert Repo.get(TestAuthor, author2.id) != nil
    end

    test "single-struct soft_delete and soft_delete! support cascading" do
      location1 = insert_location()
      author1 = insert_author(location1)

      {:ok, deleted_location1} =
        Repo.soft_delete(location1, cascade: true, reason: "User request")

      assert deleted_location1.deletion_reason == "User request"

      assert Repo.get(TestAuthor, author1.id, with_deleted: true).deletion_reason ==
               "User request"

      location2 = insert_location()
      _author2 = insert_author(location2)
      deleted_location2 = Repo.soft_delete!(location2, cascade: true)
      assert deleted_location2.deleted_at != nil
    end

    test "single-struct soft_delete cascades through self-referential children" do
      root = insert_tree_node(%{name: "Single root"})
      child = insert_tree_node(%{name: "Single child", parent_id: root.id})
      grandchild = insert_tree_node(%{name: "Single grandchild", parent_id: child.id})

      assert {:ok, deleted_root} =
               Repo.soft_delete(root, cascade: true, reason: "Single tree archived")

      assert deleted_root.deleted_at != nil
      assert deleted_root.deletion_reason == "Single tree archived"
      assert Repo.get(TestTreeNode, child.id) == nil
      assert Repo.get(TestTreeNode, grandchild.id) == nil

      deleted_nodes =
        Enum.map([child, grandchild], fn node ->
          Repo.get!(TestTreeNode, node.id, with_deleted: true)
        end)

      assert Enum.all?(deleted_nodes, &(&1.deleted_at != nil))
      assert Enum.all?(deleted_nodes, &(&1.deletion_reason == "Single tree archived"))
    end

    test "single-struct soft_delete with preloaded associations returns those associations as NotLoaded" do
      post = insert_post()
      comment1 = insert_comment(post)
      comment2 = insert_comment(post)

      post = Repo.preload(post, :test_comments)

      assert Enum.sort(Enum.map(post.test_comments, & &1.id)) ==
               Enum.sort([comment1.id, comment2.id])

      assert {:ok, deleted_post} =
               Repo.soft_delete(
                 post,
                 reason: "deleted by user",
                 cascade: true,
                 reload_after_delete: false
               )

      assert deleted_post.deleted_at
      assert deleted_post.deletion_reason == "deleted by user"
      assert %Ecto.Association.NotLoaded{} = deleted_post.test_comments
    end

    test "cascade ignores associations without on_delete: :delete_all" do
      parent = %TestParent{name: "Parent without cascade"} |> Repo.insert!()
      soft_child = %TestChild{name: "Soft Child", parent_id: parent.id} |> Repo.insert!()
      hard_child = %TestChild{name: "Hard Child", parent_hard_id: parent.id} |> Repo.insert!()

      assert Repo.soft_delete_all(
               from(test_parent in TestParent, where: test_parent.id == ^parent.id),
               cascade: true,
               reason: "Parent archived"
             ) == {1, nil}

      assert Repo.get(TestParent, parent.id) == nil

      assert Repo.get(TestParent, parent.id, with_deleted: true).deletion_reason ==
               "Parent archived"

      assert Repo.get!(TestChild, soft_child.id).id == soft_child.id
      assert Repo.get!(TestChild, hard_child.id).id == hard_child.id
      assert Repo.get(TestChild, soft_child.id, with_deleted: true).deleted_at == nil
      assert Repo.get(TestChild, hard_child.id, with_deleted: true).deleted_at == nil
    end

    test "soft-delete cascade treats on_delete: :nilify_all as a noop" do
      parent = insert_cascade_parent()
      parent_id = parent.id
      nilify_child = insert_cascade_nilify_child(parent)

      assert {:ok,
              %TestCascadeParent{
                id: ^parent_id,
                deleted_at: %DateTime{},
                deletion_reason: "Parent archived"
              }} = Repo.soft_delete(parent, cascade: true, reason: "Parent archived")

      reloaded_child = Repo.get!(TestCascadeNilifyChild, nilify_child.id)

      assert reloaded_child.parent_id == parent.id
      assert reloaded_child.deleted_at == nil
    end

    test "cascade raises on non-schema-aware queries and on depth exhaustion" do
      assert_raise ArgumentError, ~r/soft_delete_all\/3 requires a schema-aware source/, fn ->
        Repo.soft_delete_all(from(row in "test_locations"), cascade: true)
      end

      location = insert_location()

      assert_raise ArgumentError, ~r/expected :cascade_depth to be a positive integer/, fn ->
        Repo.soft_delete_all(
          from(test_location in TestLocation, where: test_location.id == ^location.id),
          cascade: true,
          cascade_depth: 0
        )
      end
    end

    test "self-referential cascade depth protects pathological self cycles" do
      node = insert_tree_node(%{name: "Self cycle"})

      Repo.update_all(
        from(test_tree_node in TestTreeNode, where: test_tree_node.id == ^node.id),
        set: [parent_id: node.id]
      )

      assert_raise RuntimeError, ~r/cascade depth limit reached/, fn ->
        Repo.soft_delete_all(
          from(test_tree_node in TestTreeNode, where: test_tree_node.id == ^node.id),
          cascade: true,
          cascade_depth: 5
        )
      end

      assert Repo.get!(TestTreeNode, node.id).deleted_at == nil
    end

    test "cascade raises on non-self schema cycles instead of silently skipping" do
      cycle_a =
        %TestCycleA{}
        |> Ecto.Changeset.change(%{name: "Cycle A", deleted_at: nil})
        |> Repo.insert!()

      cycle_b =
        %TestCycleB{}
        |> Ecto.Changeset.change(%{
          name: "Cycle B",
          cycle_a_id: cycle_a.id,
          deleted_at: nil
        })
        |> Repo.insert!()

      # cycle_b has a reference to cycle_a, and cycle_a has a reference to cycle_b
      Repo.update_all(
        from(test_cycle_a in TestCycleA, where: test_cycle_a.id == ^cycle_a.id),
        set: [cycle_b_id: cycle_b.id]
      )

      # A -> B -> A -> B -> A
      assert_raise RuntimeError, ~r/cascade cycle detected/, fn ->
        Repo.soft_delete_all(
          from(test_cycle_a in TestCycleA, where: test_cycle_a.id == ^cycle_a.id),
          cascade: true,
          cascade_depth: 5
        )
      end

      assert Repo.get!(TestCycleA, cycle_a.id).deleted_at == nil
      assert Repo.get!(TestCycleB, cycle_b.id).deleted_at == nil
    end
  end

  describe "mixed cascade behavior and deeper graphs" do
    test "soft-deleting accounts hard-deletes tokens when configured" do
      account =
        %TestAccount{}
        |> Ecto.Changeset.change(%{email: "test@example.com", name: "Test User"})
        |> Repo.insert!()

      token1 =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "token_1",
          expires_at: DateTime.add(DateTime.utc_now(), 3600, :second),
          test_account_id: account.id
        })
        |> Repo.insert!()

      token2 =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "token_2",
          expires_at: DateTime.add(DateTime.utc_now(), 7200, :second),
          test_account_id: account.id
        })
        |> Repo.insert!()

      assert Repo.soft_delete_all(
               from(account in TestAccount, where: account.id == ^account.id),
               cascade: true
             ) ==
               {1, nil}

      assert Repo.get(TestAccount, account.id) == nil
      assert Repo.get(TestAccount, account.id, with_deleted: true).deleted_at != nil
      assert Repo.get(TestToken, token1.id) == nil
      assert Repo.get(TestToken, token2.id) == nil
    end

    test "@hard_delete_on_cascade switches a delete_all branch into recursive hard mode" do
      parent = insert_cascade_parent()
      parent_id = parent.id
      nilify_child = insert_cascade_nilify_child(parent)
      hard_child = insert_cascade_hard_child(parent)
      nilify_grandchild = insert_cascade_nilify_grandchild(hard_child)
      delete_grandchild = insert_cascade_delete_grandchild(hard_child)

      assert {:ok,
              %TestCascadeParent{
                id: ^parent_id,
                deleted_at: %DateTime{},
                deletion_reason: "Archive parent"
              }} = Repo.soft_delete(parent, cascade: true, reason: "Archive parent")

      assert Repo.get(TestCascadeHardChild, hard_child.id, with_deleted: true) == nil

      assert Repo.get(TestCascadeDeleteGrandchild, delete_grandchild.id, with_deleted: true) ==
               nil

      reloaded_nilify_child = Repo.get!(TestCascadeNilifyChild, nilify_child.id)
      reloaded_nilify_grandchild = Repo.get!(TestCascadeNilifyGrandchild, nilify_grandchild.id)

      assert reloaded_nilify_child.parent_id == parent.id
      assert reloaded_nilify_child.deleted_at == nil
      assert reloaded_nilify_grandchild.hard_child_id == nil
      assert reloaded_nilify_grandchild.deleted_at == nil
    end

    test "cascade nilification preserves allow_schema_less_sources for internal update_all" do
      parent = insert_cascade_parent()
      hard_child = insert_cascade_hard_child(parent)
      nilify_grandchild = insert_cascade_nilify_grandchild(hard_child)
      location = insert_location()
      author = insert_author(location)

      query =
        from(parent in TestCascadeParent,
          join: author in "test_authors",
          on: field(author, :id) == ^author.id,
          where: parent.id == ^parent.id
        )

      assert_raise ArgumentError, ~r/schema-less join sources like "test_authors"/, fn ->
        Repo.soft_delete_all(query)
      end

      assert Repo.soft_delete_all(query,
               cascade: true,
               allow_schema_less_sources: true
             ) == {1, nil}

      assert Repo.get(TestCascadeHardChild, hard_child.id, with_deleted: true) == nil
      assert Repo.get!(TestCascadeNilifyGrandchild, nilify_grandchild.id).hard_child_id == nil
    end

    test "soft-delete cascades pass repo prefix opts to hard_delete_all" do
      prefix = create_tenant_prefix(~w(test_accounts test_tokens))

      account =
        %TestAccount{}
        |> Ecto.Changeset.change(%{
          email: "tenant-#{System.unique_integer([:positive])}@example.com",
          name: "Tenant User"
        })
        |> Repo.insert!(prefix: prefix)

      token =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "tenant_token_#{System.unique_integer([:positive])}",
          expires_at: DateTime.add(DateTime.utc_now(), 3600, :second),
          test_account_id: account.id
        })
        |> Repo.insert!(prefix: prefix)

      assert Repo.soft_delete_all(
               from(account in TestAccount, where: account.id == ^account.id),
               cascade: true,
               prefix: prefix
             ) == {1, nil}

      assert Repo.get(TestAccount, account.id, prefix: prefix) == nil

      assert Repo.get(TestAccount, account.id, prefix: prefix, with_deleted: true).deleted_at !=
               nil

      assert Repo.get(TestToken, token.id, prefix: prefix) == nil
    end

    test "cascade raises when a child association lacks deleted_at and is not hard-delete-configured" do
      account =
        %TestAccountNoHardDelete{}
        |> Ecto.Changeset.change(%{email: "no-hard-delete@example.com", name: "No Hard Delete"})
        |> Repo.insert!()

      _token =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "token_without_deleted_at",
          expires_at: DateTime.add(DateTime.utc_now(), 3600, :second),
          test_account_id: account.id
        })
        |> Repo.insert!()

      assert_raise ArgumentError, ~r/does not define :deleted_at/, fn ->
        Repo.soft_delete_all(
          from(test_account in TestAccountNoHardDelete, where: test_account.id == ^account.id),
          cascade: true
        )
      end
    end

    test "soft_delete_all cascade rolls back sibling branch writes when a later branch raises" do
      account =
        %TestAccountNoHardDelete{}
        |> Ecto.Changeset.change(%{email: "rollback@example.com", name: "Rollback"})
        |> Repo.insert!()

      token =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "rollback_token",
          expires_at: DateTime.add(DateTime.utc_now(), 3600, :second),
          test_account_id: account.id
        })
        |> Repo.insert!()

      assert_raise ArgumentError, ~r/does not define :deleted_at/, fn ->
        Repo.soft_delete_all(
          from(account in TestAccountNoHardDelete, where: account.id == ^account.id),
          cascade: true
        )
      end

      assert Repo.get!(TestAccountNoHardDelete, account.id).deleted_at == nil
      assert Repo.get!(TestToken, token.id).id == token.id
    end

    test "single-struct soft_delete rolls back sibling branch writes when a later branch raises" do
      account =
        %TestAccountNoHardDelete{}
        |> Ecto.Changeset.change(%{email: "single-rollback@example.com", name: "Single Rollback"})
        |> Repo.insert!()

      token =
        %TestToken{}
        |> Ecto.Changeset.change(%{
          token: "single_rollback_token",
          expires_at: DateTime.add(DateTime.utc_now(), 3600, :second),
          test_account_id: account.id
        })
        |> Repo.insert!()

      assert_raise ArgumentError, ~r/does not define :deleted_at/, fn ->
        Repo.soft_delete(account, cascade: true)
      end

      assert Repo.get!(TestAccountNoHardDelete, account.id).deleted_at == nil
      assert Repo.get!(TestToken, token.id).id == token.id
    end

    test "3-level cascades propagate deletion_reason through the graph" do
      post = insert_post()
      comment = insert_comment(post)
      rating1 = insert_rating(comment, %{score: 5})
      rating2 = insert_rating(comment, %{score: 4})

      assert Repo.soft_delete_all(from(post in TestPost, where: post.id == ^post.id),
               cascade: true,
               reason: "Post deleted by user"
             ) == {1, nil}

      assert Repo.get(TestPost, post.id, with_deleted: true).deletion_reason ==
               "Post deleted by user"

      assert Repo.get(TestComment, comment.id, with_deleted: true).deletion_reason ==
               "Post deleted by user"

      assert Repo.get(TestRating, rating1.id, with_deleted: true).deletion_reason ==
               "Post deleted by user"

      assert Repo.get(TestRating, rating2.id, with_deleted: true).deletion_reason ==
               "Post deleted by user"
    end
  end

  describe "on_replace: :delete_if_exists" do
    test "soft children are soft-deleted and hard children are hard-deleted" do
      parent =
        %TestParent{name: "Parent"}
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.put_assoc(:soft_children, [%TestChild{name: "Soft Child"}])
        |> Ecto.Changeset.put_assoc(:hard_children, [%TestChild{name: "Hard Child"}])
        |> Repo.insert!()

      parent = Repo.preload(parent, [:soft_children, :hard_children])
      [soft_child] = parent.soft_children
      [hard_child] = parent.hard_children

      changeset = TestParent.changeset(parent, %{soft_children: [], hard_children: []})
      _updated_parent = Repo.update!(changeset)

      refute Repo.get(TestChild, soft_child.id)
      assert deleted_soft = Repo.get(TestChild, soft_child.id, with_deleted: true)
      assert deleted_soft.deleted_at

      assert deleted_soft.deletion_reason ==
               "Removed by Ecto from parent association (soft_children in TestParent via on_replace: :delete_if_exists)"

      refute Repo.get(TestChild, hard_child.id)
      refute Repo.get(TestChild, hard_child.id, with_deleted: true)
    end

    test "cast_assoc and put_assoc both soft-delete removed soft children" do
      parent = %TestParent{name: "Parent 1"} |> Repo.insert!()
      child1 = %TestChild{name: "Child 1", parent_id: parent.id} |> Repo.insert!()
      child2 = %TestChild{name: "Child 2", parent_id: parent.id} |> Repo.insert!()
      child3 = %TestChild{name: "Child 3", parent_id: parent.id} |> Repo.insert!()

      parent = Repo.preload(parent, :soft_children)

      cast_changeset =
        TestParent.changeset(parent, %{
          soft_children: [
            %{id: child1.id, name: "Child 1 Updated"},
            %{id: child2.id, name: "Child 2"}
          ]
        })

      {:ok, _} = Repo.update(cast_changeset)
      assert Repo.get(TestChild, child3.id) == nil
      assert Repo.get(TestChild, child3.id, with_deleted: true).deleted_at != nil

      parent = Repo.preload(parent, :soft_children, force: true)

      put_changeset =
        parent
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.put_assoc(:soft_children, [Repo.get!(TestChild, child1.id)])

      {:ok, _} = Repo.update(put_changeset)

      assert Repo.get(TestChild, child2.id) == nil
      assert Repo.get(TestChild, child2.id, with_deleted: true).deletion_reason =~ "soft_children"
    end

    test "preloading soft_children excludes soft-deleted rows by default" do
      parent = %TestParent{name: "Parent 5"} |> Repo.insert!()
      child1 = %TestChild{name: "Active", parent_id: parent.id} |> Repo.insert!()

      _child2 =
        %TestChild{name: "Deleted", parent_id: parent.id, deleted_at: DateTime.utc_now()}
        |> Repo.insert!()

      parent = Repo.preload(parent, :soft_children)
      assert Enum.map(parent.soft_children, & &1.id) == [child1.id]

      parent = Repo.preload(parent, :soft_children, force: true, with_deleted: true)
      assert length(parent.soft_children) == 2
    end
  end

  describe "repo-agnostic Lazarus API" do
    test "single-row helpers accept an explicit repo and preserve options" do
      location = insert_location()
      author1 = insert_author(location)
      author2 = insert_author(location)

      assert {:ok, deleted1} =
               Lazarus.soft_delete(Repo, author1, reason: "User requested closure")

      assert deleted1.deletion_reason == "User requested closure"
      assert Repo.get(TestAuthor, author1.id) == nil

      deleted2 = Lazarus.soft_delete!(Repo, author2, reason: "Moderator action")

      assert deleted2.deletion_reason == "Moderator action"
      assert Repo.get(TestAuthor, author2.id) == nil
      assert Repo.get(TestAuthor, author2.id, with_deleted: true).id == author2.id
    end

    test "soft_delete_all accepts an explicit repo and respects scoped queries" do
      location1 = insert_location()
      location2 = insert_location()
      bulk1 = insert_author(location1)
      bulk2 = insert_author(location1)
      kept = insert_author(location2)

      scoped_query =
        from(author in TestAuthor, where: author.test_location_id == ^location1.id)

      assert Lazarus.soft_delete_all(Repo, scoped_query, reason: "Bulk cleanup") == {2, nil}

      refute Repo.get(TestAuthor, bulk1.id)
      refute Repo.get(TestAuthor, bulk2.id)
      assert Repo.get!(TestAuthor, kept.id).id == kept.id

      deleted_rows =
        Repo.all(
          from(author in TestAuthor,
            where: author.id in ^[bulk1.id, bulk2.id],
            select: {author.id, author.deletion_reason}
          ),
          with_deleted: true
        )
        |> Map.new()

      assert deleted_rows == %{
               bulk1.id => "Bulk cleanup",
               bulk2.id => "Bulk cleanup"
             }
    end
  end

  describe "direct helper edge cases" do
    test "deep_filter_soft_deleted returns non-query values unchanged" do
      assert Lazarus.deep_filter_soft_deleted("not a query", []) == "not a query"
      assert Lazarus.deep_filter_soft_deleted(nil, []) == nil
      assert Lazarus.deep_filter_soft_deleted(%{foo: :bar}, []) == %{foo: :bar}
    end

    test "public query options reject truthy non-boolean values" do
      query = from(author in TestAuthor)

      for option_name <- [:with_deleted, :allow_raw_sql, :allow_schema_less_sources] do
        assert_raise ArgumentError,
                     Regex.compile!("expected #{inspect(option_name)} to be a boolean"),
                     fn ->
                       Repo.all(query, [{option_name, "false"}])
                     end
      end

      assert_raise ArgumentError, ~r/expected :allow_raw_sql to be a boolean/, fn ->
        Repo.query!("SELECT 1", [], allow_raw_sql: :yes)
      end
    end

    test "public soft-delete options reject invalid values before writing" do
      location = insert_location()
      author = insert_author(location)

      invalid_options = [
        {[reason: 123], ~r/expected :reason to be nil or a string/},
        {[cascade: "false"], ~r/expected :cascade to be a boolean/},
        {[reload_after_delete: "false"], ~r/expected :reload_after_delete to be a boolean/},
        {[cascade_depth: 0], ~r/expected :cascade_depth to be a positive integer/},
        {[skip_associations: [:comments, "ratings"]],
         ~r/expected :skip_associations to be a list of atoms/}
      ]

      for {opts, message} <- invalid_options do
        assert_raise ArgumentError, message, fn ->
          Repo.soft_delete(author, opts)
        end
      end

      assert Repo.get!(TestAuthor, author.id).deleted_at == nil
    end

    test "single-row updates reject truthy with_deleted values" do
      location = insert_location()
      author = insert_author(location)

      assert_raise ArgumentError, ~r/expected :with_deleted to be a boolean/, fn ->
        author
        |> Ecto.Changeset.change(name: "Not updated")
        |> Repo.update(with_deleted: "false")
      end

      assert Repo.get!(TestAuthor, author.id).name == author.name
    end
  end
end
