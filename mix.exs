defmodule EarssSourceZsxq.MixProject do
  use Mix.Project

  def project do
    [
      app: :earss_source_zsxq,
      version: "0.1.0",
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: "Earss source adapter for 知识星球 (zsxq.com) groups"
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto],
      mod: {EarssSourceZsxq.Application, []}
    ]
  end

  defp deps do
    [
      # Contract package (C2). Host Earss overrides with packages/earss_source.
      {:earss_source, path: "../earss/packages/earss_source"},
      {:req, "~> 0.5"},
      {:jason, "~> 1.4"},
      {:bypass, "~> 2.1", only: :test}
    ]
  end
end
