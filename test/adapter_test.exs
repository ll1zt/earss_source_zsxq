defmodule EarssSourceZsxq.AdapterTest do
  use ExUnit.Case, async: false

  alias EarssSourceZsxq.Adapter

  setup do
    for k <- ["EARSS_ZSXQ_ACCESS_TOKEN", "ZSXQ_ACCESS_TOKEN", "EARSS_ZSXQ_COOKIE"] do
      System.delete_env(k)
    end

    Application.delete_env(:earss_source_zsxq, :access_token)
    Application.delete_env(:earss_source_zsxq, :cookie)
    :ok
  end

  test "id and api" do
    assert Adapter.id() == "zsxq"
    assert Adapter.adapter_api() == 1
  end

  test "routes catalog" do
    paths = Adapter.routes() |> Enum.map(& &1.path)
    assert "group/:group_id" in paths
    assert "group/:group_id/:scope" in paths
  end

  test "resolve group canonicalizes all" do
    assert {:ok, r} = Adapter.resolve("earss://zsxq/group/88855458825252")
    assert r.source_url == "earss://zsxq/group/88855458825252"
    assert r.meta == %{group_id: "88855458825252", scope: "all"}
    assert r.min_refresh_interval == 60
    assert r.default_refresh_interval == 120

    assert {:ok, r2} = Adapter.resolve("earss://zsxq/group/88855458825252/all")
    assert r2.source_url == "earss://zsxq/group/88855458825252"
    assert r2.meta.scope == "all"
  end

  test "resolve non-all scope keeps path" do
    assert {:ok, r} = Adapter.resolve("earss://zsxq/group/88855458825252/digests")
    assert r.source_url == "earss://zsxq/group/88855458825252/digests"
    assert r.meta.scope == "digests"
  end

  test "resolve rejects junk" do
    assert {:error, :unknown_route} = Adapter.resolve("https://wx.zsxq.com/dweb2/index/group/1")
    assert {:error, :unknown_route} = Adapter.resolve("earss://zsxq/group/")
    assert {:error, :invalid_group_id} = Adapter.resolve("earss://zsxq/group/abc")
    assert {:error, :invalid_scope} = Adapter.resolve("earss://zsxq/group/88855458825252/nope")
  end

  test "fetch without token errors" do
    feed = %{link: "earss://zsxq/group/88855458825252"}
    assert {:error, :missing_access_token} = Adapter.fetch(feed, force: true)
  end
end
