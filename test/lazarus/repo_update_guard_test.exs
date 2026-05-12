defmodule Lazarus.RepoUpdateGuardTest do
  use Lazarus.DataCase, async: false

  alias Lazarus.TestSchemas.{
    BypassSchema,
    TestAccount,
    TestAuthor,
    TestLocation,
    TestToken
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
    defaults = %{address: "Location #{System.unique_integer([:positive])}", deleted_at: nil}

    %TestLocation{}
    |> change(Map.merge(defaults, attrs))
    |> Repo.insert!(repo_opts)
  end

  defp insert_author(%TestLocation{} = location, attrs \\ %{}, repo_opts \\ []) do
    defaults = %{
      name: "Author #{System.unique_integer([:positive])}",
      age: 30,
      test_location_id: location.id,
      deleted_at: nil
    }

    %TestAuthor{}
    |> change(Map.merge(defaults, attrs))
    |> Repo.insert!(repo_opts)
  end

  defp assert_timestamp_advanced(new_timestamp, old_timestamp) do
    assert DateTime.compare(new_timestamp, old_timestamp) == :gt
  end

  describe "single-row updates" do
    test "update and update! reject changed soft-deleted changesets by default" do
      location = insert_location()
      deleted = insert_author(location, %{name: "Original", deleted_at: now()})

      assert_raise Ecto.StaleEntryError, fn ->
        deleted
        |> change(name: "Changed")
        |> Repo.update()
      end

      assert_raise Ecto.StaleEntryError, fn ->
        deleted
        |> change(age: 41)
        |> Repo.update!()
      end

      persisted = Repo.get!(TestAuthor, deleted.id, with_deleted: true)
      assert persisted.name == "Original"
      assert persisted.age == 30
    end

    test "update returns stale changeset errors when stale_error_field is passed" do
      location = insert_location()
      deleted = insert_author(location, %{deleted_at: now()})

      assert {:error, changeset} =
               deleted
               |> change(name: "Changed")
               |> Repo.update(stale_error_field: :deleted_at)

      assert changeset.errors[:deleted_at] == {"is stale", [stale: true]}
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == deleted.name
    end

    test "update respects stale_error_message when stale_error_field is passed" do
      location = insert_location()
      deleted = insert_author(location, %{deleted_at: now()})

      assert {:error, changeset} =
               deleted
               |> change(name: "Changed")
               |> Repo.update(stale_error_field: :deleted_at, stale_error_message: "was removed")

      assert changeset.errors[:deleted_at] == {"was removed", [stale: true]}
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == deleted.name
    end

    test "update respects allow_stale without changing soft-deleted rows" do
      location = insert_location()
      deleted = insert_author(location, %{name: "Original", deleted_at: now()})

      assert {:ok, updated} =
               deleted
               |> change(name: "Changed")
               |> Repo.update(allow_stale: true)

      assert updated.name == "Changed"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "Original"
    end

    test "update! raises invalid changeset when stale_error_field is passed" do
      location = insert_location()
      deleted = insert_author(location, %{deleted_at: now()})

      assert_raise Ecto.InvalidChangesetError, fn ->
        deleted
        |> change(name: "Changed")
        |> Repo.update!(stale_error_field: :deleted_at)
      end

      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == deleted.name
    end

    test "update modifies soft-deleted rows only when with_deleted is true" do
      location = insert_location()
      deleted = insert_author(location, %{name: "Original", deleted_at: now()})

      assert {:ok, updated} =
               deleted
               |> change(name: "Updated")
               |> Repo.update(with_deleted: true)

      assert updated.name == "Updated"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "Updated"
    end

    test "update keeps Ecto no-op behavior for unchanged soft-deleted changesets" do
      location = insert_location()
      deleted = insert_author(location, %{deleted_at: now()})

      assert {:ok, unchanged} = deleted |> change() |> Repo.update()
      assert unchanged.id == deleted.id
      assert unchanged.deleted_at == deleted.deleted_at
    end

    test "force true does not bypass the soft-delete guard" do
      location = insert_location()
      deleted = insert_author(location, %{deleted_at: now()})

      assert_raise Ecto.StaleEntryError, fn ->
        deleted
        |> change()
        |> Repo.update(force: true)
      end
    end

    test "update keeps ordinary behavior for schemas without soft deletes and bypassed schemas" do
      account =
        %TestAccount{}
        |> change(%{email: "token-owner@example.com", name: "Token owner", deleted_at: nil})
        |> Repo.insert!()

      token =
        %TestToken{test_account_id: account.id, token: "old-token"}
        |> Repo.insert!()

      assert {:ok, updated_token} =
               token
               |> change(token: "new-token")
               |> Repo.update()

      assert updated_token.token == "new-token"

      bypassed = %BypassSchema{label: "old-label"} |> Repo.insert!()

      assert {:ok, updated_bypassed} =
               bypassed
               |> change(label: "new-label")
               |> Repo.update()

      assert updated_bypassed.label == "new-label"
    end

    test "update and insert_or_update preserve Ecto timestamp autogeneration" do
      location = insert_location()
      author = insert_author(location)
      Process.sleep(2)

      updated =
        author
        |> change(name: "Timestamp update")
        |> Repo.update!()

      assert_timestamp_advanced(updated.updated_at, author.updated_at)

      insert_or_update_author = insert_author(location)
      Process.sleep(2)

      insert_or_updated =
        insert_or_update_author
        |> change(name: "Timestamp insert_or_update")
        |> Repo.insert_or_update!()

      assert_timestamp_advanced(insert_or_updated.updated_at, insert_or_update_author.updated_at)

      deleted = insert_author(location, %{deleted_at: now()})
      Process.sleep(2)

      updated_deleted =
        deleted
        |> change(name: "Timestamp with_deleted")
        |> Repo.update!(with_deleted: true)

      assert_timestamp_advanced(updated_deleted.updated_at, deleted.updated_at)
    end

    test "update preserves changeset constraint error handling" do
      location = insert_location()
      author = insert_author(location)

      assert {:error, changeset} =
               author
               |> change(test_location_id: -1)
               |> foreign_key_constraint(:test_location_id)
               |> Repo.update()

      assert {"does not exist", constraint: :foreign, constraint_name: _constraint_name} =
               changeset.errors[:test_location_id]
    end

    test "update preserves prepare_changes for active rows and skips it for stale rows" do
      location = insert_location()
      parent = self()

      active = insert_author(location)

      assert {:ok, _updated} =
               active
               |> change(name: "Prepared active")
               |> prepare_changes(fn changeset ->
                 send(parent, {:prepare_changes, :active})
                 changeset
               end)
               |> Repo.update()

      assert_received {:prepare_changes, :active}

      deleted = insert_author(location, %{deleted_at: now()})

      assert {:error, _changeset} =
               deleted
               |> change(name: "Prepared deleted")
               |> prepare_changes(fn changeset ->
                 send(parent, {:prepare_changes, :deleted})
                 changeset
               end)
               |> Repo.update(stale_error_field: :deleted_at)

      refute_received {:prepare_changes, :deleted}
    end

    test "update honors the loaded struct prefix while guarding soft-delete rows" do
      prefix = create_tenant_prefix(~w(test_locations))
      tenant_location = insert_location(%{address: "Tenant"}, prefix: prefix)
      timestamp = now()

      assert {1, nil} =
               Repo.insert_all(TestLocation, [
                 %{
                   id: tenant_location.id,
                   address: "Public",
                   deleted_at: nil,
                   inserted_at: timestamp,
                   updated_at: timestamp
                 }
               ])

      loaded = Repo.get!(TestLocation, tenant_location.id, prefix: prefix)

      assert {1, nil} =
               Repo.update_all(
                 from(location in TestLocation, where: location.id == ^tenant_location.id),
                 [set: [deleted_at: now()]],
                 prefix: prefix
               )

      assert {:error, _changeset} =
               loaded
               |> change(address: "Should not write")
               |> Repo.update(stale_error_field: :deleted_at)

      assert Repo.get!(TestLocation, tenant_location.id, with_deleted: true).address == "Public"

      assert Repo.get!(TestLocation, tenant_location.id, prefix: prefix, with_deleted: true).address ==
               "Tenant"
    end
  end

  describe "insert_or_update" do
    test "loaded insert_or_update follows update guard and built insert_or_update inserts normally" do
      location = insert_location()
      deleted = insert_author(location, %{name: "Deleted", deleted_at: now()})

      assert_raise Ecto.StaleEntryError, fn ->
        deleted
        |> change(name: "Blocked")
        |> Repo.insert_or_update()
      end

      assert {:ok, updated} =
               deleted
               |> change(name: "Allowed")
               |> Repo.insert_or_update(with_deleted: true)

      assert updated.name == "Allowed"

      assert {:ok, inserted} =
               %TestAuthor{}
               |> change(%{
                 name: "Inserted",
                 age: 20,
                 test_location_id: location.id,
                 deleted_at: nil
               })
               |> Repo.insert_or_update()

      assert inserted.id
      assert Repo.get!(TestAuthor, inserted.id).name == "Inserted"
    end

    test "loaded insert_or_update! follows update guard" do
      location = insert_location()
      deleted = insert_author(location, %{deleted_at: now()})

      assert_raise Ecto.StaleEntryError, fn ->
        deleted
        |> change(name: "Blocked bang")
        |> Repo.insert_or_update!()
      end

      assert %TestAuthor{name: "Allowed bang"} =
               deleted
               |> change(name: "Allowed bang")
               |> Repo.insert_or_update!(with_deleted: true)
    end
  end

  describe "bulk updates" do
    test "update_all updates only active rows by default and with_deleted opts in" do
      location = insert_location()
      active = insert_author(location, %{name: "Active"})
      deleted = insert_author(location, %{name: "Deleted", deleted_at: now()})

      query = from(author in TestAuthor, where: author.test_location_id == ^location.id)

      assert Repo.update_all(query, set: [name: "Default bulk"]) == {1, nil}
      assert Repo.get!(TestAuthor, active.id).name == "Default bulk"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "Deleted"

      assert Repo.update_all(query, [set: [name: "With deleted bulk"]], with_deleted: true) ==
               {2, nil}

      assert Repo.get!(TestAuthor, active.id).name == "With deleted bulk"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "With deleted bulk"
    end

    test "update_all with fragments requires allow_raw_sql and still filters deleted rows" do
      location = insert_location()
      active = insert_author(location, %{name: "Active"})
      deleted = insert_author(location, %{name: "Deleted", deleted_at: now()})

      query =
        from(author in TestAuthor,
          where: fragment("? = ?", author.test_location_id, ^location.id)
        )

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.update_all(query, set: [name: "Blocked fragment"])
      end

      assert Repo.update_all(query, [set: [name: "Allowed fragment"]], allow_raw_sql: true) ==
               {1, nil}

      assert Repo.get!(TestAuthor, active.id).name == "Allowed fragment"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "Deleted"

      update_expression_query =
        from(author in TestAuthor,
          where: author.id == ^active.id,
          update: [set: [name: fragment("upper(?)", author.name)]]
        )

      assert_raise ArgumentError, ~r/unsafe query fragments are not allowed/, fn ->
        Repo.update_all(update_expression_query, [])
      end

      assert Repo.update_all(update_expression_query, [], allow_raw_sql: true) == {1, nil}
      assert Repo.get!(TestAuthor, active.id).name == "ALLOWED FRAGMENT"
    end

    test "schema-less update targets require allow_schema_less_sources and then run unfiltered" do
      location = insert_location()
      active = insert_author(location, %{name: "Active"})
      deleted = insert_author(location, %{name: "Deleted", deleted_at: now()})

      query = from(row in "test_authors", where: field(row, :test_location_id) == ^location.id)

      assert_raise ArgumentError, ~r/update_all\/3 requires a schema-aware source/, fn ->
        Repo.update_all(query, set: [name: "Blocked"])
      end

      assert_raise ArgumentError, ~r/update_all\/3 requires a schema-aware source/, fn ->
        Repo.update_all(query, [set: [name: "Still blocked"]], with_deleted: true)
      end

      assert Repo.update_all(query, [set: [name: "Allowed schema-less"]],
               allow_schema_less_sources: true
             ) == {2, nil}

      assert Repo.get!(TestAuthor, active.id).name == "Allowed schema-less"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "Allowed schema-less"
    end

    test "bypassed schema and table update writes keep ordinary Ecto behavior" do
      bypassed = %BypassSchema{label: "schema old"} |> Repo.insert!()

      assert Repo.update_all(
               from(record in BypassSchema, where: record.id == ^bypassed.id),
               set: [label: "schema new"]
             ) == {1, nil}

      assert Repo.get!(BypassSchema, bypassed.id).label == "schema new"

      Repo.insert_all("bypass_only_records", [%{label: "table old"}])

      assert Repo.update_all(
               from(row in "bypass_only_records", where: field(row, :label) == "table old"),
               set: [label: "table new"]
             ) == {1, nil}

      assert Repo.all(
               from(row in "bypass_only_records", select: field(row, :label)),
               with_deleted: true
             ) == ["table new"]
    end

    test "update_all filters joined soft-delete schemas" do
      location = insert_location(%{address: "Original"})
      _deleted = insert_author(location, %{name: "Deleted author", deleted_at: now()})

      query =
        from(location in TestLocation,
          join: author in assoc(location, :test_authors),
          where: location.id == ^location.id and author.name == "Deleted author"
        )

      assert Repo.update_all(query, set: [address: "Default join"]) == {0, nil}
      assert Repo.get!(TestLocation, location.id).address == "Original"

      assert Repo.update_all(query, [set: [address: "With deleted join"]], with_deleted: true) ==
               {1, nil}

      assert Repo.get!(TestLocation, location.id).address == "With deleted join"
    end

    test "update_all filters nested subqueries" do
      location = insert_location(%{address: "Original"})
      _deleted = insert_author(location, %{deleted_at: now()})

      author_exists_query =
        from(author in TestAuthor,
          where: author.test_location_id == parent_as(:location).id,
          select: 1
        )

      query =
        from(location in TestLocation,
          as: :location,
          where: exists(author_exists_query)
        )

      assert Repo.update_all(query, set: [address: "Default nested"]) == {0, nil}
      assert Repo.get!(TestLocation, location.id).address == "Original"

      assert Repo.update_all(query, [set: [address: "With deleted nested"]], with_deleted: true) ==
               {1, nil}

      assert Repo.get!(TestLocation, location.id).address == "With deleted nested"
    end

    test "update_all supports schema-aware tuple sources" do
      location = insert_location()
      active = insert_author(location, %{name: "Active"})
      deleted = insert_author(location, %{name: "Deleted", deleted_at: now()})

      query =
        from(author in {"test_authors", TestAuthor},
          where: author.test_location_id == ^location.id
        )

      assert Repo.update_all(query, set: [name: "Tuple bulk"]) == {1, nil}
      assert Repo.get!(TestAuthor, active.id).name == "Tuple bulk"
      assert Repo.get!(TestAuthor, deleted.id, with_deleted: true).name == "Deleted"
    end

    test "selected update_all returns only rows that were updated" do
      location = insert_location()
      active = insert_author(location)
      deleted = insert_author(location, %{deleted_at: now()})

      query =
        from(author in TestAuthor,
          where: author.test_location_id == ^location.id,
          select: author.id
        )

      assert Repo.update_all(query, set: [name: "Selected default"]) == {1, [active.id]}

      assert {2, returned_ids} =
               Repo.update_all(query, [set: [name: "Selected with deleted"]], with_deleted: true)

      assert Enum.sort(returned_ids) == Enum.sort([active.id, deleted.id])
    end
  end
end
