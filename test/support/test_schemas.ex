defmodule Lazarus.TestSchemas.TestLocation do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_locations" do
    field(:address, :string)

    has_many(:test_authors, Lazarus.TestSchemas.TestAuthor, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestAuthor do
  @moduledoc false
  use Lazarus.TestSchema

  alias Lazarus.TestSchemas.TestLocation

  schema "test_authors" do
    field(:name, :string)
    field(:age, :integer)

    belongs_to(:test_location, TestLocation)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestPost do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_posts" do
    field(:title, :string)
    field(:content, :string)

    has_many(:test_comments, Lazarus.TestSchemas.TestComment, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestComment do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_comments" do
    field(:body, :string)

    belongs_to(:test_post, Lazarus.TestSchemas.TestPost)
    has_many(:test_ratings, Lazarus.TestSchemas.TestRating, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestRating do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_ratings" do
    field(:score, :integer)

    belongs_to(:test_comment, Lazarus.TestSchemas.TestComment)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestAccount do
  @moduledoc false
  use Lazarus.TestSchema

  @hard_delete_on_cascade [:test_tokens]

  schema "test_accounts" do
    field(:email, :string)
    field(:name, :string)

    has_many(:test_tokens, Lazarus.TestSchemas.TestToken,
      on_delete: :delete_all,
      foreign_key: :test_account_id
    )

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestAccountNoHardDelete do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_accounts" do
    field(:email, :string)
    field(:name, :string)

    has_many(:soft_accounts, Lazarus.TestSchemas.TestAccount,
      on_delete: :delete_all,
      foreign_key: :id,
      references: :id
    )

    has_many(:test_tokens, Lazarus.TestSchemas.TestToken,
      on_delete: :delete_all,
      foreign_key: :test_account_id
    )

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestToken do
  @moduledoc false
  use Ecto.Schema

  @timestamps_opts [type: :utc_datetime_usec]

  schema "test_tokens" do
    field(:token, :string)
    field(:expires_at, :utc_datetime_usec)

    belongs_to(:test_account, Lazarus.TestSchemas.TestAccount)

    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestTreeNode do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_tree_nodes" do
    field(:name, :string)

    belongs_to(:parent, __MODULE__)
    has_many(:children, __MODULE__, foreign_key: :parent_id, on_delete: :delete_all)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCascadeParent do
  @moduledoc false
  use Lazarus.TestSchema

  @hard_delete_on_cascade [:hard_children]

  schema "test_cascade_parents" do
    field(:name, :string)

    has_many(:nilify_children, Lazarus.TestSchemas.TestCascadeNilifyChild,
      foreign_key: :parent_id,
      on_delete: :nilify_all
    )

    has_many(:hard_children, Lazarus.TestSchemas.TestCascadeHardChild,
      foreign_key: :parent_id,
      on_delete: :delete_all
    )

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCascadeNilifyChild do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_cascade_nilify_children" do
    field(:name, :string)

    belongs_to(:parent, Lazarus.TestSchemas.TestCascadeParent)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCascadeHardChild do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_cascade_hard_children" do
    field(:name, :string)

    belongs_to(:parent, Lazarus.TestSchemas.TestCascadeParent)

    has_many(:nilify_grandchildren, Lazarus.TestSchemas.TestCascadeNilifyGrandchild,
      foreign_key: :hard_child_id,
      on_delete: :nilify_all
    )

    has_many(:delete_grandchildren, Lazarus.TestSchemas.TestCascadeDeleteGrandchild,
      foreign_key: :hard_child_id,
      on_delete: :delete_all
    )

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCascadeNilifyGrandchild do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_cascade_nilify_grandchildren" do
    field(:name, :string)

    belongs_to(:hard_child, Lazarus.TestSchemas.TestCascadeHardChild)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCascadeDeleteGrandchild do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_cascade_delete_grandchildren" do
    field(:name, :string)

    belongs_to(:hard_child, Lazarus.TestSchemas.TestCascadeHardChild)

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCycleA do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_cycle_as" do
    field(:name, :string)

    belongs_to(:cycle_b, Lazarus.TestSchemas.TestCycleB)

    has_many(:cycle_bs, Lazarus.TestSchemas.TestCycleB,
      foreign_key: :cycle_a_id,
      on_delete: :delete_all
    )

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestCycleB do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_cycle_bs" do
    field(:name, :string)

    belongs_to(:cycle_a, Lazarus.TestSchemas.TestCycleA)

    has_many(:cycle_as, Lazarus.TestSchemas.TestCycleA,
      foreign_key: :cycle_b_id,
      on_delete: :delete_all
    )

    soft_deletes()
    timestamps()
  end
end

defmodule Lazarus.TestSchemas.TestParent do
  @moduledoc false
  use Lazarus.TestSchema

  @hard_delete_on_replace [:hard_children]

  schema "test_parents" do
    field(:name, :string)

    has_many(:soft_children, Lazarus.TestSchemas.TestChild,
      on_replace: :delete_if_exists,
      foreign_key: :parent_id
    )

    has_many(:hard_children, Lazarus.TestSchemas.TestChild,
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

defmodule Lazarus.TestSchemas.TestChild do
  @moduledoc false
  use Lazarus.TestSchema

  schema "test_children" do
    field(:name, :string)

    belongs_to(:parent, Lazarus.TestSchemas.TestParent)
    belongs_to(:parent_hard, Lazarus.TestSchemas.TestParent)

    soft_deletes()
    timestamps()
  end

  def changeset(struct, attrs) do
    Ecto.Changeset.cast(struct, attrs, [:name, :parent_id, :parent_hard_id])
  end
end

defmodule Lazarus.TestSchemas.BypassSchema do
  @moduledoc false
  use Ecto.Schema

  schema "bypass_schema_records" do
    field(:label, :string)
  end
end

defmodule Lazarus.TestSchemas.CustomNaiveDeletedAtRecord do
  @moduledoc false
  use Lazarus.TestSchema

  schema "custom_naive_deleted_at_records" do
    field(:label, :string)

    soft_deletes(deleted_at_type: :naive_datetime)
  end
end

defmodule Lazarus.TestSchemas.CustomUtcDeletedAtRecord do
  @moduledoc false
  use Lazarus.TestSchema

  schema "custom_utc_deleted_at_records" do
    field(:label, :string)

    soft_deletes(deleted_at_type: :utc_datetime)
  end
end

defmodule Lazarus.TestSchemas.CustomNaiveUsecDeletedAtRecord do
  @moduledoc false
  use Lazarus.TestSchema

  schema "custom_naive_usec_deleted_at_records" do
    field(:label, :string)

    soft_deletes(deleted_at_type: :naive_datetime_usec)
  end
end
