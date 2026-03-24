defmodule EctoLazarus.TestSchemas.TestLocation do
  @moduledoc false
  use EctoLazarus.TestSchema

  schema "test_locations" do
    field(:address, :string)

    has_many(:test_authors, EctoLazarus.TestSchemas.TestAuthor, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestAuthor do
  @moduledoc false
  use EctoLazarus.TestSchema

  alias EctoLazarus.TestSchemas.TestLocation

  schema "test_authors" do
    field(:name, :string)
    field(:age, :integer)

    belongs_to(:test_location, TestLocation)

    soft_deletes()
    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestPost do
  @moduledoc false
  use EctoLazarus.TestSchema

  schema "test_posts" do
    field(:title, :string)
    field(:content, :string)

    has_many(:test_comments, EctoLazarus.TestSchemas.TestComment, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestComment do
  @moduledoc false
  use EctoLazarus.TestSchema

  schema "test_comments" do
    field(:body, :string)

    belongs_to(:test_post, EctoLazarus.TestSchemas.TestPost)
    has_many(:test_ratings, EctoLazarus.TestSchemas.TestRating, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestRating do
  @moduledoc false
  use EctoLazarus.TestSchema

  schema "test_ratings" do
    field(:score, :integer)

    belongs_to(:test_comment, EctoLazarus.TestSchemas.TestComment)

    soft_deletes()
    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestAccount do
  @moduledoc false
  use EctoLazarus.TestSchema

  @hard_delete_on_cascade [:test_tokens]

  schema "test_accounts" do
    field(:email, :string)
    field(:name, :string)

    has_many(:test_tokens, EctoLazarus.TestSchemas.TestToken, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestToken do
  @moduledoc false
  use Ecto.Schema

  @timestamps_opts [type: :utc_datetime_usec]

  schema "test_tokens" do
    field(:token, :string)
    field(:expires_at, :utc_datetime_usec)

    belongs_to(:test_account, EctoLazarus.TestSchemas.TestAccount)

    timestamps()
  end
end

defmodule EctoLazarus.TestSchemas.TestParent do
  @moduledoc false
  use EctoLazarus.TestSchema

  @hard_delete_on_replace [:hard_children]

  schema "test_parents" do
    field(:name, :string)

    has_many(:soft_children, EctoLazarus.TestSchemas.TestChild,
      on_replace: :delete_if_exists,
      foreign_key: :parent_id
    )

    has_many(:hard_children, EctoLazarus.TestSchemas.TestChild,
      on_replace: :delete_if_exists,
      foreign_key: :parent_hard_id
    )

    soft_deletes()
    timestamps()
  end

  def changeset(struct, attrs) do
    struct
    |> Ecto.Changeset.cast(attrs, [:name])
    |> Ecto.Changeset.cast_assoc(:soft_children)
    |> Ecto.Changeset.cast_assoc(:hard_children)
  end
end

defmodule EctoLazarus.TestSchemas.TestChild do
  @moduledoc false
  use EctoLazarus.TestSchema

  schema "test_children" do
    field(:name, :string)

    belongs_to(:parent, EctoLazarus.TestSchemas.TestParent)
    belongs_to(:parent_hard, EctoLazarus.TestSchemas.TestParent)

    soft_deletes()
    timestamps()
  end

  def changeset(struct, attrs) do
    Ecto.Changeset.cast(struct, attrs, [:name, :parent_id, :parent_hard_id])
  end
end

defmodule EctoLazarus.TestSchemas.BypassSchema do
  @moduledoc false
  use Ecto.Schema

  schema "bypass_schema_records" do
    field(:label, :string)
  end
end

defmodule EctoLazarus.TestSchemas.CustomDeletedAtTypeRecord do
  @moduledoc false
  use EctoLazarus.TestSchema

  schema "custom_deleted_at_type_records" do
    field(:label, :string)

    soft_deletes(deleted_at_type: :integer)
  end
end
