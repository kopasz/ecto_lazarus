defmodule Lazarus.TestSchema do
  @moduledoc false

  defmacro __using__(_opts) do
    quote do
      use Ecto.Schema
      use Lazarus.Schema

      @timestamps_opts [type: :utc_datetime_usec]
    end
  end
end
