defmodule EctoLazarus.DataCase do
  @moduledoc false

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      alias EctoLazarus.TestRepo, as: Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import EctoLazarus.DataCase
    end
  end

  setup tags do
    owner = Sandbox.start_owner!(EctoLazarus.TestRepo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end
end
