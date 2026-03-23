defmodule EctoLazarus.Config do
  @moduledoc false

  @deleted_at_field :deleted_at
  @deletion_reason_field :deletion_reason

  def deleted_at_field, do: @deleted_at_field
  def deletion_reason_field, do: @deletion_reason_field
end
