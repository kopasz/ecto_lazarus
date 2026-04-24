defmodule Lazarus.TestRepo.Migrations.CreateSoftDeleteTables do
  @moduledoc false

  use Ecto.Migration
  use Lazarus.Migrations

  def change do
    create table(:test_locations) do
      add(:address, :string)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_authors) do
      add(:name, :string)
      add(:age, :integer)
      add(:test_location_id, references(:test_locations, on_delete: :delete_all))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_posts) do
      add(:title, :string)
      add(:content, :text)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_comments) do
      add(:body, :text)
      add(:test_post_id, references(:test_posts, on_delete: :delete_all))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_ratings) do
      add(:score, :integer)
      add(:test_comment_id, references(:test_comments, on_delete: :delete_all))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_accounts) do
      add(:email, :string)
      add(:name, :string)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_tokens) do
      add(:token, :string)
      add(:expires_at, :utc_datetime_usec)
      add(:test_account_id, references(:test_accounts, on_delete: :delete_all))
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_tree_nodes) do
      add(:name, :string)
      add(:parent_id, references(:test_tree_nodes, on_delete: :delete_all))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cascade_parents) do
      add(:name, :string)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cascade_nilify_children) do
      add(:name, :string)
      add(:parent_id, references(:test_cascade_parents, on_delete: :nothing))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cascade_hard_children) do
      add(:name, :string)
      add(:parent_id, references(:test_cascade_parents, on_delete: :nothing))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cascade_nilify_grandchildren) do
      add(:name, :string)
      add(:hard_child_id, references(:test_cascade_hard_children, on_delete: :nothing))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cascade_delete_grandchildren) do
      add(:name, :string)
      add(:hard_child_id, references(:test_cascade_hard_children, on_delete: :nothing))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cycle_as) do
      add(:name, :string)
      add(:cycle_b_id, :integer)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_cycle_bs) do
      add(:name, :string)
      add(:cycle_a_id, :integer)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_parents) do
      add(:name, :string)
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:test_children) do
      add(:name, :string)
      add(:parent_id, references(:test_parents, on_delete: :nothing))
      add(:parent_hard_id, references(:test_parents, on_delete: :nothing))
      soft_deletes()
      timestamps(type: :utc_datetime_usec)
    end

    create table(:bypass_schema_records) do
      add(:label, :string)
    end

    create table(:bypass_only_records) do
      add(:label, :string)
    end

    create table(:custom_naive_deleted_at_records) do
      add(:label, :string)
      soft_deletes(deleted_at_type: :naive_datetime)
    end

    create table(:custom_utc_deleted_at_records) do
      add(:label, :string)
      soft_deletes(deleted_at_type: :utc_datetime)
    end

    create table(:custom_naive_usec_deleted_at_records) do
      add(:label, :string)
      soft_deletes(deleted_at_type: :naive_datetime_usec)
    end
  end
end
