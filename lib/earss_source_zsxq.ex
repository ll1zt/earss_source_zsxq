defmodule EarssSourceZsxq do
  @moduledoc """
  Earss plugin: 知识星球 (zsxq.com) group topics.

  Subscribe in Earss with:

      earss://zsxq/group/<group_id>
      earss://zsxq/group/<group_id>/<scope>

  Auth: set `EARSS_ZSXQ_ACCESS_TOKEN` (or `ZSXQ_ACCESS_TOKEN`). See `README.md`.
  """

  def adapter_module, do: EarssSourceZsxq.Adapter
end
